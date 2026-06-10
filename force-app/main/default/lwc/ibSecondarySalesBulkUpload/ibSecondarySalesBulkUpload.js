/**
 * ibSecondarySalesBulkUpload — S2-SSC-04
 *
 * CSV bulk-upload for IB Branded distributor Secondary Sales. Mirrors the
 * ibLeadBulkUpload pattern (S2-LMQ-03 family) — pure-function csvHelper
 * for Jest testability, LWC class holds only UI state, Apex takes a
 * single `String jsonRows` per the @AuraEnabled parameter shape rule.
 *
 * BRD §9.4: "bulk uploaded into SFDC in a certain format as per the
 * business needs". Exact format is OQ-SSC-007 — best-effort 7-column
 * layout pending BA sign-off.
 */
import { LightningElement, track } from 'lwc';
import insertSecondarySales
    from '@salesforce/apex/IbSecondarySalesUploadController.insertSecondarySales';
import { parseCsv, buildJsonRows, buildSampleCsvDataUrl } from './csvHelper';

const PREVIEW_COLUMNS = [
    { label: 'Row',          fieldName: 'rowIndex',        type: 'number', initialWidth: 60 },
    { label: 'Valid',        fieldName: 'isValid',         type: 'boolean', initialWidth: 80 },
    { label: 'Account',      fieldName: 'AccountName',     type: 'text' },
    { label: 'Distributor',  fieldName: 'DistributorName', type: 'text' },
    { label: 'Sale Date',    fieldName: 'SaleDate',        type: 'text' },
    { label: 'Product Code', fieldName: 'ProductCode',     type: 'text' },
    { label: 'Qty',          fieldName: 'Quantity',        type: 'text' },
    { label: 'Unit Price',   fieldName: 'UnitPrice',       type: 'text' },
    { label: 'Source Ref',   fieldName: 'SourceReference', type: 'text' },
    { label: 'Issue',        fieldName: 'issue',           type: 'text' }
];

const RESULT_COLUMNS = [
    { label: 'Row',     fieldName: 'rowIndex', type: 'number', initialWidth: 60 },
    { label: 'Status',  fieldName: 'status',   type: 'text' },
    { label: 'Sales Id', fieldName: 'salesId', type: 'text' },
    { label: 'Message', fieldName: 'message',  type: 'text' }
];

export default class IbSecondarySalesBulkUpload extends LightningElement {

    @track parsedRows = [];
    @track results = [];

    parseError = '';
    uploadInProgress = false;

    previewColumns = PREVIEW_COLUMNS;
    resultColumns  = RESULT_COLUMNS;

    get hasParsedRows()   { return this.parsedRows.length > 0; }
    get parsedRowCount()  { return this.parsedRows.length; }
    get validRowCount()   { return this.parsedRows.filter(r => r.isValid).length; }
    get invalidRowCount() { return this.parsedRows.filter(r => !r.isValid).length; }
    get uploadDisabled()  { return this.uploadInProgress || this.validRowCount === 0; }

    get hasResults()     { return this.results.length > 0; }
    get attemptedCount() { return this.results.length; }
    get successCount()   { return this.results.filter(r => r.status === 'OK').length; }
    get errorCount()     { return this.results.filter(r => r.status !== 'OK').length; }

    get sampleCsvDataUrl() {
        return buildSampleCsvDataUrl();
    }

    handleFileChange(event) {
        this.parsedRows = [];
        this.results = [];
        this.parseError = '';

        const file = event.target.files && event.target.files[0];
        if (!file) {
            return;
        }
        const reader = new FileReader();
        reader.onload = () => {
            try {
                const { parsedRows, parseError } = parseCsv(reader.result);
                this.parsedRows = parsedRows;
                this.parseError = parseError;
            } catch (e) {
                this.parseError = 'Failed to parse CSV: ' + (e && e.message ? e.message : e);
            }
        };
        reader.onerror = () => {
            this.parseError = 'Failed to read the selected file.';
        };
        reader.readAsText(file);
    }

    handleUpload() {
        const validRows = this.parsedRows.filter(r => r.isValid);
        if (validRows.length === 0) {
            return;
        }
        this.uploadInProgress = true;
        this.results = [];

        const jsonRows = buildJsonRows(validRows);

        insertSecondarySales({ jsonRows })
            .then(serverResults => {
                this.results = (serverResults || []).map(sr => ({
                    rowIndex: sr.rowIndex,
                    status:   sr.success ? 'OK' : 'Error',
                    salesId:  sr.salesId,
                    message:  sr.message || ''
                }));
            })
            .catch(error => {
                this.results = [{
                    rowIndex: 0,
                    status:   'Error',
                    salesId:  '',
                    message:  this.extractError(error)
                }];
            })
            .finally(() => {
                this.uploadInProgress = false;
            });
    }

    extractError(error) {
        if (!error) return 'Unknown error';
        if (error.body && error.body.message) return error.body.message;
        if (typeof error.message === 'string') return error.message;
        return JSON.stringify(error);
    }
}