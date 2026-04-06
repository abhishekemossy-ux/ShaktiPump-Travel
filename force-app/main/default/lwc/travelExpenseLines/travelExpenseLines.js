import { LightningElement, api, track, wire } from 'lwc';
import { getPicklistValues, getObjectInfo } from 'lightning/uiObjectInfoApi';
import TRAVEL_LINE_OBJECT from '@salesforce/schema/Travel_Expense_Line__c';
import EXPENSE_TYPE_FIELD from '@salesforce/schema/Travel_Expense_Line__c.Expense_Type__c';
import CURRENCY_FIELD from '@salesforce/schema/Travel_Expense_Line__c.Currency__c';
import TAX_CODE_FIELD from '@salesforce/schema/Travel_Expense_Line__c.Tax_Code__c';
import saveBillAttachment from '@salesforce/apex/TravelExpenseController.saveBillAttachment';

export default class TravelExpenseLines extends LightningElement {

    @track lines = [];
    @track isModalOpen = false;
    @track activeLineNo = null;
    @track visibleLines = [];
    @track pageSize = 10;
    lineBills = {};

    get isMobile() {
        return /Android|iPhone|iPad|iPod/i.test(navigator.userAgent);
    }

    @api isIndia;
    @api countryId;
    @api startDate;
    @api endDate;

    get showRegion() {
        return this.isIndia === true;
    }

    recordTypeId;
    expenseTypeOptions = [];
    currencyOptions = [];
    taxCodeOptions = [];

    @wire(getObjectInfo, { objectApiName: TRAVEL_LINE_OBJECT })
    wiredObjectInfo({ data }) {
        if (data) this.recordTypeId = data.defaultRecordTypeId;
    }

    @wire(getPicklistValues, { recordTypeId: '$recordTypeId', fieldApiName: EXPENSE_TYPE_FIELD })
    wiredExpenseType({ data }) {
        if (data) this.expenseTypeOptions = data.values.map(v => ({ label: v.label, value: v.value }));
    }

    @wire(getPicklistValues, { recordTypeId: '$recordTypeId', fieldApiName: CURRENCY_FIELD })
    wiredCurrency({ data }) {
        if (data) this.currencyOptions = data.values.map(v => ({ label: v.label, value: v.value }));
    }

    @wire(getPicklistValues, { recordTypeId: '$recordTypeId', fieldApiName: TAX_CODE_FIELD })
    wiredTaxCode({ data }) {
        if (data) this.taxCodeOptions = data.values.map(v => ({ label: v.label, value: v.value }));
    }

    // Called by parent to initialize lines
    @api
    initLines(count = 10) {
        this.lines = Array.from({ length: count }, (_, i) => ({
            sNo: String(i + 1).padStart(3, '0'),
            sfId: null,
            expenseType: '',
            amount: null,
            currency: '',
            taxCode: '',
            regionCode: null,
            townName: null,
            grade: null,
            fromDate: null,
            toDate: null,
            description: null,
            location: null,
            gstinNo: null,
            hasError: false,
            sapErrorMessage: null,
            rowClass: 'line-row',
            amountClass: 'td-input',
            gradeClass: '',
            billCount: 0
        }));
        this.visibleLines = this.lines.slice(0, this.pageSize);
    }

    // Validate line dates against parent date range
    @api
    validateLineDates() {
        if (!this.startDate || !this.endDate) return null;
        const parentStart = new Date(this.startDate);
        const parentEnd = new Date(this.endDate);
        const parentStartDate = new Date(parentStart.getFullYear(), parentStart.getMonth(), parentStart.getDate());
        const parentEndDate = new Date(parentEnd.getFullYear(), parentEnd.getMonth(), parentEnd.getDate(), 23, 59, 59);

        for (const line of this.lines) {
            if (!line.fromDate && !line.toDate) continue;
            if (line.fromDate) {
                const from = new Date(line.fromDate);
                if (from < parentStartDate) {
                    return `Line ${line.sNo}: From Date (${line.fromDate}) is before the travel Start Date.`;
                }
                if (from > parentEndDate) {
                    return `Line ${line.sNo}: From Date (${line.fromDate}) is after the travel End Date.`;
                }
            }
            if (line.toDate) {
                const to = new Date(line.toDate);
                if (to > parentEndDate) {
                    return `Line ${line.sNo}: To Date (${line.toDate}) is after the travel End Date.`;
                }
                if (to < parentStartDate) {
                    return `Line ${line.sNo}: To Date (${line.toDate}) is before the travel Start Date.`;
                }
            }
            if (line.fromDate && line.toDate) {
                if (new Date(line.fromDate) > new Date(line.toDate)) {
                    return `Line ${line.sNo}: From Date cannot be after To Date.`;
                }
            }
        }
        return null;
    }

    handleShowChange(event) {
        this.pageSize = parseInt(event.target.value, 10);
        this.visibleLines = this.lines.slice(0, this.pageSize);
    }

    // Called by parent to get lines data for saving
    @api
    getLines() {
        return this.lines.map(line => ({
            sNo: line.sNo,
            Name: line.sNo,
            Id: line.sfId,
            Expense_Type__c: line.expenseType,
            Amount__c: line.amount,
            Currency__c: line.currency,
            Tax_Code__c: line.taxCode,
            Region_Code__c: line.regionCode,
            From_Date__c: line.fromDate,
            To_Date__c: line.toDate,
            Description__c: line.description,
            Location__c: line.location,
            GSTIN_No__c: line.gstinNo
        }));
    }

    // Handle any field change in a line
    handleLineChange(event) {
        const sNo = event.target.dataset.sno;
        const field = event.target.dataset.field;
        const value = event.target.value;

        this.lines = this.lines.map(line => {
            if (line.sNo === sNo) {
                return { ...line, [field]: value };
            }
            return line;
        });
        this.visibleLines = this.lines.slice(0, this.pageSize);
    }

    // Open region modal for a line
    handleRegionLookup(event) {
        event.currentTarget.blur();
        this.activeLineNo = event.currentTarget.dataset.sno;
        this.isModalOpen = true;
    }

    // Region selected from modal
    handleRegionSelected(event) {
        const { regionCode, townName, grade } = event.detail;
        this.lines = this.lines.map(line => {
            if (line.sNo === this.activeLineNo) {
                return {
                    ...line,
                    regionCode,
                    townName,
                    grade,
                    gradeClass: this.getGradeClass(grade)
                };
            }
            return line;
        });
        this.visibleLines = this.lines.slice(0, this.pageSize);
        this.isModalOpen = false;
        this.activeLineNo = null;
    }

    handleAttachClick(event) {
        const sNo = event.currentTarget.dataset.sno;
        const input = this.template.querySelector(
            `input[data-type="attach"][data-sno="${sNo}"]`
        );
        if (input) input.click();
    }

    handleCaptureClick(event) {
        if (!this.isMobile) {
            // On desktop open file picker instead since camera capture is mobile only
            const sNo = event.currentTarget.dataset.sno;
            const input = this.template.querySelector(
                `input[data-type="attach"][data-sno="${sNo}"]`
            );
            if (input) input.click();
            return;
        }
        const sNo = event.currentTarget.dataset.sno;
        const input = this.template.querySelector(
            `input[data-type="capture"][data-sno="${sNo}"]`
        );
        if (input) input.click();
    }

    handleBillAttach(event) {
        this.processBillFiles(event);
    }

    handleBillCapture(event) {
        this.processBillFiles(event);
    }

    processBillFiles(event) {
        const sNo = event.target.dataset.sno;
        const files = Array.from(event.target.files);
        if (!files.length) return;
        if (!this.lineBills[sNo]) this.lineBills[sNo] = [];
        this.lineBills[sNo] = [...this.lineBills[sNo], ...files];
        this.lines = this.lines.map(line => {
            if (line.sNo === sNo) {
                return { ...line, billCount: this.lineBills[sNo].length };
            }
            return line;
        });
        this.visibleLines = this.lines.slice(0, this.pageSize);
    }

    @api
    getBills() {
        return this.lineBills;
    }

    // Called by parent after save to upload all pending bills
    @api
    async uploadPendingBills(savedLines) {
        const uploads = [];
        for (const sNo of Object.keys(this.lineBills)) {
            const savedLine = savedLines.find(l => l.sNo === sNo);
            if (!savedLine || !savedLine.Id) continue;
            for (const file of this.lineBills[sNo]) {
                uploads.push(this.uploadFile(file, savedLine.Id));
            }
        }
        await Promise.all(uploads);
    }

    uploadFile(file, recordId) {
        return new Promise((resolve, reject) => {
            const reader = new FileReader();
            reader.onload = () => {
                const base64 = reader.result.split(',')[1];
                saveBillAttachment({
                    recordId,
                    fileName: file.name,
                    base64Data: base64,
                    contentType: file.type
                }).then(resolve).catch(reject);
            };
            reader.onerror = reject;
            reader.readAsDataURL(file);
        });
    }

    handleModalClose() {
        this.isModalOpen = false;
    }

    // Search filter
    handleSearch(event) {
        const term = event.target.value.toLowerCase();
        this.visibleLines = this.lines.filter(line =>
            (line.description || '').toLowerCase().includes(term) ||
            (line.townName || '').toLowerCase().includes(term) ||
            (line.regionCode || '').toLowerCase().includes(term)
        );
    }

    getGradeClass(grade) {
        if (grade === 'A') return 'grade-badge grade-a';
        if (grade === 'C') return 'grade-badge grade-c';
        return 'grade-badge grade-d';
    }

    // Called by parent to show SAP errors
    @api
    showErrors(errors) {
        this.lines = this.lines.map(line => {
            const err = errors.find(e => e.sNo === line.sNo);
            if (err) {
                return {
                    ...line,
                    hasError: true,
                    sapErrorMessage: err.message,
                    rowClass: 'line-row error-row',
                    amountClass: 'td-input error-input'
                };
            }
            return { ...line, hasError: false, rowClass: 'line-row' };
        });
        this.visibleLines = this.lines.slice(0, this.pageSize);
    }
}