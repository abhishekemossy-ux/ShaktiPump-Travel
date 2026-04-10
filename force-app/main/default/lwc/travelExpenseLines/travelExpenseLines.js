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
import getOCRToken from '@salesforce/apex/OCRController.getOCRToken';
import digitizeDocument from '@salesforce/apex/OCRController.digitizeDocument';
import pollDigitizationResult from '@salesforce/apex/OCRController.pollDigitizationResult';
import extractFields from '@salesforce/apex/OCRController.extractFields';
import { loadScript } from 'lightning/platformResourceLoader';
import JSPDF from '@salesforce/resourceUrl/jspdf';
export default class TravelExpenseLines extends LightningElement {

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
    get savingMessage() { return this.newLine && this.newLine.billFile ? 'Uploading bill, please wait...' : 'Saving...'; }
    get isProcessing()  { return this.isSavingLine || this.isOcrProcessing; }
    get processingMessage() {
        if (this.isOcrProcessing) return 'Reading bill, extracting data...';
        if (this.newLine && this.newLine.billFile) return 'Uploading bill, please wait...';
        return 'Saving...';
    }
    get expenseTypeOptionsWithSelected() {
        const current = this.editLine ? this.editLine.expenseType : (this.newLine ? this.newLine.expenseType : '');
        return this.expenseTypeOptions.map(o => ({ ...o, isSelected: o.value === current }));
    }
    get currencyOptionsWithSelected() {
        const current = this.editLine ? this.editLine.currency : (this.newLine ? this.newLine.currency : '');
        return this.currencyOptions.map(o => ({ ...o, isSelected: o.value === current }));
    }
    get taxCodeOptionsWithSelected() {
        const current = this.editLine ? this.editLine.taxCode : (this.newLine ? this.newLine.taxCode : '');
        return this.taxCodeOptions.map(o => ({ ...o, isSelected: o.value === current }));
    }

    recordTypeId;
    expenseTypeOptions = [];
    currencyOptions = [];
    taxCodeOptions = [];

    @wire(getObjectInfo, { objectApiName: TRAVEL_LINE_OBJECT })
    wiredObjectInfo({ data }) {
        if (data) this.recordTypeId = data.defaultRecordTypeId;
    }

    connectedCallback() {
        loadScript(this, JSPDF).catch(e => console.error('jsPDF load failed', e));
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
            gstinNo: '', billFile: null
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
            townName:         '',
            grade:            '',
            gradeClass:       '',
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
    }

    @api
    getLines() {
        return this.lines.map(l => ({ Id: l.sfId, sNo: l.sNo, Name: l.lineName }));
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
    }

    handleCloseAddLine() {
        this.isAddLineOpen = false;
        this.addLineError = '';
    }

    handleModalFieldChange(event) {
        const field = event.target.dataset.field;
        this.newLine = { ...this.newLine, [field]: event.target.value };
    }

    async handleSaveLine() {
        if (!this.validateNewLine()) return;
        this.isSavingLine = true;
        this.addLineError = '';
        try {
            const lineId = await saveExpenseLine({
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
                gstinNo:      this.newLine.gstinNo || null
            });

            if (this.newLine.billFile) await this.uploadFile(this.newLine.billFile, lineId);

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
                billCount:        this.newLine.billFile ? 1 : 0
            }];
            this.visibleLines = this.lines.slice(0, this.pageSize);
            this.isAddLineOpen = false;
            this.showToast('Expense Added!', `${this.newLine.expenseType} — ${this.newLine.currency} ${this.newLine.amount} added.`, 'success');
        } catch (error) {
            this.addLineError = this.getFriendlyError(error);
        } finally {
            this.isSavingLine = false;
        }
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
            gstinNo: line.gstinNo || ''
        };
        this.addLineError = '';
        this.isEditLineOpen = true;
    }

    handleCloseEditLine() {
        this.isEditLineOpen = false;
        this.addLineError = '';
    }

    handleEditFieldChange(event) {
        const field = event.target.dataset.field;
        this.editLine = { ...this.editLine, [field]: event.target.value };
    }

    async handleUpdateLine() {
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
                gstinNo:      this.editLine.gstinNo || null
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
                fromDate:         this.editLine.fromDate,
                toDate:           this.editLine.toDate,
                description:      this.editLine.description,
                location:         this.editLine.location,
                gstinNo:          this.editLine.gstinNo
            } : l);
            this.visibleLines = this.lines.slice(0, this.pageSize);
            this.isEditLineOpen = false;
            this.showToast('Updated!', 'Expense line updated successfully.', 'success');
        } catch (error) {
            this.addLineError = this.getFriendlyError(error);
        } finally {
            this.isSavingLine = false;
        }
    }

    // ─── Delete Line ───
    async handleDeleteLine(event) {
        const sNo = event.currentTarget.dataset.sno;
        const line = this.lines.find(l => l.sNo === sNo);
        if (!line) return;
        // eslint-disable-next-line no-alert
        if (!confirm(`Delete this expense?\n\nType: ${line.expenseType}\nAmount: ${line.currency || ''} ${line.amount}\n\nThis cannot be undone.`)) return;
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
        if (!this.newLine.expenseType)                         errors.push('Expense Type is required');
        if (!this.newLine.amount || this.newLine.amount <= 0)  errors.push('Amount must be greater than zero');
        if (!this.newLine.currency)                            errors.push('Currency is required');
        if (!this.newLine.fromDate)                            errors.push('From Date is required');
        if (!this.newLine.toDate)                              errors.push('To Date is required');
        if (this.newLine.fromDate && this.newLine.toDate && this.newLine.toDate < this.newLine.fromDate)
            errors.push('To Date cannot be before From Date');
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
        if (errors.length > 0) { this.addLineError = errors.join(' • '); return false; }
        return true;
    }

    // ─── Region Lookup ───
    handleModalRegionLookup() { this.isModalOpen = true; }

    handleRegionSelected(event) {
        const { regionCode, townName, grade } = event.detail;
        this.newLine = { ...this.newLine, regionCode, townName, grade, gradeClass: this.getGradeClass(grade) };
        this.isModalOpen = false;
    }

    handleModalClose() { this.isModalOpen = false; }

    // ─── Bill Handling ───
    handleModalAttachClick() {
        const input = this.template.querySelector('input[data-type="modal-attach"]');
        if (input) input.click();
    }

    handleModalCaptureClick() {
        const type = this.isMobile ? 'modal-capture' : 'modal-attach';
        const input = this.template.querySelector(`input[data-type="${type}"]`);
        if (input) input.click();
    }

    handleModalBillFile(event) {
        const files = Array.from(event.target.files);
        if (!files.length) return;
        const file = files[0];
        this.newLine = { ...this.newLine, billFile: file };
        this.runOCR(file);
    }

    async runOCR(file) {
        this.isOcrProcessing = true;
        this.addLineError = '';
        try {
            // Convert image to compressed JPEG via canvas before sending
            // This ensures clean base64, reduces size, and fixes mobile corruption
            const { base64, contentType } = await this.prepareImage(file);

            // Step 1: Get token
            const token = await getOCRToken();

            // Step 2: Digitize
            const documentId = await digitizeDocument({
                base64Data:  base64,
                contentType: contentType,
                token:       token
            });

            // Step 3: Poll until Succeeded (max 12 retries, ~24 seconds)
            let documentText = null;
            for (let i = 0; i < 12; i++) {
                // eslint-disable-next-line no-await-in-loop
                const pollResult = await pollDigitizationResult({
                    documentId: documentId,
                    token:      token
                });
                if (pollResult.status === 'Succeeded') {
                    documentText = pollResult.documentText;
                    break;
                }
                if (pollResult.status === 'Failed') break;
                // eslint-disable-next-line no-await-in-loop
                await new Promise(resolve => setTimeout(resolve, 2000));
            }

            if (!documentText) {
                this.showToast('Bill Attached', 'Could not read bill automatically. Please fill fields manually.', 'info');
                return;
            }

            // Step 4: Extract fields
            const result = await extractFields({
                documentId:       documentId,
                documentTextJson: documentText,
                token:            token
            });

            // Auto-fill only empty fields
            let updated = { ...this.newLine };
if (result.amount)      updated.amount      = result.amount;
if (result.date)        updated.fromDate    = result.date;
if (result.date)        updated.toDate      = result.date;
if (result.gstin)       updated.gstinNo     = result.gstin;
if (result.currency)    updated.currency    = result.currency;   // always overwrite
if (result.taxCode)     updated.taxCode     = result.taxCode;    // always overwrite
if (result.expenseType) updated.expenseType = result.expenseType; // always overwrite
if (result.description && !updated.description) updated.description = result.description;
if (result.location    && !updated.location)    updated.location    = result.location;
if (result.regionCode  && !updated.regionCode)  updated.regionCode  = result.regionCode;
this.newLine = updated;

            if (result.amount || result.date || result.gstin) {
                this.showToast('Bill Scanned!', 'Data extracted. Please verify before saving.', 'success');
            } else {
                this.showToast('Bill Attached', 'No data extracted. Please fill fields manually.', 'info');
            }
        } catch (e) {
            this.showToast('Bill Attached', 'Auto-fill failed: ' + (e.body?.message || e.message || 'Unknown error'), 'warning');
        } finally {
            this.isOcrProcessing = false;
        }
    }

    // Convert any image to compressed JPEG via canvas — fixes mobile corruption and reduces size
    prepareImage(file) {
        return new Promise((resolve, reject) => {
            // PDFs go straight through — no canvas conversion needed
            if (file.type === 'application/pdf') {
                const reader = new FileReader();
                reader.onload = () => resolve({
                    base64:      reader.result.split(',')[1],
                    contentType: 'application/pdf'
                });
                reader.onerror = reject;
                reader.readAsDataURL(file);
                return;
            }

            // Images: draw on canvas and export as JPEG at 80% quality
            const img = new Image();
            const objectUrl = URL.createObjectURL(file);
            // In prepareImage, replace the image section with this:
img.onload = () => {
    URL.revokeObjectURL(objectUrl);
    const MAX = 1600;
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

    // Convert to PDF using jsPDF
    const imgData = canvas.toDataURL('image/jpeg', 0.8);
    
    // A4 size in mm
    const pdfWidth  = 210;
    const pdfHeight = Math.round((h / w) * pdfWidth);
    
    // eslint-disable-next-line no-undef
    const pdf = new window.jspdf.jsPDF({
        orientation: pdfHeight > pdfWidth ? 'portrait' : 'landscape',
        unit: 'mm',
        format: [pdfWidth, pdfHeight]
    });
    pdf.addImage(imgData, 'JPEG', 0, 0, pdfWidth, pdfHeight);
    const pdfBase64 = pdf.output('datauristring').split(',')[1];
    
    resolve({
        base64:      pdfBase64,
        contentType: 'application/pdf'
    });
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

    handleBillAttach(event)  { this.processBillFiles(event); }
    handleBillCapture(event) { this.processBillFiles(event); }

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

    getFriendlyError(error) {
        const message = error.body?.message || error.message || 'Something went wrong';
        if (message.includes('FIELD_CUSTOM_VALIDATION_EXCEPTION')) {
            const parts = message.split(':');
            return parts[parts.length - 1].trim();
        }
        if (message.includes('INSUFFICIENT_ACCESS')) return 'You do not have permission to perform this action.';
        return message;
    }
}
