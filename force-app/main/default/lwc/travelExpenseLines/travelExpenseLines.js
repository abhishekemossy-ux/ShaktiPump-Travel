import { LightningElement, api, track, wire } from 'lwc';
import { getPicklistValues, getObjectInfo } from 'lightning/uiObjectInfoApi';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import TRAVEL_LINE_OBJECT from '@salesforce/schema/Travel_Expense_Line__c';
import EXPENSE_TYPE_FIELD from '@salesforce/schema/Travel_Expense_Line__c.Expense_Type__c';
import CURRENCY_FIELD from '@salesforce/schema/Travel_Expense_Line__c.Currency__c';
import TAX_CODE_FIELD from '@salesforce/schema/Travel_Expense_Line__c.Tax_Code__c';
import saveBillAttachment from '@salesforce/apex/TravelExpenseController.saveBillAttachment';
import saveExpenseLine from '@salesforce/apex/TravelExpenseController.saveExpenseLine';
import updateExpenseLine from '@salesforce/apex/TravelExpenseController.updateExpenseLine';
import deleteExpenseLine from '@salesforce/apex/TravelExpenseController.deleteExpenseLine';
import getBillCounts from '@salesforce/apex/TravelExpenseController.getBillCounts';
import getAttachments from '@salesforce/apex/TravelExpenseController.getAttachments';
import deleteAttachment from '@salesforce/apex/TravelExpenseController.deleteAttachment';
import checkExpenseLimit from '@salesforce/apex/TravelExpenseController.checkExpenseLimit';
import getToken from '@salesforce/apex/OCRController.getToken';
import getOrRefreshToken from '@salesforce/apex/OCRController.getOrRefreshToken';
import digitizeDocument from '@salesforce/apex/OCRController.digitizeDocument';
import pollDigitizationResult from '@salesforce/apex/OCRController.pollDigitizationResult';
import extractFields from '@salesforce/apex/OCRController.extractFields';
import { loadScript } from 'lightning/platformResourceLoader';
import JSPDF from '@salesforce/resourceUrl/jspdf';
export default class TravelExpenseLines extends LightningElement {

    @track isExpensePickerOpen = false;
    @track isExpenseSubPickerOpen = false;
    @track isDeleteConfirmOpen = false;
    @track isLimitWarningOpen = false;
    @track limitWarningMessage = '';
    _pendingSaveAction = null;
    @track pendingDeleteSNo = null;
    @track editAttachments = [];   // list of {id, title, ext} for edit modal
    @track isLoadingAttachments = false;
    jsPdfLoading = false;
    pendingFileType = null;

    @track lines = [];
    @track visibleLines = [];
    @track pageSize = 10;
    @track isModalOpen = false;
    @track isAddLineOpen = false;
    @track isEditLineOpen = false;
    @track isSavingLine = false;
    @track isOcrProcessing = false;
    @track addLineError = '';
    @track newLine = this.emptyLine();
    @track editLine = null;

    @api isIndia;
    @api countryId;
    @api startDate;
    @api endDate;
    @api expenseId;
    @api expenseName;
    @api isLocked = false;

    get showRegion()    { return this.isIndia === true; }
    get isMobile()      { return /Android|iPhone|iPad|iPod/i.test(navigator.userAgent); }
    get isProcessing()  { return this.isSavingLine; }
    get processingMessage() {
        if (this.newLine && this.newLine.billFiles && this.newLine.billFiles.length) return 'Uploading bill, please wait...';
        return 'Saving...';
    }
    get expenseTypeOptionsWithSelected() {
        const current = this.editLine ? this.editLine.expenseType : (this.newLine ? this.newLine.expenseType : '');
        return this.expenseTypeOptions.map(o => ({ ...o, isSelected: o.value === current }));
    }

    get filteredExpenseTypeOptions() {
        const tile = this._pendingCaptureTile;
        if (!tile) return [];
        return this.expenseTypeOptions.filter(o =>
            this._tileCodeMap[tile] && this._tileCodeMap[tile].some(code => o.value.startsWith(code))
        );
    }
    get currencyOptionsWithSelected() {
        const current = this.editLine ? this.editLine.currency : (this.newLine ? this.newLine.currency : '');
        return this.currencyOptions.map(o => ({ ...o, isSelected: o.value === current }));
    }
    get taxCodeOptionsWithSelected() {
        const current = this.editLine ? this.editLine.taxCode : (this.newLine ? this.newLine.taxCode : '');
        return this.taxCodeOptions.map(o => ({ ...o, isSelected: o.value === current }));
    }

    recordTypeId = '012000000000000AAA';
    expenseTypeOptions = [];
    currencyOptions = [];
    taxCodeOptions = [];

    @wire(getObjectInfo, { objectApiName: TRAVEL_LINE_OBJECT })
    wiredObjectInfo({ data }) {
        if (data) this.recordTypeId = data.defaultRecordTypeId;
    }

    connectedCallback() {
        this.jsPdfLoading = true;
        loadScript(this, JSPDF)
            .then(() => { this.jsPdfLoading = false; })
            .catch(e => { this.jsPdfLoading = false; console.error('jsPDF load failed', e); });
        // Pre-warm UiPath token in background
        getOrRefreshToken()
            .then(token => {
                this._cachedToken  = token;
                this._tokenExpiry  = Date.now() + (55 * 60 * 1000); // 55 min safe window
                console.log('UiPath token pre-warmed');
            })
            .catch(() => { console.log('Token pre-warm failed, will retry on use'); });
    }

    disconnectedCallback() {
        this.unlockScroll();
    }

    @wire(getPicklistValues, { recordTypeId: '$recordTypeId', fieldApiName: EXPENSE_TYPE_FIELD })
    wiredExpenseType({ data }) {
        if (data) this.expenseTypeOptions = data.values.map(v => ({ label: v.label, value: v.label }));
    }

    @wire(getPicklistValues, { recordTypeId: '$recordTypeId', fieldApiName: CURRENCY_FIELD })
    wiredCurrency({ data }) {
        if (data) this.currencyOptions = data.values.map(v => ({ label: v.label, value: v.label }));
    }

    @wire(getPicklistValues, { recordTypeId: '$recordTypeId', fieldApiName: TAX_CODE_FIELD })
    wiredTaxCode({ data }) {
        if (data) this.taxCodeOptions = data.values.map(v => ({ label: v.label, value: v.label }));
    }

    emptyLine() {
        return {
            expenseType: '', amount: null, currency: '', taxCode: '',
            regionCode: '', townName: '', grade: '', gradeClass: '',
            fromDate: null, toDate: null, description: '', location: '',
            gstinNo: '', billFiles: [], billBase64: null, billContentType: null,
            selectedTile: '', stateId: '', districtId: ''
        };
    }

    // ─── Public API ───
    @api
    initLines() {
        this.lines = [];
        this.visibleLines = [];
    }

    @api
    loadLines(savedLines) {
        this.lines = savedLines.map((l, i) => ({
            sNo:              String(i + 1).padStart(3, '0'),
            sfId:             l.Id,
            lineName:         l.Name || '',
            expenseType:      l.Expense_Type__c || '',
            expenseTypeLabel: l.Expense_Type__c || '',
            amount:           l.Amount__c || null,
            currency:         l.Currency__c || '',
            taxCode:          l.Tax_Code__c || '',
            regionCode:       l.Region_Code__c || '',
            townName:         l.Town_Name__c || '',
            grade:            l.Grade__c || '',
            gradeClass:       this.getGradeClass(l.Grade__c || ''),
            stateId:          l.State_Id__c || '',
            districtId:       l.District_Id__c || '',
            fromDate:         l.From_Date__c || '',
            toDate:           l.To_Date__c || '',
            description:      l.Description__c || '',
            location:         l.Location__c || '',
            gstinNo:          l.GSTIN_No__c || '',
            hasError:         l.Has_Error__c || false,
            sapErrorMessage:  l.SAP_Error_Message__c || '',
            rowClass:         'line-row',
            billCount:        0
        }));
        this.visibleLines = this.lines.slice(0, this.pageSize);
        // Fetch real bill counts from Salesforce
        if (this.expenseId) {
            getBillCounts({ expenseId: this.expenseId })
                .then(counts => {
                    this.lines = this.lines.map(l => ({
                        ...l,
                        billCount: counts[l.sfId] || 0
                    }));
                    this.visibleLines = this.lines.slice(0, this.pageSize);
                })
                .catch(() => {});
        }
    }

    @api
    getLines() {
        return this.lines.map(l => ({ Id: l.sfId, sNo: l.sNo, Name: l.lineName }));
    }

    // ─── Scroll Lock (mobile-safe) ───
    _scrollY = 0;
    _lockTimer = null;
    _cachedToken = null;
    _tokenExpiry = null;
    _regionLookupFor = 'add';
    _pendingCaptureTile = null;

    _tileCodeMap = {
        'Stay':   ['1000', '1012', '2000', '2012', '3000', '3012'],
        'Travel': ['1001', '1008', '1009', '1010', '1011', '2001', '2008', '2009', '2010', '2011', '3001', '3008', '3009', '3011'],
        'Flight': ['1007', '2007', '3007'],
        'Food':   ['1002', '1006', '2002', '3002'],
        'Others': ['1003', '1004', '1005', '2003', '2004', '2005', '3003']
    };

    get tileOptions() {
        return [
            { label: 'Travel',  value: 'Travel',  icon: 'utility:routing_offline' },
            { label: 'Flight',  value: 'Flight',  icon: 'utility:plane' },
            { label: 'Stay',    value: 'Stay',    icon: 'utility:home' },
            { label: 'Food',    value: 'Food',    icon: 'utility:food_and_drink' },
            { label: 'Others',  value: 'Others',  icon: 'utility:list' }
        ].map(t => ({
            ...t,
            tileClass: this._getActiveTile() === t.value ? 'exp-tile exp-tile-active' : 'exp-tile'
        }));
    }

    _getActiveTile() {
        return this.editLine ? this.editLine.selectedTile : (this.newLine ? this.newLine.selectedTile : '');
    }

    lockScroll() {
        if (this._lockTimer) clearTimeout(this._lockTimer);
        if (this.isMobile) {
            window.scrollTo(0, 0);
            this._scrollY = 0;
            document.body.style.position = 'fixed';
            document.body.style.top = '0';
            document.body.style.width = '100%';
        } else {
            document.body.style.overflow = 'hidden';
        }
    }

    unlockScroll() {
        if (this._lockTimer) {
            clearTimeout(this._lockTimer);
            this._lockTimer = null;
        }
        document.body.style.position = '';
        document.body.style.top = '';
        document.body.style.width = '';
        document.body.style.overflow = '';
    }

    // ─── Quick Capture (top bar) ───
    @track isQuickCapturePickerOpen = false;

    handleQuickCapture() {
        if (!this.expenseId) {
            this.dispatchEvent(new CustomEvent('needsave'));
            return;
        }
        this.newLine = this.emptyLine();
        this.addLineError = '';
        if (this.isMobile) {
            window.scrollTo({ top: 0, behavior: 'instant' });
            document.documentElement.scrollTop = 0;
            document.body.scrollTop = 0;
        }
        this.isQuickCapturePickerOpen = true;
    }

    handleQuickCapturePickerClose() {
        this.isQuickCapturePickerOpen = false;
    }

    handleQuickCapturePickerSelect(event) {
        const picked = event.currentTarget.dataset.value;
        this._pendingCaptureTile = picked;
        this.isQuickCapturePickerOpen = false;
        this.isExpenseSubPickerOpen = true;
    }

    handleExpenseSubPickerSelect(event) {
        const picked = event.currentTarget.dataset.value;
        this.newLine = { ...this.newLine, expenseType: picked };
        this.isExpenseSubPickerOpen = false;
        this._pendingCaptureTile = null;
        if (this.pendingFileType) {
            // came from modal attach/capture button
            const input = this.template.querySelector(`input[data-type="${this.pendingFileType}"]`);
            if (input) input.click();
            this.pendingFileType = null;
        } else {
            // came from quick capture button
            const input = this.template.querySelector('.quick-capture-input');
            if (input) input.click();
        }
    }

    handleExpenseSubPickerClose() {
        this.isExpenseSubPickerOpen = false;
        this._pendingCaptureTile = null;
    }

    handleQuickCaptureFile(event) {
        const files = Array.from(event.target.files);
        if (!files.length) return;
        const file = files[0];
        this.newLine = { ...this.newLine, billFiles: [file] };
        if (this.isMobile) {
            window.scrollTo({ top: 0, behavior: 'instant' });
            document.documentElement.scrollTop = 0;
            document.body.scrollTop = 0;
        }
        this.isAddLineOpen = true;
        this.lockScroll();
        this.runOCR(file);
        event.target.value = '';
    }

    handleTileSelect(event) {
        const tile = event.currentTarget.dataset.value;
        if (this.editLine) {
            this.editLine = { ...this.editLine, selectedTile: tile, expenseType: '' };
        } else {
            this.newLine = { ...this.newLine, selectedTile: tile, expenseType: '' };
        }
    }

    async _checkLimit(line) {
        if (!line.regionCode || !line.expenseType || !line.fromDate || !line.toDate) return null;
        try {
            const limit = await checkExpenseLimit({
                fromDate:    line.fromDate,
                toDate:      line.toDate,
                expenseType: line.expenseType,
                tehsil:      line.regionCode
            });
            return limit ? parseFloat(limit) : null;
        } catch (e) {
            return null;
        }
    }

    // ─── Add Line ───
    handleAddLine() {
        if (!this.expenseId) {
            this.dispatchEvent(new CustomEvent('needsave'));
            return;
        }
        this.newLine = this.emptyLine();
        this.addLineError = '';
        this.isAddLineOpen = true;
        this.lockScroll();
        Promise.resolve().then(() => {
            this.template.querySelectorAll('.add-modal-container select.modal-select').forEach(sel => {
                const field = sel.dataset.field;
                const val = field ? (this.newLine[field] || '') : '';
                sel.value = val;
            });
        });
    }

    handleCloseAddLine() {
        this.isAddLineOpen = false;
        this.addLineError = '';
        this.unlockScroll();
    }

    handleModalFieldChange(event) {
        const field = event.target.dataset.field;
        this.newLine = { ...this.newLine, [field]: event.target.value };
    }

    async handleSaveLine() {
        if (!this.validateNewLine()) return;
        // ─── SAP Limit Check ───
        const limit = await this._checkLimit(this.newLine);
        if (limit !== null && parseFloat(this.newLine.amount) > limit) {
            this.limitWarningMessage = `Amount ₹${this.newLine.amount} exceeds the allowed limit of ₹${limit} for this expense. Do you still want to save?`;
            this._pendingSaveAction = 'save';
            this.isLimitWarningOpen = true;
            return;
        }
        await this._doSaveLine();
    }

    async _doSaveLine() {
        if (!this.validateNewLine()) return;
        this.isSavingLine = true;
        this.addLineError = '';
        let lineId = null;
        try {
            lineId = await saveExpenseLine({
                expenseId:    this.expenseId,
                expenseName:  this.expenseName || 'EXP',
                expenseType:  this.newLine.expenseType,
                amount:       parseFloat(this.newLine.amount),
                currencyCode: this.newLine.currency,
                taxCode:      this.newLine.taxCode || null,
                regionCode:   this.newLine.regionCode || null,
                fromDate:     this.newLine.fromDate || null,
                toDate:       this.newLine.toDate || null,
                description:  this.newLine.description || null,
                location:     this.newLine.location || null,
                gstinNo:      this.newLine.gstinNo || null,
                townName:     this.newLine.townName || null,
                grade:        this.newLine.grade || null,
                stateId:      this.newLine.stateId || null,
                districtId:   this.newLine.districtId || null
            });
        } catch (error) {
            this.addLineError = this.getFriendlyError(error);
            this.isSavingLine = false;
            return;
        }

        // Upload all bill files
        let billUploaded = false;
        if (this.newLine.billFiles && this.newLine.billFiles.length) {
            for (let i = 0; i < this.newLine.billFiles.length; i++) {
                const billFile = this.newLine.billFiles[i];
                const isLastFile = i === this.newLine.billFiles.length - 1;
                try {
                    if (isLastFile && this.newLine.billBase64) {
                        // Last file was OCR-processed — use the prepared base64
                        // eslint-disable-next-line no-await-in-loop
                        await saveBillAttachment({
                            recordId:    lineId,
                            fileName:    billFile.name.replace(/\.[^.]+$/, '') + '.pdf',
                            base64Data:  this.newLine.billBase64,
                            contentType: this.newLine.billContentType
                        });
                    } else {
                        // eslint-disable-next-line no-await-in-loop
                        await this.uploadFile(billFile, lineId);
                    }
                    billUploaded = true;
                } catch (uploadError) {
                    this.showToast('Line Saved', `Bill ${i + 1} upload failed. You can attach it later.`, 'warning');
                }
            }
        }

        const expTypeLabel = this.expenseTypeOptions.find(o => o.value === this.newLine.expenseType);
        this.lines = [...this.lines, {
            sNo:              String(this.lines.length + 1).padStart(3, '0'),
            sfId:             lineId,
            lineName:         `${this.expenseName || 'EXP'}-${this.newLine.expenseType}-${this.newLine.amount}`,
            expenseType:      this.newLine.expenseType,
            expenseTypeLabel: expTypeLabel ? expTypeLabel.label : this.newLine.expenseType,
            amount:           parseFloat(this.newLine.amount),
            currency:         this.newLine.currency,
            taxCode:          this.newLine.taxCode,
            regionCode:       this.newLine.regionCode,
            townName:         this.newLine.townName,
            grade:            this.newLine.grade,
            gradeClass:       this.newLine.gradeClass,
            fromDate:         this.newLine.fromDate,
            toDate:           this.newLine.toDate,
            description:      this.newLine.description,
            location:         this.newLine.location,
            gstinNo:          this.newLine.gstinNo,
            hasError:         false,
            sapErrorMessage:  '',
            rowClass:         'line-row',
            selectedTile:     this.newLine.selectedTile || '',
            stateId:          this.newLine.stateId || '',
            districtId:       this.newLine.districtId || '',
            billCount:        (this.newLine.billFiles && this.newLine.billFiles.length && billUploaded) ? this.newLine.billFiles.length : 0
        }];
        this.visibleLines = this.lines.slice(0, this.pageSize);
        this.isAddLineOpen = false;
        this.isSavingLine = false;
        this.unlockScroll();
        this.showToast('Expense Added!', `${this.newLine.expenseType} — ${this.newLine.currency} ${this.newLine.amount} added.`, 'success');
    }

    // ─── Edit Line ───
    handleEditLine(event) {
        const sNo = event.currentTarget.dataset.sno;
        const line = this.lines.find(l => l.sNo === sNo);
        if (!line) return;
        this.editLine = {
            sNo: line.sNo, sfId: line.sfId,
            expenseType: line.expenseType, amount: line.amount,
            currency: line.currency, taxCode: line.taxCode,
            regionCode: line.regionCode || '', townName: line.townName || '',
            grade: line.grade || '', gradeClass: line.gradeClass || '',
            fromDate: line.fromDate || '', toDate: line.toDate || '',
            description: line.description || '', location: line.location || '',
            gstinNo: line.gstinNo || '', billCount: line.billCount || 0,
            selectedTile: line.selectedTile || '',
            stateId: line.stateId || '', districtId: line.districtId || ''
        };
        this.editAttachments = [];
        this.addLineError = '';
        this.isEditLineOpen = true;
        this.lockScroll();
        this.isLoadingAttachments = true;
        getAttachments({ lineId: line.sfId })
            .then(atts => { this.editAttachments = atts; })
            .catch(() => {})
            .finally(() => { this.isLoadingAttachments = false; });
    }

    handleCloseEditLine() {
        this.isEditLineOpen = false;
        this.addLineError = '';
        this.editAttachments = [];
        this.unlockScroll();
    }

    handleEditFieldChange(event) {
        const field = event.target.dataset.field;
        this.editLine = { ...this.editLine, [field]: event.target.value };
    }

    handleEditAttachClick() {
        this.template.querySelector('input[data-type="edit-attach"]').click();
    }

    handleEditCaptureClick() {
        const type = this.isMobile ? 'edit-capture' : 'edit-attach';
        this.template.querySelector(`input[data-type="${type}"]`).click();
    }

    async handleEditBillFile(event) {
        const files = Array.from(event.target.files);
        if (!files.length || !this.editLine) return;
        this.isSavingLine = true;
        try {
            for (const file of files) {
                // eslint-disable-next-line no-await-in-loop
                const { base64, contentType } = await this.prepareImage(file);
                const fileName = file.name.replace(/\.[^.]+$/, '') + '.pdf';
                // eslint-disable-next-line no-await-in-loop
                await saveBillAttachment({
                    recordId:    this.editLine.sfId,
                    fileName:    fileName,
                    base64Data:  base64,
                    contentType: contentType
                });
            }
            // Refresh attachment list and count
            const atts = await getAttachments({ lineId: this.editLine.sfId });
            this.editAttachments = atts;
            this.editLine = { ...this.editLine, billCount: atts.length };
            this.lines = this.lines.map(l => l.sNo === this.editLine.sNo
                ? { ...l, billCount: atts.length } : l);
            this.visibleLines = this.lines.slice(0, this.pageSize);
            this.showToast('Bill Uploaded', `${files.length} file(s) attached successfully.`, 'success');
        } catch (e) {
            this.showToast('Upload Failed', this.getFriendlyError(e), 'error');
        } finally {
            this.isSavingLine = false;
        }
    }

    async handleDeleteAttachment(event) {
        const docId = event.currentTarget.dataset.id;
        try {
            await deleteAttachment({ contentDocumentId: docId });
            this.editAttachments = this.editAttachments.filter(a => a.id !== docId);
            this.editLine = { ...this.editLine, billCount: this.editAttachments.length };
            this.lines = this.lines.map(l => l.sNo === this.editLine.sNo
                ? { ...l, billCount: this.editAttachments.length } : l);
            this.visibleLines = this.lines.slice(0, this.pageSize);
            this.showToast('Removed', 'Attachment deleted.', 'info');
        } catch (e) {
            this.showToast('Delete Failed', this.getFriendlyError(e), 'error');
        }
    }

    async handleUpdateLine() {
        if (!this.validateEditLine()) return;
        // ─── SAP Limit Check ───
        const limit = await this._checkLimit(this.editLine);
        if (limit !== null && parseFloat(this.editLine.amount) > limit) {
            this.limitWarningMessage = `Amount ₹${this.editLine.amount} exceeds the allowed limit of ₹${limit} for this expense. Do you still want to update?`;
            this._pendingSaveAction = 'update';
            this.isLimitWarningOpen = true;
            return;
        }
        await this._doUpdateLine();
    }

    async _doUpdateLine() {
        if (!this.validateEditLine()) return;
        this.isSavingLine = true;
        this.addLineError = '';
        try {
            await updateExpenseLine({
                lineId:       this.editLine.sfId,
                expenseType:  this.editLine.expenseType,
                amount:       parseFloat(this.editLine.amount),
                currencyCode: this.editLine.currency,
                taxCode:      this.editLine.taxCode || null,
                regionCode:   this.editLine.regionCode || null,
                fromDate:     this.editLine.fromDate || null,
                toDate:       this.editLine.toDate || null,
                description:  this.editLine.description || null,
                location:     this.editLine.location || null,
                gstinNo:      this.editLine.gstinNo || null,
                townName:     this.editLine.townName || null,
                grade:        this.editLine.grade || null,
                stateId:      this.editLine.stateId || null,
                districtId:   this.editLine.districtId || null
            });
            const expTypeLabel = this.expenseTypeOptions.find(o => o.value === this.editLine.expenseType);
            this.lines = this.lines.map(l => l.sNo === this.editLine.sNo ? {
                ...l,
                expenseType:      this.editLine.expenseType,
                expenseTypeLabel: expTypeLabel ? expTypeLabel.label : this.editLine.expenseType,
                amount:           parseFloat(this.editLine.amount),
                currency:         this.editLine.currency,
                taxCode:          this.editLine.taxCode,
                regionCode:       this.editLine.regionCode,
                townName:         this.editLine.townName,
                grade:            this.editLine.grade,
                gradeClass:       this.editLine.gradeClass,
                stateId:          this.editLine.stateId || '',
                districtId:       this.editLine.districtId || '',
                fromDate:         this.editLine.fromDate,
                toDate:           this.editLine.toDate,
                description:      this.editLine.description,
                location:         this.editLine.location,
                gstinNo:          this.editLine.gstinNo
            } : l);
            this.visibleLines = this.lines.slice(0, this.pageSize);
            this.isEditLineOpen = false;
            this.unlockScroll();
            this.showToast('Updated!', 'Expense line updated successfully.', 'success');
        } catch (error) {
            this.addLineError = this.getFriendlyError(error);
        } finally {
            this.isSavingLine = false;
        }
    }

    handleLimitWarningCancel() {
        this.isLimitWarningOpen = false;
        this._pendingSaveAction = null;
    }

    async handleLimitWarningProceed() {
        this.isLimitWarningOpen = false;
        if (this._pendingSaveAction === 'save') {
            this._pendingSaveAction = null;
            await this._doSaveLine();
        } else if (this._pendingSaveAction === 'update') {
            this._pendingSaveAction = null;
            await this._doUpdateLine();
        }
    }

    // ─── Delete Line ───
    handleDeleteLine(event) {
        const sNo = event.currentTarget.dataset.sno;
        this.pendingDeleteSNo = sNo;
        this.isDeleteConfirmOpen = true;
    }

    handleDeleteCancel() {
        this.isDeleteConfirmOpen = false;
        this.pendingDeleteSNo = null;
    }

    async handleDeleteConfirm() {
        const sNo = this.pendingDeleteSNo;
        this.isDeleteConfirmOpen = false;
        this.pendingDeleteSNo = null;
        const line = this.lines.find(l => l.sNo === sNo);
        if (!line) return;
        try {
            await deleteExpenseLine({ lineId: line.sfId });
            this.lines = this.lines.filter(l => l.sNo !== sNo)
                .map((l, i) => ({ ...l, sNo: String(i + 1).padStart(3, '0') }));
            this.visibleLines = this.lines.slice(0, this.pageSize);
            this.showToast('Deleted', 'Expense removed.', 'info');
        } catch (error) {
            this.showToast('Delete Failed', this.getFriendlyError(error), 'error');
        }
    }

    // ─── Validation ───
    validateNewLine() {
        const errors = [];
        if (!this.newLine.expenseType)                        errors.push('Expense Type is required');
        if (!this.newLine.amount || this.newLine.amount <= 0) errors.push('Amount must be greater than zero');
        if (!this.newLine.currency)                           errors.push('Currency is required');
        if (!this.newLine.fromDate)                           errors.push('From Date is required');
        if (!this.newLine.toDate)                             errors.push('To Date is required');
        if (this.newLine.fromDate && this.newLine.toDate && this.newLine.toDate < this.newLine.fromDate)
            errors.push('To Date cannot be before From Date');
        if (this.startDate && this.newLine.fromDate && this.newLine.fromDate < this.startDate.substring(0, 10))
            errors.push(`From Date cannot be before trip start date (${this.startDate.substring(0, 10)})`);
        if (this.endDate && this.newLine.toDate && this.newLine.toDate > this.endDate.substring(0, 10))
            errors.push(`To Date cannot be after trip end date (${this.endDate.substring(0, 10)})`);
        if (errors.length > 0) { this.addLineError = errors.join(' • '); return false; }
        return true;
    }

    validateEditLine() {
        const errors = [];
        if (!this.editLine.expenseType)                          errors.push('Expense Type is required');
        if (!this.editLine.amount || this.editLine.amount <= 0)  errors.push('Amount must be greater than zero');
        if (!this.editLine.currency)                             errors.push('Currency is required');
        if (!this.editLine.fromDate)                             errors.push('From Date is required');
        if (!this.editLine.toDate)                               errors.push('To Date is required');
        if (this.editLine.fromDate && this.editLine.toDate && this.editLine.toDate < this.editLine.fromDate)
            errors.push('To Date cannot be before From Date');
        if (this.startDate && this.editLine.fromDate && this.editLine.fromDate < this.startDate.substring(0, 10))
            errors.push(`From Date cannot be before trip start date (${this.startDate.substring(0, 10)})`);
        if (this.endDate && this.editLine.toDate && this.editLine.toDate > this.endDate.substring(0, 10))
            errors.push(`To Date cannot be after trip end date (${this.endDate.substring(0, 10)})`);
        if (errors.length > 0) { this.addLineError = errors.join(' • '); return false; }
        return true;
    }

    @track _currentStateId = '';
    @track _currentDistrictId = '';
    @track _currentRegionCode = '';
    @track _currentTownName = '';
    @track _currentGrade = '';

    // ─── Region Lookup ───
    handleModalRegionLookup() {
        this._regionLookupFor   = 'add';
        this._currentStateId    = this.newLine?.stateId    || '';
        this._currentDistrictId = this.newLine?.districtId || '';
        this._currentRegionCode = this.newLine?.regionCode || '';
        this._currentTownName   = this.newLine?.townName   || '';
        this._currentGrade      = this.newLine?.grade      || '';
        const modal = this.template.querySelector('c-region-lookup-modal');
        if (modal) modal.openWithPreSelection(
            this._currentStateId,
            this._currentDistrictId,
            this._currentRegionCode,
            this._currentTownName,
            this._currentGrade
        );
    }

    handleEditRegionLookup() {
        this._regionLookupFor   = 'edit';
        this._currentStateId    = this.editLine?.stateId    || '';
        this._currentDistrictId = this.editLine?.districtId || '';
        this._currentRegionCode = this.editLine?.regionCode || '';
        this._currentTownName   = this.editLine?.townName   || '';
        this._currentGrade      = this.editLine?.grade      || '';
        const modal = this.template.querySelector('c-region-lookup-modal');
        if (modal) modal.openWithPreSelection(
            this._currentStateId,
            this._currentDistrictId,
            this._currentRegionCode,
            this._currentTownName,
            this._currentGrade
        );
    }

    get currentStateId()    { return this._currentStateId; }
    get currentDistrictId() { return this._currentDistrictId; }
    get currentRegionCode() { return this._currentRegionCode; }
    get currentTownName()   { return this._currentTownName; }
    get currentGrade()      { return this._currentGrade; }

    handleRegionSelected(event) {
        const { regionCode, townName, grade, stateId, districtId } = event.detail;
        if (this._regionLookupFor === 'edit') {
            this.editLine = { ...this.editLine, regionCode, townName, grade, gradeClass: this.getGradeClass(grade), stateId, districtId };
        } else {
            this.newLine = { ...this.newLine, regionCode, townName, grade, gradeClass: this.getGradeClass(grade), stateId, districtId };
        }
        this.isModalOpen = false;
    }

    handleModalClose() { this.isModalOpen = false; }

    // ─── Bill Handling ───
    handleModalAttachClick() {
        if (this.newLine.expenseType) {
            this.pendingFileType = 'modal-attach';
            this.template.querySelector('input[data-type="modal-attach"]').click();
        } else {
            this.pendingFileType = 'modal-attach';
            this.isExpensePickerOpen = true;
        }
    }

    handleModalCaptureClick() {
        const type = this.isMobile ? 'modal-capture' : 'modal-attach';
        if (this.newLine.expenseType) {
            this.pendingFileType = type;
            this.template.querySelector(`input[data-type="${type}"]`).click();
        } else {
            this.pendingFileType = type;
            this.isExpensePickerOpen = true;
        }
    }

    handleExpensePickerSelect(event) {
        const picked = event.currentTarget.dataset.value;
        this._pendingCaptureTile = picked;
        this.isExpensePickerOpen = false;
        this.isExpenseSubPickerOpen = true;
    }

    handleExpensePickerClose() {
        this.isExpensePickerOpen = false;
    }

    stopPropagation(event) {
        event.stopPropagation();
    }

    stopScrollPropagation(event) {
        event.stopPropagation();
    }

    handleModalBillFile(event) {
        const files = Array.from(event.target.files);
        if (!files.length) return;
        const file = files[0];
        // Add to billFiles array — keep all previously attached files
        const updatedFiles = [...(this.newLine.billFiles || []), file];
        this.newLine = { ...this.newLine, billFiles: updatedFiles, billBase64: null, billContentType: null };
        this.runOCR(file);
    }

    async runOCR(file) {
    this.isOcrProcessing = true;
    this.addLineError = '';
    try {
        const t0 = Date.now();
        const { base64, contentType } = await this.prepareImage(file);
        const t1 = Date.now();
        this.newLine = { ...this.newLine, billBase64: base64, billContentType: contentType };

        // ── Single token fetch, reused across all 3 steps ──
        const result = await this.processOCR(base64, contentType);
        const t2 = Date.now();

        this.showToast('OCR Timing', 'Prepare:' + (t1-t0) + 'ms | OCR Total:' + (t2-t1) + 'ms | Grand Total:' + (t2-t0) + 'ms', 'info');

        if (!result) {
            this.showToast('Bill Attached', 'Could not read bill automatically. Please fill fields manually.', 'info');
            return;
        }

        let updated = { ...this.newLine };
        if (result.amount      && !updated.amount)      updated.amount      = result.amount;
        if (result.date        && !updated.fromDate)    updated.fromDate    = result.date;
        if (result.toDate      && !updated.toDate)      updated.toDate      = result.toDate;
        else if (result.date   && !updated.toDate)      updated.toDate      = result.date;
        if (result.gstin       && !updated.gstinNo)     updated.gstinNo     = result.gstin;
        if (result.currency    && !updated.currency)    updated.currency    = result.currency;
        if (result.taxCode     && !updated.taxCode)     updated.taxCode     = result.taxCode;
        if (result.description && !updated.description) updated.description = result.description;
        if (result.location    && !updated.location)    updated.location    = result.location;
        this.newLine = updated;

        if (result.amount || result.date || result.gstin) {
            this.showToast('Bill Scanned!', 'Data extracted. Please verify before saving.', 'success');
        } else {
            this.showToast('Bill Attached', 'No data extracted. Please fill fields manually.', 'info');
        }
    } catch (e) {
        const raw = e.body?.message || e.message || '';
        let friendly = 'Could not read bill automatically. Please fill fields manually.';
        if (raw.includes('Token'))        friendly = 'Connection to bill reader failed. Please try again.';
        if (raw.includes('Digitize'))     friendly = 'Could not read bill. Please take a clearer photo.';
        if (raw.includes('Digitization')) friendly = 'Bill image quality is too low. Please retake the photo.';
        if (raw.includes('Extract'))      friendly = 'Bill was read but data could not be extracted. Please fill manually.';
        if (raw.includes('Poll'))         friendly = 'Bill processing timed out. Please try again.';
        this.showToast('Bill Attached', friendly, 'warning');
    } finally {
        this.isOcrProcessing = false;
    }
}

    prepareImage(file) {
        return new Promise((resolve, reject) => {
            if (file.type === 'application/pdf') {
                if (file.size > 8 * 1024 * 1024) {
                    reject(new Error('File is too large. Please use a file under 8MB.'));
                    return;
                }
                const reader = new FileReader();
                reader.onload = () => resolve({ base64: reader.result.split(',')[1], contentType: 'application/pdf' });
                reader.onerror = reject;
                reader.readAsDataURL(file);
                return;
            }
            if (this.jsPdfLoading) {
                reject(new Error('Bill reader is still loading. Please try again in a moment.'));
                return;
            }
            if (!window.jspdf || !window.jspdf.jsPDF) {
                reject(new Error('Bill reader failed to load. Please refresh and try again.'));
                return;
            }
            const img = new Image();
            const objectUrl = URL.createObjectURL(file);
            img.onload = () => {
                URL.revokeObjectURL(objectUrl);
                const MAX = 1200;
                let w = img.width;
                let h = img.height;
                if (w > MAX || h > MAX) {
                    if (w > h) { h = Math.round(h * MAX / w); w = MAX; }
                    else       { w = Math.round(w * MAX / h); h = MAX; }
                }
                const canvas = document.createElement('canvas');
                canvas.width  = w;
                canvas.height = h;
                canvas.getContext('2d').drawImage(img, 0, 0, w, h);
                const imgData   = canvas.toDataURL('image/jpeg', 0.7);
                const pdfWidth  = 210;
                const pdfHeight = Math.round((h / w) * pdfWidth);
                // eslint-disable-next-line no-undef
                const pdf = new window.jspdf.jsPDF({
                    orientation: pdfHeight > pdfWidth ? 'portrait' : 'landscape',
                    unit: 'mm',
                    format: [pdfWidth, pdfHeight]
                });
                pdf.addImage(imgData, 'JPEG', 0, 0, pdfWidth, pdfHeight);
                resolve({ base64: pdf.output('datauristring').split(',')[1], contentType: 'application/pdf' });
            };
            img.onerror = reject;
            img.src = objectUrl;
        });
    }

    handleAttachClick(event) {
        const sNo = event.currentTarget.dataset.sno;
        const input = this.template.querySelector(`input[data-type="attach"][data-sno="${sNo}"]`);
        if (input) input.click();
    }

    handleCaptureClick(event) {
        const sNo = event.currentTarget.dataset.sno;
        const type = this.isMobile ? 'capture' : 'attach';
        const input = this.template.querySelector(`input[data-type="${type}"][data-sno="${sNo}"]`);
        if (input) input.click();
    }

    processBillFiles(event) {
        const sNo = event.target.dataset.sno;
        const files = Array.from(event.target.files);
        if (!files.length) return;
        const line = this.lines.find(l => l.sNo === sNo);
        if (line && line.sfId) files.forEach(file => this.uploadFile(file, line.sfId));
        this.lines = this.lines.map(l => l.sNo === sNo ? { ...l, billCount: (l.billCount || 0) + files.length } : l);
        this.visibleLines = this.lines.slice(0, this.pageSize);
    }

    uploadFile(file, recordId) {
        return new Promise((resolve, reject) => {
            const reader = new FileReader();
            reader.onload = () => {
                const base64 = reader.result.split(',')[1];
                saveBillAttachment({ recordId, fileName: file.name, base64Data: base64, contentType: file.type })
                    .then(() => {
                        this.showToast('Bill Uploaded', `${file.name} attached successfully.`, 'success');
                        resolve();
                    })
                    .catch(error => {
                        this.showToast('Upload Failed', this.getFriendlyError(error), 'error');
                        reject(error);
                    });
            };
            reader.onerror = reject;
            reader.readAsDataURL(file);
        });
    }

    // ─── Pagination & Search ───
    handleShowChange(event) {
        this.pageSize = parseInt(event.target.value, 10);
        this.visibleLines = this.lines.slice(0, this.pageSize);
    }

    handleSearch(event) {
        const term = event.target.value.toLowerCase();
        if (!term) { this.visibleLines = this.lines.slice(0, this.pageSize); return; }
        this.visibleLines = this.lines.filter(line =>
            (line.description || '').toLowerCase().includes(term) ||
            (line.expenseType  || '').toLowerCase().includes(term) ||
            (line.regionCode   || '').toLowerCase().includes(term)
        );
    }

    // ─── Helpers ───
    getGradeClass(grade) {
        if (grade === 'A') return 'grade-badge grade-a';
        if (grade === 'B') return 'grade-badge grade-b';
        if (grade === 'C') return 'grade-badge grade-c';
        return 'grade-badge grade-d';
    }

    showToast(title, message, variant = 'info') {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    async _getToken() {
        if (this._cachedToken && Date.now() < this._tokenExpiry) {
            console.log('Using cached token');
            return this._cachedToken;
        }
        console.log('Fetching token via getOrRefreshToken');
        const token = await getOrRefreshToken();
        this._cachedToken = token;
        this._tokenExpiry = Date.now() + (55 * 60 * 1000);
        return this._cachedToken;
    }

    async processOCR(base64Data, contentType) {
        try {
            const token = await this._getToken();
            console.log('Token ready');
            const documentId = await digitizeDocument({ base64Data, contentType, token });
            console.log('DocumentId:', documentId);
            const documentText = await this._pollUntilSucceeded(documentId, token);
            if (!documentText) throw new Error('Digitization did not return text');
            const extracted = await extractFields({ documentId, documentTextJson: documentText, token });
            console.log('Extracted:', extracted);
            return extracted;
        } catch (error) {
            console.error('OCR Error:', error);
            throw error;
        }
    }

    async _pollUntilSucceeded(documentId, token) {
        const MAX_RETRIES   = 12;
        const POLL_INTERVAL = 2000;
        for (let i = 0; i < MAX_RETRIES; i++) {
            // eslint-disable-next-line no-await-in-loop
            await new Promise(resolve => setTimeout(resolve, POLL_INTERVAL));
            // eslint-disable-next-line no-await-in-loop
            const result = await pollDigitizationResult({ documentId, token });
            console.log(`Poll ${i + 1}: ${result.status}`);
            if (result.status === 'Succeeded') return result.documentText;
            if (result.status === 'Failed') throw new Error('Digitization failed on UiPath side');
        }
        throw new Error('Digitization timed out after max retries');
    }

    getFriendlyError(error) {
        let message = error.body?.message || error.message || 'Something went wrong';
        if (message.includes('FIELD_CUSTOM_VALIDATION_EXCEPTION')) {
            const parts = message.split(':');
            message = parts[parts.length - 1].trim();
        }
        if (message.includes('INSUFFICIENT_ACCESS')) return 'You do not have permission to perform this action.';
        const fieldMap = {
            'From_Date__c':       'From Date',
            'To_Date__c':         'To Date',
            'Expense_Type__c':    'Expense Type',
            'Amount__c':          'Amount',
            'Currency__c':        'Currency',
            'Tax_Code__c':        'Tax Code',
            'Region_Code__c':     'Region Code',
            'Location__c':        'Location',
            'GSTIN_No__c':        'GSTIN No',
            'Description__c':     'Description',
            'Travel_Expense__c':  'Travel Expense'
        };
        Object.entries(fieldMap).forEach(([apiName, label]) => {
            message = message.replace(new RegExp('\\[?' + apiName + '\\]?', 'gi'), label);
        });
        // Strip any remaining bare square brackets
        message = message.replace(/\[([^\]]+)\]/g, '$1');
        return message;
    }
}