import { LightningElement, api, track } from 'lwc';

const STATIC_DATA = [
    { Region_Code__c: 'IN-MP-IDR-001', Town_Name__c: 'Indore', State_Name__c: 'Madhya Pradesh', City_Name__c: 'Indore', Country__c: 'IN', Grade__c: 'A' },
    { Region_Code__c: 'IN-MP-IDR-002', Town_Name__c: 'Dewas', State_Name__c: 'Madhya Pradesh', City_Name__c: 'Indore', Country__c: 'IN', Grade__c: 'C' },
    { Region_Code__c: 'IN-MP-BPL-001', Town_Name__c: 'Bhopal', State_Name__c: 'Madhya Pradesh', City_Name__c: 'Bhopal', Country__c: 'IN', Grade__c: 'A' },
    { Region_Code__c: 'IN-MP-BPL-002', Town_Name__c: 'Sehore', State_Name__c: 'Madhya Pradesh', City_Name__c: 'Bhopal', Country__c: 'IN', Grade__c: 'D' },
    { Region_Code__c: 'IN-MH-MUM-001', Town_Name__c: 'Mumbai', State_Name__c: 'Maharashtra', City_Name__c: 'Mumbai', Country__c: 'IN', Grade__c: 'A' },
    { Region_Code__c: 'IN-MH-MUM-002', Town_Name__c: 'Thane', State_Name__c: 'Maharashtra', City_Name__c: 'Mumbai', Country__c: 'IN', Grade__c: 'C' },
    { Region_Code__c: 'IN-MH-PUN-001', Town_Name__c: 'Pune', State_Name__c: 'Maharashtra', City_Name__c: 'Pune', Country__c: 'IN', Grade__c: 'A' },
    { Region_Code__c: 'IN-DL-DL-001', Town_Name__c: 'New Delhi', State_Name__c: 'Delhi', City_Name__c: 'Delhi', Country__c: 'IN', Grade__c: 'A' },
    { Region_Code__c: 'IN-DL-DL-002', Town_Name__c: 'Dwarka', State_Name__c: 'Delhi', City_Name__c: 'Delhi', Country__c: 'IN', Grade__c: 'C' },
];

export default class RegionLookupModal extends LightningElement {

    @api isOpen = false;

    @track selectedCountry = 'IN';
    @track selectedState = '';
    @track selectedCity = '';
    @track selectedRow = null;

    @track countryOptions = [];
    @track stateOptions = [];
    @track cityOptions = [];
    @track locationRecords = [];

    connectedCallback() {
        this.loadCountries();
    }

    loadCountries() {
        const countries = [...new Set(STATIC_DATA.map(r => r.Country__c))];
        this.countryOptions = countries.map(c => ({ label: c, value: c }));
        this.selectedCountry = countries[0];
        this.loadStates();
    }

    loadStates() {
        const states = [...new Set(STATIC_DATA
            .filter(r => r.Country__c === this.selectedCountry)
            .map(r => r.State_Name__c))];
        this.stateOptions = states.map(s => ({ label: s, value: s }));
        this.selectedState = states[0] || '';
        this.loadCities();
    }

    loadCities() {
        const cities = [...new Set(STATIC_DATA
            .filter(r => r.Country__c === this.selectedCountry && r.State_Name__c === this.selectedState)
            .map(r => r.City_Name__c))];
        this.cityOptions = cities.map(c => ({ label: c, value: c }));
        this.selectedCity = cities[0] || '';
        this.loadLocations();
    }

    loadLocations() {
        const filtered = STATIC_DATA.filter(r =>
            r.Country__c === this.selectedCountry &&
            r.State_Name__c === this.selectedState &&
            r.City_Name__c === this.selectedCity
        );
        this.locationRecords = filtered.map(loc => ({
            ...loc,
            rowClass: this.selectedRow && this.selectedRow.code === loc.Region_Code__c ? 'selected-row' : '',
            gradeClass: this.getGradeClass(loc.Grade__c)
        }));
    }

    getGradeClass(grade) {
        if (grade === 'A') return 'grade-badge grade-a';
        if (grade === 'C') return 'grade-badge grade-c';
        return 'grade-badge grade-d';
    }

    // Handlers
    handleCountryChange(event) {
        this.selectedCountry = event.target.value;
        this.selectedState = '';
        this.selectedCity = '';
        this.loadStates();
    }

    handleStateChange(event) {
        this.selectedState = event.target.value;
        this.selectedCity = '';
        this.loadCities();
    }

    handleCityChange(event) {
        this.selectedCity = event.target.value;
        this.loadLocations();
    }

    handleRowClick(event) {
        const row = event.currentTarget;
        this.selectedRow = {
            code: row.dataset.code,
            name: row.dataset.name,
            grade: row.dataset.grade
        };
        // Refresh row classes
        this.locationRecords = this.locationRecords.map(loc => ({
            ...loc,
            rowClass: loc.Region_Code__c === this.selectedRow.code
                ? 'selected-row' : ''
        }));
    }

    handleSelect() {
        if (!this.selectedRow) return;
        // Fire event to parent
        this.dispatchEvent(new CustomEvent('regionselected', {
            detail: {
                regionCode: this.selectedRow.code,
                townName: this.selectedRow.name,
                grade: this.selectedRow.grade
            }
        }));
        this.handleClose();
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }
}