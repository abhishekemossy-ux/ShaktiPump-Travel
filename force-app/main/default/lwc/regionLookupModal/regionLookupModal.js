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
    _preStateId = null;
    _preDistrictId = null;
    _preRegionCode = null;

    @api selectedStateId;
    @api selectedDistrictId;
    @api selectedRegionCode;
    @api selectedTownName;
    @api selectedGrade;

    get showCurrentBanner() {
        return !this._preStateId && !!this._preRegionCode;
    }

    get currentBannerText() {
        let text = this._preRegionCode || '';
        if (this.selectedTownName) text += ' - ' + this.selectedTownName;
        if (this.selectedGrade)    text += ' (Grade ' + this.selectedGrade + ')';
        return text;
    }

    @api
    openWithPreSelection(stateId, districtId, regionCode, townName, grade) {
        this._preStateId    = stateId    || null;
        this._preDistrictId = districtId || null;
        this._preRegionCode = regionCode || null;
        this.selectedTownName = townName || '';
        this.selectedGrade    = grade    || '';
        this._isOpen = true;
        document.body.style.overflow = 'hidden';
        this.selectedTehsilKey = '';
        this.selectedRow       = null;
        this.locationRecords   = [];
        this._sapTehsilData    = [];
        this.districtOptions   = [];
        this.tehsilOptions     = [];
        this.selectedDistrict  = '';
        if (this._countryId && this.stateOptions.length === 0) {
            this.loadStates(true);
        } else {
            this._applyPreSelection();
        }
    }

    @api
    get isOpen() {
        return this._isOpen;
    }
    set isOpen(value) {
        this._isOpen = value;
        if (value) {
            document.body.style.overflow = 'hidden';
            this.selectedTehsilKey = '';
            this.selectedRow = null;
            this.locationRecords = [];
            this._sapTehsilData = [];
            this.districtOptions = [];
            this.tehsilOptions = [];
            this.selectedDistrict = '';

            this._preStateId    = this.selectedStateId    || null;
            this._preDistrictId = this.selectedDistrictId || null;
            this._preRegionCode = this.selectedRegionCode || null;

            if (this._countryId && this.stateOptions.length === 0) {
                this.loadStates(true);
            } else {
                this._applyPreSelection();
            }

            Promise.resolve().then(() => {
                const focusable = this.template.querySelector('select, button, input, [tabindex="0"]');
                if (focusable) focusable.focus();
            });
        } else {
            document.body.style.overflow = '';
            // Reset pre-selection so next open starts fresh
            this._preStateId    = null;
            this._preDistrictId = null;
            this._preRegionCode = null;
            this.selectedDistrict = '';
            this.districtOptions  = [];
            this.tehsilOptions    = [];
            this.locationRecords  = [];
            this._sapTehsilData   = [];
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
            this.loadStates(false); // don't apply pre-selection yet
        }
    }

    loadStates(applyPreSelection = false) {
        getStates({ countryId: this._countryId })
            .then(data => {
                if (data && data.length > 0) {
                    this.stateOptions = data.map(s => ({ label: s.Name, value: s.Id, isSelected: s.Id === this._preStateId }));
                    this.selectedState = this._preStateId || data[0].Id;
                } else {
                    this.stateOptions = [];
                    this.selectedState = '';
                }
                this.districtOptions = [];
                this.tehsilOptions = [];
                this.locationRecords = [];
                if (applyPreSelection) this._applyPreSelection();
            })
            .catch(error => console.error('getStates error:', JSON.stringify(error)));
    }

    _applyPreSelection() {
        if (this._preStateId) {
            this.selectedState = this._preStateId;
            this.stateOptions = this.stateOptions.map(o => ({ ...o, isSelected: o.value === this._preStateId }));
            getDistricts({ stateId: this._preStateId })
                .then(data => {
                    this.districtOptions = data && data.length > 0
                        ? data.map(d => ({ label: d.Name, value: d.Id, isSelected: d.Id === this._preDistrictId }))
                        : [];
                    if (this._preDistrictId) {
                        this.selectedDistrict = this._preDistrictId;
                        this._loadTehsilsWithPreSelection();
                    }
                })
                .catch(error => console.error('getDistricts preselect error:', JSON.stringify(error)));
        } else {
            this.selectedState    = this.stateOptions.length > 0 ? this.stateOptions[0].value : '';
            this.selectedDistrict = '';
            this.districtOptions  = [];
            this.tehsilOptions    = [];
        }
    }

    _loadTehsilsWithPreSelection() {
        this.isLoadingTehsils = true;
        getTehsilsFromSAP({ districtId: this._preDistrictId })
            .then(data => {
                this._sapTehsilData = data || [];
                this.tehsilOptions = this._sapTehsilData.map((t, i) => ({
                    label: t.tehsilText + ' - ' + t.pincode,
                    value: String(i)
                }));
                // Pre-select tehsil by regionCode
                if (this._preRegionCode) {
                    const idx = this._sapTehsilData.findIndex(t => String(t.tehsil) === String(this._preRegionCode));
                    if (idx !== -1) {
                        this.selectedTehsilKey = String(idx);
                        const t = this._sapTehsilData[idx];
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
                }
            })
            .catch(error => {
                console.error('getTehsilsFromSAP preselect error:', JSON.stringify(error));
                this.tehsilOptions = [];
            })
            .finally(() => { this.isLoadingTehsils = false; });
    }

    handleStateChange(event) {
        this.selectedState = event.target.value;
        this.selectedDistrict = '';
        this.selectedTehsilKey = '';
        this.districtOptions = [];
        this.tehsilOptions = [];
        this.locationRecords = [];
        this._sapTehsilData = [];
        this.selectedRow = null;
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
        this.selectedRow = null;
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
            regionCode:  this.selectedRow.code,
            townName:    this.selectedRow.name + (this.selectedRow.pincode ? ' - ' + this.selectedRow.pincode : ''),
            grade:       this.selectedRow.grade,
            stateId:     this.selectedState,
            districtId:  this.selectedDistrict
        };
        this._isOpen = false;
        document.body.style.overflow = '';
        this.dispatchEvent(new CustomEvent('regionselected', { detail }));
    }

    handleClose() {
        this._isOpen = false;
        document.body.style.overflow = '';
        this.dispatchEvent(new CustomEvent('close'));
    }
}
