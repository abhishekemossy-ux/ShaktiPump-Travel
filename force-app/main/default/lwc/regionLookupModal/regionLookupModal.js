import { LightningElement, api, track } from 'lwc';
import getStates from '@salesforce/apex/TravelExpenseController.getStates';
import getDistricts from '@salesforce/apex/TravelExpenseController.getDistricts';
import getTehsils from '@salesforce/apex/TravelExpenseController.getTehsils';

export default class RegionLookupModal extends LightningElement {

    @track _isOpen = false;
    @track _countryId;
    @track selectedState = '';
    @track selectedDistrict = '';
    @track selectedTehsil = '';
    @track selectedRow = null;
    @track stateOptions = [];
    @track districtOptions = [];
    @track tehsilOptions = [];
    @track locationRecords = [];

    @api
    get isOpen() {
        return this._isOpen;
    }
    set isOpen(value) {
        this._isOpen = value;
        if (value) {
            this.selectedState = this.stateOptions.length > 0 ? this.stateOptions[0].value : '';
            this.selectedDistrict = '';
            this.selectedTehsil = '';
            this.selectedRow = null;
            this.districtOptions = [];
            this.tehsilOptions = [];
            this.locationRecords = [];
            if (this._countryId && this.stateOptions.length === 0) {
                this.loadStates();
            }
            // Move focus into modal to prevent aria-hidden conflict
            Promise.resolve().then(() => {
                const focusable = this.template.querySelector(
                    'select, button, input, [tabindex="0"]'
                );
                if (focusable) focusable.focus();
            });
        } else {
            // Return focus to trigger element to prevent aria-hidden on focused element
            const trigger = document.activeElement;
            if (trigger && trigger.blur) trigger.blur();
        }
    }

    @api
    get countryId() {
        return this._countryId;
    }
    set countryId(value) {
        if (value && value !== this._countryId) {
            this._countryId = value;
            this.loadStates();
        }
    }

    loadStates() {
        getStates({ countryId: this._countryId })
            .then(data => {
                if (data && data.length > 0) {
                    this.stateOptions = data.map(s => ({ label: s.Name, value: s.Id }));
                    this.selectedState = data[0].Id;
                } else {
                    this.stateOptions = [];
                    this.selectedState = '';
                }
                this.districtOptions = [];
                this.tehsilOptions = [];
                this.locationRecords = [];
            })
            .catch(error => console.error('getStates error:', JSON.stringify(error)));
    }

    handleStateChange(event) {
        this.selectedState = event.target.value;
        this.selectedDistrict = '';
        this.selectedTehsil = '';
        this.districtOptions = [];
        this.tehsilOptions = [];
        this.locationRecords = [];
        if (this.selectedState) this.loadDistricts();
    }

    loadDistricts() {
        getDistricts({ stateId: this.selectedState })
            .then(data => {
                if (data && data.length > 0) {
                    this.districtOptions = data.map(d => ({ label: d.Name, value: d.Id }));
                } else {
                    this.districtOptions = [];
                }
                this.tehsilOptions = [];
                this.locationRecords = [];
            })
            .catch(error => console.error('getDistricts error:', JSON.stringify(error)));
    }

    handleDistrictChange(event) {
        this.selectedDistrict = event.target.value;
        this.selectedTehsil = '';
        this.tehsilOptions = [];
        this.locationRecords = [];
        if (this.selectedDistrict) this.loadTehsils();
    }

    loadTehsils() {
        getTehsils({ districtId: this.selectedDistrict })
            .then(data => {
                if (data && data.length > 0) {
                    this.tehsilOptions = data.map(t => ({ label: t.Name, value: t.Id }));
                } else {
                    this.tehsilOptions = [];
                }
                this.locationRecords = [];
            })
            .catch(error => console.error('getTehsils error:', JSON.stringify(error)));
    }

    handleTehsilChange(event) {
        this.selectedTehsil = event.target.value;
        this.locationRecords = [];
        if (this.selectedTehsil) this.loadLocations();
    }

    loadLocations() {
        getTehsils({ districtId: this.selectedDistrict })
            .then(data => {
                const selected = data.find(t => t.Id === this.selectedTehsil);
                if (selected) {
                    const record = {
                        Region_Code__c: selected.Region_Code__c || '-',
                        Town_Name__c: selected.Name,
                        State_Name__c: selected.District__r && selected.District__r.State__r
                            ? selected.District__r.State__r.Name : '',
                        City_Name__c: selected.City_Name__c || 
                            (selected.District__r ? selected.District__r.Name : ''),
                        Grade__c: selected.Grade__c || '-',
                        rowClass: 'selected-row',
                        gradeClass: this.getGradeClass(selected.Grade__c)
                    };
                    this.locationRecords = [record];
                    this.selectedRow = {
                        code: record.Region_Code__c,
                        name: record.Town_Name__c,
                        grade: record.Grade__c
                    };
                }
            })
            .catch(error => console.error('loadLocations error:', JSON.stringify(error)));
    }

    getGradeClass(grade) {
        if (grade === 'A') return 'grade-badge grade-a';
        if (grade === 'B') return 'grade-badge grade-b';
        if (grade === 'C') return 'grade-badge grade-c';
        return 'grade-badge grade-d';
    }

    handleRowClick(event) {
        const row = event.currentTarget;
        this.selectedRow = {
            code: row.dataset.code,
            name: row.dataset.name,
            grade: row.dataset.grade
        };
        this.locationRecords = this.locationRecords.map(loc => ({
            ...loc,
            rowClass: loc.Region_Code__c === this.selectedRow.code ? 'selected-row' : ''
        }));
    }

    handleSelect() {
        if (!this.selectedRow) return;
        const detail = {
            regionCode: this.selectedRow.code,
            townName: this.selectedRow.name,
            grade: this.selectedRow.grade
        };
        this.selectedRow = null;
        this.locationRecords = [];
        this.selectedTehsil = '';
        this.dispatchEvent(new CustomEvent('regionselected', { detail }));
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }
}
