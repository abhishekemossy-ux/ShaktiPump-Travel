import { LightningElement, api, track } from 'lwc';
import getStates from '@salesforce/apex/TravelExpenseController.getStates';
import getDistricts from '@salesforce/apex/TravelExpenseController.getDistricts';
import getTehsilsFromSAP from '@salesforce/apex/TravelExpenseController.getTehsilsFromSAP';

export default class RegionLookupModal extends LightningElement {

    @track _isOpen = false;
    @track _countryId;
    @track selectedState = '';
    @track selectedDistrict = '';
    @track selectedTehsilKey = '';
    @track selectedRow = null;
    @track stateOptions = [];
    @track districtOptions = [];
    @track tehsilOptions = [];
    @track locationRecords = [];
    @track isLoadingTehsils = false;

    _sapTehsilData = [];

    @api
    get isOpen() {
        return this._isOpen;
    }
    set isOpen(value) {
        this._isOpen = value;
        if (value) {
            document.body.style.overflow = 'hidden';
            this.selectedState = this.stateOptions.length > 0 ? this.stateOptions[0].value : '';
            this.selectedDistrict = '';
            this.selectedTehsilKey = '';
            this.selectedRow = null;
            this.districtOptions = [];
            this.tehsilOptions = [];
            this.locationRecords = [];
            this._sapTehsilData = [];
            if (this._countryId && this.stateOptions.length === 0) {
                this.loadStates();
            }
            Promise.resolve().then(() => {
                const focusable = this.template.querySelector('select, button, input, [tabindex="0"]');
                if (focusable) focusable.focus();
            });
        } else {
            document.body.style.overflow = '';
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
        this.selectedTehsilKey = '';
        this.districtOptions = [];
        this.tehsilOptions = [];
        this.locationRecords = [];
        this._sapTehsilData = [];
        if (this.selectedState) this.loadDistricts();
    }

    loadDistricts() {
        getDistricts({ stateId: this.selectedState })
            .then(data => {
                this.districtOptions = data && data.length > 0
                    ? data.map(d => ({ label: d.Name, value: d.Id }))
                    : [];
                this.tehsilOptions = [];
                this.locationRecords = [];
            })
            .catch(error => console.error('getDistricts error:', JSON.stringify(error)));
    }

    handleDistrictChange(event) {
        this.selectedDistrict = event.target.value;
        this.selectedTehsilKey = '';
        this.tehsilOptions = [];
        this.locationRecords = [];
        this._sapTehsilData = [];
        if (this.selectedDistrict) this.loadTehsilsFromSAP();
    }

    loadTehsilsFromSAP() {
        this.isLoadingTehsils = true;
        getTehsilsFromSAP({ districtId: this.selectedDistrict })
            .then(data => {
                this._sapTehsilData = data || [];
                this.tehsilOptions = this._sapTehsilData.map((t, i) => ({
                    label: t.tehsilText + ' - ' + t.pincode,
                    value: String(i)
                }));
                this.locationRecords = [];
            })
            .catch(error => {
                console.error('getTehsilsFromSAP error:', JSON.stringify(error));
                this.tehsilOptions = [];
            })
            .finally(() => { this.isLoadingTehsils = false; });
    }

    handleTehsilChange(event) {
        this.selectedTehsilKey = event.target.value;
        this.locationRecords = [];
        this.selectedRow = null;
        if (this.selectedTehsilKey === '' || this.selectedTehsilKey === undefined) return;

        const idx = parseInt(this.selectedTehsilKey, 10);
        const t = this._sapTehsilData[idx];
        if (!t) return;

        this.locationRecords = [{
            Tehsil_Code__c: t.tehsil,
            Town_Name__c:   t.tehsilText,
            State_Name__c:  t.regio,
            City_Name__c:   t.pincode,
            Grade__c:       t.grd,
            rowClass:       'selected-row',
            gradeClass:     this.getGradeClass(t.grd)
        }];
        this.selectedRow = {
            code:    t.tehsil,
            name:    t.tehsilText,
            grade:   t.grd,
            pincode: t.pincode
        };
    }

    getGradeClass(grade) {
        if (grade === 'A') return 'grade-badge grade-a';
        if (grade === 'B') return 'grade-badge grade-b';
        if (grade === 'C') return 'grade-badge grade-c';
        return 'grade-badge grade-d';
    }

    handleSelect() {
        if (!this.selectedRow) return;
        const detail = {
            regionCode: this.selectedRow.code,
            townName:   this.selectedRow.name + ' - ' + this.selectedRow.pincode,
            grade:      this.selectedRow.grade
        };
        this.selectedRow = null;
        this.locationRecords = [];
        this.selectedTehsilKey = '';
        this.dispatchEvent(new CustomEvent('regionselected', { detail }));
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }
}
