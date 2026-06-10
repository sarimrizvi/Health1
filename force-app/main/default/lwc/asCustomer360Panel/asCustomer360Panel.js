/**
 * AsCustomer360Panel
 *
 * Customer 360 panel for Healthium AS BUs.
 *
 * Rendering state after F10 (2026-05-17):
 *   - Section 1 — Account Profile: LIVE (Account fields)
 *   - Section 2 — Lifecycle, Surgery & Beds: LIVE (Account fields)
 *   - Section 3 — Category Potential: LIVE — getCategoryPotentials
 *   - Section 4 — Product Mix (Approved SS last 90d): LIVE — getProductMix
 *   - Section 5 — Rep Effort (Completed Visits last 90d): LIVE — getRepEffort
 *   - Section 6 — OT / Surgery Activity (last 90d): LIVE — getOTActivity
 *
 * Sections 1-2 use lightning-record-view-form (native FLS/CRUD).
 * Sections 3-6 use @wire + lightning-datatable.
 */
import { LightningElement, api, wire } from 'lwc';
import getCategoryPotentials from '@salesforce/apex/AsCustomer360Controller.getCategoryPotentials';
import getProductMix from '@salesforce/apex/AsCustomer360Controller.getProductMix';
import getRepEffort from '@salesforce/apex/AsCustomer360Controller.getRepEffort';
import getOTActivity from '@salesforce/apex/AsCustomer360Controller.getOTActivity';

const POTENTIAL_COLUMNS = [
    { label: 'Surgery Type',        fieldName: 'surgeryType',       type: 'text' },
    { label: 'Annual Potential',    fieldName: 'annualPotential',   type: 'currency' },
    { label: '# of Surgeries / yr', fieldName: 'numberOfSurgeries', type: 'number' }
];

const PRODUCT_MIX_COLUMNS = [
    { label: 'Product',     fieldName: 'productName',   type: 'text' },
    { label: 'Total Qty',   fieldName: 'totalQuantity', type: 'number' },
    { label: 'Total Value', fieldName: 'totalValue',    type: 'currency' }
];

const REP_EFFORT_COLUMNS = [
    { label: 'Rep',             fieldName: 'ownerName',     type: 'text' },
    { label: 'Visits (90d)',    fieldName: 'visitCount',    type: 'number' },
    { label: 'Last Visit',      fieldName: 'lastVisitDate', type: 'date-local' }
];

const OT_COLUMNS = [
    { label: 'Visit',     fieldName: 'visitName',   type: 'text' },
    { label: 'Date',      fieldName: 'visitDate',   type: 'date-local' },
    { label: 'Doctor',    fieldName: 'contactName', type: 'text' },
    { label: 'Call Type', fieldName: 'callType',    type: 'text' }
];

export default class AsCustomer360Panel extends LightningElement {
    @api recordId;

    potentialColumns = POTENTIAL_COLUMNS;
    potentials = [];
    potentialsError = '';

    productMixColumns = PRODUCT_MIX_COLUMNS;
    productMix = [];
    productMixError = '';

    repEffortColumns = REP_EFFORT_COLUMNS;
    repEffort = [];
    repEffortError = '';

    otColumns = OT_COLUMNS;
    otActivity = [];
    otError = '';

    @wire(getCategoryPotentials, { accountId: '$recordId' })
    wiredPotentials({ data, error }) {
        if (data) { this.potentials = data; this.potentialsError = ''; }
        else if (error) { this.potentials = []; this.potentialsError = this._msg(error, 'Could not load category potentials.'); }
    }

    @wire(getProductMix, { accountId: '$recordId' })
    wiredProductMix({ data, error }) {
        if (data) { this.productMix = data; this.productMixError = ''; }
        else if (error) { this.productMix = []; this.productMixError = this._msg(error, 'Could not load product mix.'); }
    }

    @wire(getRepEffort, { accountId: '$recordId' })
    wiredRepEffort({ data, error }) {
        if (data) { this.repEffort = data; this.repEffortError = ''; }
        else if (error) { this.repEffort = []; this.repEffortError = this._msg(error, 'Could not load rep effort.'); }
    }

    @wire(getOTActivity, { accountId: '$recordId' })
    wiredOT({ data, error }) {
        if (data) { this.otActivity = data; this.otError = ''; }
        else if (error) { this.otActivity = []; this.otError = this._msg(error, 'Could not load OT activity.'); }
    }

    _msg(error, fallback) {
        return error && error.body && error.body.message ? error.body.message : fallback;
    }

    get hasPotentials() { return Array.isArray(this.potentials) && this.potentials.length > 0; }
    get potentialCount() { return this.potentials ? this.potentials.length : 0; }
    get hasProductMix() { return Array.isArray(this.productMix) && this.productMix.length > 0; }
    get hasRepEffort() { return Array.isArray(this.repEffort) && this.repEffort.length > 0; }
    get hasOT() { return Array.isArray(this.otActivity) && this.otActivity.length > 0; }
}