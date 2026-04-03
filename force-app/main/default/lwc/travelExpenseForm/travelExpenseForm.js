import { LightningElement, track, wire } from 'lwc';
import { getPicklistValues, getObjectInfo } from 'lightning/uiObjectInfoApi';
import { getFocusedTabInfo, setTabLabel, setTabIcon } from 'lightning/platformWorkspaceApi';
import TRAVEL_EXPENSE_OBJECT from '@salesforce/schema/Travel_Expense__c';
import COUNTRY_FIELD from '@salesforce/schema/Travel_Expense__c.Country__c';
import COST_CENTER_FIELD from '@salesforce/schema/Travel_Expense__c.Cost_Center__c';
import saveTravelExpense from '@salesforce/apex/TravelExpenseController.saveTravelExpense';

export default class TravelExpenseForm extends LightningElement {

    @track startDateTime = null;
    @track endDateTime = null;
    @track country = '';
    @track location = '';
    @track costCenter = '';
    @track companyPaid = false;
    @track isSaving = false;
    @track showSuccess = false;
    @track showError = false;
    @track errorMessage = '';
    @track expenseNumber = '';

    recordTypeId;

    @wire(getObjectInfo, { objectApiName: TRAVEL_EXPENSE_OBJECT })
    wiredObjectInfo({ data }) {
        if (data) {
            this.recordTypeId = data.defaultRecordTypeId;
        }
    }

    @wire(getPicklistValues, { recordTypeId: '$recordTypeId', fieldApiName: COUNTRY_FIELD })
    wiredCountry({ data }) {
        if (data) {
            this.countryOptions = data.values.map(v => ({ label: v.label, value: v.value }));
        }
    }

    @wire(getPicklistValues, { recordTypeId: '$recordTypeId', fieldApiName: COST_CENTER_FIELD })
    wiredCostCenter({ data }) {
        if (data) {
            this.costCenterOptions = data.values.map(v => ({ label: v.label, value: v.value }));
        }
    }

    countryOptions = [];
    costCenterOptions = [];

    connectedCallback() {
        this.setTab();
        setTimeout(() => {
            const linesComp = this.template.querySelector('c-travel-expense-lines');
            if (linesComp) linesComp.initLines(50);
        }, 100);
    }

    async setTab() {
        try {
            const { tabId } = await getFocusedTabInfo();
            await setTabLabel(tabId, 'Travel Expense Calculator');
            await setTabIcon(tabId, 'standard:travel_mode');
        } catch (e) {
            // not in a workspace context, ignore
        }
    }

    // Field handlers
    handleStartDate(event) {
        this.startDateTime = event.target.value;
    }

    handleEndDate(event) {
        this.endDateTime = event.target.value;
    }

    handleCountry(event) {
        this.country = event.target.value;
        console.log('Country selected:', this.country);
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

    // Validate header fields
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
            this.showErrorMsg(
                'End Date must be after Start Date'
            );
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

    // Save handler
    async handleSave() {
        // Validate first
        if (!this.validateHeader()) return;

        this.isSaving = true;
        this.showSuccess = false;
        this.showError = false;

        try {
            // Build header object
            const header = {
                sobjectType: 'Travel_Expense__c',
                Start_Date_Time__c: this.startDateTime,
                End_Date_Time__c: this.endDateTime,
                Country__c: this.country,
                Location__c: this.location,
                Cost_Center__c: this.costCenter,
                Company_Paid__c: this.companyPaid
            };

            // Get lines from child component
            const linesComp = this.template
                .querySelector('c-travel-expense-lines');
            const lines = linesComp.getLines();

            // Filter out empty lines
            const filledLines = lines.filter(
                line => line.Expense_Type__c && line.Amount__c
            );

            if (filledLines.length === 0) {
                this.showErrorMsg(
                    'Please add at least one expense line'
                );
                this.isSaving = false;
                return;
            }

            // Call Apex
            const expenseId = await saveTravelExpense({
                header: header,
                lines: filledLines
            });

            // Success
            this.expenseNumber = 'EXP-' + expenseId.slice(-4);
            this.showSuccess = true;

            // Hide after 4 seconds
            setTimeout(() => {
                this.showSuccess = false;
            }, 4000);

        } catch (error) {
            this.showErrorMsg(
                error.body?.message || 'Something went wrong'
            );
        } finally {
            this.isSaving = false;
        }
    }

    showErrorMsg(msg) {
        this.errorMessage = msg;
        this.showError = true;
        setTimeout(() => {
            this.showError = false;
        }, 4000);
    }
}