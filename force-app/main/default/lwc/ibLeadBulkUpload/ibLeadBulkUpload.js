/**
 * ibLeadBulkUpload — slice S2-LMQ-03 (usability hardening: S2-LMQ-03.1;
 * marshaller fix: S2-LMQ-03.4; Jest-friendly helper split: F-09)
 *
 * CSV bulk-upload UI for IB leads. Reads a local CSV file, parses it,
 * validates required fields client-side, and posts the valid rows to the
 * Apex controller IbLeadBulkUploadController.insertLeads. The Apex insert
 * fires the LeadTrigger which delegates to LeadAssignmentService — the
 * routing infrastructure is already in place from S2-LMQ-02.
 *
 * The CSV parser, the jsonRows payload builder, and the sample-CSV
 * data URL live in `./csvHelper` as pure functions so Jest tests can
 * exercise them without navigating LWC's @track / @api encapsulation.
 * The LWC class itself holds only UI state and event wiring.
 *
 * Bounded scope:
 *   - 7-column CSV (FirstName, LastName, Company, Email, Phone, Country, Theme)
 *   - Required fields: LastName, Company (Salesforce platform requirement on Lead)
 *   - Per-row validation only; no duplicate detection in the UI
 *   - No MSO conversion logic (slice S2-LMQ-04)
 *   - No file persistence; everything is in-memory until the user clicks Upload
 */
import { LightningElement, track } from 'lwc';
import insertLeads from '@salesforce/apex/IbLeadBulkUploadController.insertLeads';
import { parseCsv, buildJsonRows, buildSampleCsvDataUrl } from './csvHelper';

const PREVIEW_COLUMNS = [
    { label: 'Row',         fieldName: 'rowIndex',  type: 'number', initialWidth: 60 },
    { label: 'Valid',       fieldName: 'isValid',   type: 'boolean', initialWidth: 80 },
    { label: 'First Name',  fieldName: 'FirstName', type: 'text' },
    { label: 'Last Name',   fieldName: 'LastName',  type: 'text' },
    { label: 'Company',     fieldName: 'Company',   type: 'text' },
    { label: 'Email',       fieldName: 'Email',     type: 'email' },
    { label: 'Phone',       fieldName: 'Phone',     type: 'phone' },
    { label: 'Country',     fieldName: 'Country',   type: 'text' },
    { label: 'Theme',       fieldName: 'Theme',     type: 'text' },
    { label: 'Issue',       fieldName: 'issue',     type: 'text' }
];

const RESULT_COLUMNS = [
    { label: 'Row',     fieldName: 'rowIndex', type: 'number', initialWidth: 60 },
    { label: 'Status',  fieldName: 'status',   type: 'text' },
    { label: 'Lead Id', fieldName: 'leadId',   type: 'text' },
    { label: 'Message', fieldName: 'message',  type: 'text' }
];

export default class IbLeadBulkUpload extends LightningElement {

    @track parsedRows = [];
    @track results = [];

    parseError = '';
    uploadInProgress = false;

    previewColumns = PREVIEW_COLUMNS;
    resultColumns  = RESULT_COLUMNS;

    // ---- derived view state ----

    get hasParsedRows()   { return this.parsedRows.length > 0; }
    get parsedRowCount()  { return this.parsedRows.length; }
    get validRowCount()   { return this.parsedRows.filter(r => r.isValid).length; }
    get invalidRowCount() { return this.parsedRows.filter(r => !r.isValid).length; }
    get uploadDisabled()  { return this.uploadInProgress || this.validRowCount === 0; }

    get hasResults()    { return this.results.length > 0; }
    get attemptedCount() { return this.results.length; }
    get successCount()   { return this.results.filter(r => r.status === 'OK').length; }
    get errorCount()     { return this.results.filter(r => r.status !== 'OK').length; }

    get sampleCsvDataUrl() {
        return buildSampleCsvDataUrl();
    }

    // ---- file ingest ----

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

    // ---- upload ----

    handleUpload() {
        const validRows = this.parsedRows.filter(r => r.isValid);
        if (validRows.length === 0) {
            return;
        }
        this.uploadInProgress = true;
        this.results = [];

        // Build a JSON string payload. The Apex method takes a single
        // `String jsonRows` parameter (NOT `List<DTO>`) to bypass the
        // Aura @AuraEnabled parameter marshaller, which silently drops
        // class-typed parameter fields in this org. See
        // docs/decisions/S2-LMQ-03.4-bulk-upload-string-payload.md.
        const jsonRows = buildJsonRows(validRows);

        insertLeads({ jsonRows })
            .then(serverResults => {
                this.results = (serverResults || []).map(sr => ({
                    rowIndex: sr.rowIndex,
                    status:   sr.success ? 'OK' : 'Error',
                    leadId:   sr.leadId,
                    message:  sr.message || ''
                }));
            })
            .catch(error => {
                this.results = [{
                    rowIndex: 0,
                    status:   'Error',
                    leadId:   '',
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