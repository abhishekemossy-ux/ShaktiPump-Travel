import { LightningElement, track, wire } from 'lwc';
import { getPicklistValues, getObjectInfo } from 'lightning/uiObjectInfoApi';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import TRAVEL_EXPENSE_OBJECT from '@salesforce/schema/Travel_Expense__c';
import COST_CENTER_FIELD from '@salesforce/schema/Travel_Expense__c.Cost_Center__c';
import getCountries from '@salesforce/apex/TravelExpenseController.getCountries';
import saveTravelExpense from '@salesforce/apex/TravelExpenseController.saveTravelExpense';
import submitSession from '@salesforce/apex/TravelExpenseController.submitSession';
import getDraftExpense from '@salesforce/apex/TravelExpenseController.getDraftExpense';
import getExpenseLines from '@salesforce/apex/TravelExpenseController.getExpenseLines';

export default class TravelExpenseForm extends LightningElement {

    // ─── Form Fields ───
    @track startDateTime = null;
    @track endDateTime = null;
    @track country = '';
    @track isIndia = false;
    @track location = '';
    @track costCenter = '';
    @track companyPaid = false;

    // ─── UI State ───
    @track isLoading = true;
    @track showSuccess = false;
    @track showError = false;
    @track errorMessage = '';
    @track successMessage = '';
    @track expenseNumber = '';
    @track expenseId = null;
    @track status = null;
    @track isSubmitConfirmOpen = false;
    @track isStartNewConfirmOpen = false;

    // ─── Session ───
    @track showSessionBanner = false;
    @track draftSummary = '';
    @track _isSessionUser = false;
    @track showSelects = true;
    _draftRecord = null;

    get isDraft()  { return this.status === 'Draft' && this._isSessionUser; }
    get isNew()     { return !this.status; }
    get isLocked()  { return this._isSessionUser && this.status === 'Submitted'; }
    get submitLineCount() { 
        const linesComp = this.template.querySelector('c-travel-expense-lines');
        return linesComp ? linesComp.getLines().length : 0;
    }

    recordTypeId = '012000000000000AAA'; // master record type default — overridden by wire if custom record types exist
    countryOptions = [];
    costCenterOptions = [];

    @wire(getObjectInfo, { objectApiName: TRAVEL_EXPENSE_OBJECT })
    wiredObjectInfo({ data, error }) {
        if (data) this.recordTypeId = data.defaultRecordTypeId;
        else if (error) this.showToast('Error', 'Failed to load form configuration.', 'error');
    }

    @wire(getCountries)
    wiredCountries({ data, error }) {
        if (data) {
            this.countryOptions = data.map(c => ({
                label: c.Name,
                value: c.Id,
                showRegion: c.Show_Region__c === true || c.Name === 'India',
                isSelected: c.Id === this.country
            }));
        } else if (error) {
            this.showToast('Error', 'Failed to load country list.', 'error');
        }
    }

    @wire(getPicklistValues, { recordTypeId: '$recordTypeId', fieldApiName: COST_CENTER_FIELD })
    wiredCostCenter({ data }) {
        if (data) {
            this.costCenterOptions = data.values.map(v => ({
                label: v.label,
                value: v.value,
                isSelected: v.value === this.costCenter
            }));
        }
    }

    async connectedCallback() {
        await this.initComponent();
    }

    async initComponent() {
        this.isLoading = true;
        try {
            const draft = await getDraftExpense();
            if (draft) {
                this._draftRecord = draft;
                const start = draft.Start_Date_Time__c ? draft.Start_Date_Time__c.slice(0, 10) : '';
                const end   = draft.End_Date_Time__c   ? draft.End_Date_Time__c.slice(0, 10)   : '';
                const loc   = draft.Location__c || '';
                this.draftSummary = `${loc ? loc + ' | ' : ''}${start} to ${end}`;
                this.showSessionBanner = true;
            } else {
                this.showSessionBanner = false;
                setTimeout(() => {
                    const linesComp = this.template.querySelector('c-travel-expense-lines');
                    if (linesComp) linesComp.initLines();
                }, 100);
            }
        } catch (e) {
            this.showSessionBanner = false;
            setTimeout(() => {
                const linesComp = this.template.querySelector('c-travel-expense-lines');
                if (linesComp) linesComp.initLines();
            }, 100);
        } finally {
            this.isLoading = false;
        }
    }

    // ─── Continue existing Draft session ───
    async handleContinueSession() {
        const draft = this._draftRecord;
        this.expenseId      = draft.Id;
        this.expenseNumber  = draft.Name || ('EXP-' + draft.Id.slice(-4));
        this.status         = draft.Status__c;
        this._isSessionUser = true;
        this.startDateTime  = draft.Start_Date_Time__c ? draft.Start_Date_Time__c.slice(0, 16) : null;
        this.endDateTime    = draft.End_Date_Time__c   ? draft.End_Date_Time__c.slice(0, 16)   : null;
        this.country        = draft.CountryR__c || '';
        this.location       = draft.Location__c || '';
        this.costCenter     = draft.Cost_Center__c || '';
        this.companyPaid    = draft.Company_Paid__c || false;

        this.countryOptions    = this.countryOptions.map(o => ({ ...o, isSelected: o.value === this.country }));
        this.costCenterOptions = this.costCenterOptions.map(o => ({ ...o, isSelected: o.value === this.costCenter }));

        const selected = this.countryOptions.find(o => o.value === this.country);
        this.isIndia = selected ? selected.showRegion === true : false;

        this.showSessionBanner = false;

        setTimeout(async () => {
            const linesComp = this.template.querySelector('c-travel-expense-lines');
            if (!linesComp) return;
            try {
                const lines = await getExpenseLines({ expenseId: draft.Id });
                if (lines && lines.length > 0) linesComp.loadLines(lines);
                else linesComp.initLines();
            } catch (e) {
                linesComp.initLines();
            }
        }, 150);

        this.showToast('Session Loaded', `Continuing: ${this.draftSummary}`, 'info');
    }

    // ─── Dismiss banner, start fresh ───
    handleStartNew() {
        this.isStartNewConfirmOpen = true;
        document.body.style.overflow = 'hidden';
    }

    handleStartNewCancel() {
        this.isStartNewConfirmOpen = false;
        document.body.style.overflow = '';
    }

    handleStartNewConfirm() {
        this.isStartNewConfirmOpen = false;
        document.body.style.overflow = '';
        this._draftRecord = null;
        this.showSessionBanner = false;
        this.status = null;
        this.expenseId = null;
        setTimeout(() => {
            const linesComp = this.template.querySelector('c-travel-expense-lines');
            if (linesComp) linesComp.initLines();
        }, 150);
    }

    handleStartDate(event)   { this.startDateTime = event.target.value; }
    handleEndDate(event)     { this.endDateTime = event.target.value; }
    handleLocation(event)    { this.location = event.target.value; }
    handleCompanyPaid(event) { this.companyPaid = event.detail.checked; }

    handleCountry(event) {
        this.country = event.target.value;
        const selected = this.countryOptions.find(o => o.value === this.country);
        this.isIndia = selected ? selected.showRegion === true : false;
    }

    handleCostCenter(event) { this.costCenter = event.target.value; }

    validateHeader() {
        // Read native select values directly from DOM — wire loads options async
        const countryEl    = this.template.querySelector('select[data-id="country"]');
        const costCenterEl = this.template.querySelector('select[data-id="costCenter"]');
        if (countryEl    && countryEl.value)    this.country    = countryEl.value;
        if (costCenterEl && costCenterEl.value) this.costCenter = costCenterEl.value;
        if (countryEl && countryEl.value) {
            const selected = this.countryOptions.find(o => o.value === countryEl.value);
            this.isIndia = selected ? selected.showRegion === true : false;
        }

        if (!this.startDateTime) { this.showErrorMsg('Start Date & Time is required'); return false; }
        if (!this.endDateTime)   { this.showErrorMsg('End Date & Time is required'); return false; }
        if (this.endDateTime <= this.startDateTime) { this.showErrorMsg('End Date must be after Start Date'); return false; }
        if (!this.country)       { this.showErrorMsg('Country is required'); return false; }
        if (!this.location)      { this.showErrorMsg('Location is required'); return false; }
        if (!this.costCenter)    { this.showErrorMsg('Cost Center is required'); return false; }
        return true;
    }

    // ─── Start Session (creates Draft) ───
    async handleStartSession() {
        if (!this.validateHeader()) return;
        this.isLoading = true;
        try {
            const result = await saveTravelExpense({
                expenseId:     null,
                startDateTime: this.startDateTime,
                endDateTime:   this.endDateTime,
                countryId:     this.country,
                location:      this.location,
                costCenter:    this.costCenter,
                companyPaid:   this.companyPaid,
                status:        'Draft',
                lines:         []
            });
            this.expenseId      = result.headerId;
            this.expenseNumber  = result.headerName;
            this.status         = 'Draft';
            this._isSessionUser = true;
            this.showToast('Journey Started!', `${this.expenseNumber} created. Add your expense lines below.`, 'success');
        } catch (error) {
            this.showErrorMsg(this.getFriendlyError(error));
        } finally {
            this.isLoading = false;
        }
    }

    // ─── Save (no session) — first save stays on form, reloads only after lines added ───
    async handleSave() {
        if (!this.validateHeader()) return;
        const alreadySaved = this.status === 'Submitted';
        this.isLoading = true;
        try {
            const result = await saveTravelExpense({
                expenseId:     this.expenseId,
                startDateTime: this.startDateTime,
                endDateTime:   this.endDateTime,
                countryId:     this.country,
                location:      this.location,
                costCenter:    this.costCenter,
                companyPaid:   this.companyPaid,
                status:        alreadySaved ? 'Submitted' : 'Draft',
                lines:         []
            });
            if (alreadySaved) {
                // Only reload if at least 1 line has been added
                const linesComp = this.template.querySelector('c-travel-expense-lines');
                const lines = linesComp ? linesComp.getLines() : [];
                if (lines.length === 0) {
                    this.isLoading = false;
                    this.showToast('No Lines Added', 'Please add at least one expense line before saving again.', 'warning');
                    return;
                }
                this.resetState();
                await this.initComponent();
            } else {
                // First save — stay on form so user can add lines
                this.expenseId      = result.headerId;
                this.expenseNumber  = result.headerName;
                this.status         = 'Draft';
                this._isSessionUser = true;
                this.isLoading      = false;
                this.showToast('Saved!', `Expense ${this.expenseNumber} created. Now add your expense lines below.`, 'success');
            }
        } catch (error) {
            this.isLoading = false;
            this.showErrorMsg(this.getFriendlyError(error));
        }
    }

    // ─── Submit Draft session ───
    handleSubmit() {
        const linesComp = this.template.querySelector('c-travel-expense-lines');
        const lines = linesComp ? linesComp.getLines() : [];
        if (lines.length === 0) {
            this.showToast('No Expenses Added', 'Please add at least one expense line before submitting.', 'warning');
            return;
        }
        this.isSubmitConfirmOpen = true;
        document.body.style.overflow = 'hidden';
    }

    handleSubmitCancel() {
        this.isSubmitConfirmOpen = false;
        document.body.style.overflow = '';
    }

    async handleSubmitConfirm() {
        this.isSubmitConfirmOpen = false;
        document.body.style.overflow = '';
        this.isLoading = true;
        try {
            await submitSession({ expenseId: this.expenseId });
            this.resetState();
            await this.initComponent();
        } catch (error) {
            this.isLoading = false;
            this.showErrorMsg(this.getFriendlyError(error));
        }
    }

    resetState() {
        this.startDateTime     = null;
        this.endDateTime       = null;
        this.country           = '';
        this.isIndia           = false;
        this.location          = '';
        this.costCenter        = '';
        this.companyPaid       = false;
        this.expenseId         = null;
        this.expenseNumber     = '';
        this.status            = null;
        this._isSessionUser    = false;
        this._draftRecord      = null;
        this.showSessionBanner = false;
        this.countryOptions    = this.countryOptions.map(o => ({ ...o, isSelected: false }));
        this.costCenterOptions = this.costCenterOptions.map(o => ({ ...o, isSelected: false }));
        this.showSelects = false;
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        setTimeout(() => { this.showSelects = true; }, 0);
    }

    handleNeedSave() {
        this.showToast('Save Trip First', 'Please save the header first before adding expense lines.', 'warning');
    }

    

    showToast(title, message, variant = 'info') {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    showErrorMsg(msg) {
        this.errorMessage = msg;
        this.showError = true;
        setTimeout(() => { this.showError = false; }, 6000);
    }

    getFriendlyError(error) {
        const message = error.body?.message || error.message || 'Something went wrong';
        if (message.includes('INSUFFICIENT_ACCESS_OR_READONLY')) return 'You do not have permission to perform this action.';
        if (message.includes('REQUIRED_FIELD_MISSING')) return 'Please fill in all required fields.';
        return message;
    }
}