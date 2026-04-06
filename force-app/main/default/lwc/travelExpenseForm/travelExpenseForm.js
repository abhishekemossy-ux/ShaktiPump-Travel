import { LightningElement, track, wire } from 'lwc';
import { getPicklistValues, getObjectInfo } from 'lightning/uiObjectInfoApi';
import TRAVEL_EXPENSE_OBJECT from '@salesforce/schema/Travel_Expense__c';
import COST_CENTER_FIELD from '@salesforce/schema/Travel_Expense__c.Cost_Center__c';
import getCountries from '@salesforce/apex/TravelExpenseController.getCountries';
import saveTravelExpense from '@salesforce/apex/TravelExpenseController.saveTravelExpense';

export default class TravelExpenseForm extends LightningElement {

    @track startDateTime = null;
    @track endDateTime = null;
    @track country = '';
    @track isIndia = false;
    @track location = '';
    @track costCenter = '';
    @track companyPaid = false;
    @track isSaving = false;
    @track showSuccess = false;
    @track showError = false;
    @track errorMessage = '';
    @track expenseNumber = '';
    @track expenseId = null;

    recordTypeId;
    countryOptions = [];
    costCenterOptions = [];

    @wire(getObjectInfo, { objectApiName: TRAVEL_EXPENSE_OBJECT })
    wiredObjectInfo({ data }) {
        if (data) this.recordTypeId = data.defaultRecordTypeId;
    }

    @wire(getCountries)
    wiredCountries({ data }) {
        if (data) {
            this.countryOptions = data.map(c => ({ label: c.Name, value: c.Id, showRegion: c.Show_Region__c }));
        }
    }

    @wire(getPicklistValues, { recordTypeId: '$recordTypeId', fieldApiName: COST_CENTER_FIELD })
    wiredCostCenter({ data }) {
        if (data) {
            this.costCenterOptions = data.values.map(v => ({ label: v.label, value: v.value }));
        }
    }

    connectedCallback() {
        setTimeout(() => {
            const linesComp = this.template.querySelector('c-travel-expense-lines');
            if (linesComp) linesComp.initLines(50);
        }, 100);
    }

    handleStartDate(event) {
        this.startDateTime = event.target.value;
    }

    handleEndDate(event) {
        this.endDateTime = event.target.value;
    }

    handleCountry(event) {
        this.country = event.target.value;
        const selected = this.countryOptions.find(o => o.value === this.country);
        this.isIndia = selected ? selected.showRegion === true : false;
    }

    handleLocation(event) {
        this.location = event.target.value;
    }

    handleCostCenter(event) {
        this.costCenter = event.target.value;
    }

    handleCompanyPaid(event) {
        this.companyPaid = event.detail.checked;
    }

    validateHeader() {
        if (!this.startDateTime) {
            this.showErrorMsg('Start Date & Time is required');
            return false;
        }
        if (!this.endDateTime) {
            this.showErrorMsg('End Date & Time is required');
            return false;
        }
        if (this.endDateTime <= this.startDateTime) {
            this.showErrorMsg('End Date must be after Start Date');
            return false;
        }
        if (!this.country) {
            this.showErrorMsg('Country is required');
            return false;
        }
        if (!this.location) {
            this.showErrorMsg('Location is required');
            return false;
        }
        if (!this.costCenter) {
            this.showErrorMsg('Cost Center is required');
            return false;
        }
        return true;
    }

    async handleSave() {
        if (!this.validateHeader()) return;

        this.isSaving = true;
        this.showSuccess = false;
        this.showError = false;

        try {
            const linesComp = this.template.querySelector('c-travel-expense-lines');
            const lines = linesComp.getLines();
            const filledLines = lines.filter(line => line.Expense_Type__c && line.Amount__c);

            if (filledLines.length === 0) {
                this.showErrorMsg('Please add at least one expense line');
                this.isSaving = false;
                return;
            }

            // Validate line dates against parent date range
            const dateError = linesComp.validateLineDates();
            if (dateError) {
                this.showErrorMsg(dateError);
                this.isSaving = false;
                return;
            }

            const result = await saveTravelExpense({
                startDateTime: this.startDateTime,
                endDateTime: this.endDateTime,
                countryId: this.country,
                location: this.location,
                costCenter: this.costCenter,
                companyPaid: this.companyPaid,
                lines: filledLines
            });
            this.expenseId = result.headerId;
            this.expenseNumber = 'EXP-' + result.headerId.slice(-4);

            // Upload any pending bill attachments per line
            const savedLines = filledLines.map(l => ({
                sNo: l.sNo,
                Id: result[l.Name]
            }));
            await linesComp.uploadPendingBills(savedLines);

            this.showSuccess = true;
            setTimeout(() => { this.showSuccess = false; }, 4000);

        } catch (error) {
            this.showErrorMsg(error.body?.message || 'Something went wrong');
        } finally {
            this.isSaving = false;
        }
    }

    showErrorMsg(msg) {
        this.errorMessage = msg;
        this.showError = true;
        setTimeout(() => { this.showError = false; }, 4000);
    }
}
