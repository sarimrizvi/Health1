/**
 * tenderDocumentChecklist — slice S2-OPP-04
 *
 * Visual checklist of the 5 Tender document types (NIT, Technical Bid,
 * Financial Bid, Award Letter, Contract Agreement). Reads attached Files
 * on the current Opportunity record and shows ✓ / ✗ per document type.
 * Required documents are flagged with their gating stage. The panel does
 * NOT block stage transitions — hard enforcement is deferred.
 *
 * Lives on the Opportunity Lightning Record Page (admin places it via
 * App Builder). Designed to be visible on the Tender record type only —
 * the admin controls visibility through Lightning App Builder filters
 * because record-type-aware LWC visibility is a layout concern, not a
 * component concern.
 */
import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import getChecklist from '@salesforce/apex/TenderDocumentChecklistController.getChecklist';

const COLUMNS = [
    { label: 'Document Type',     fieldName: 'documentType',    type: 'text' },
    { label: 'Required',          fieldName: 'requiredLabel',   type: 'text', initialWidth: 100 },
    { label: 'Gating Stage',      fieldName: 'requiredAtStage', type: 'text' },
    { label: 'Status',            fieldName: 'statusLabel',     type: 'text', initialWidth: 110,
      cellAttributes: { class: { fieldName: 'statusClass' } } },
    { label: 'Matched Files',     fieldName: 'matchedFilesText', type: 'text', wrapText: true }
];

export default class TenderDocumentChecklist extends LightningElement {

    @api recordId;

    columns = COLUMNS;
    items = [];
    error;
    isLoading = false;

    wiredResult;

    @wire(getChecklist, { opportunityId: '$recordId' })
    handleWire(result) {
        this.wiredResult = result;
        this.isLoading = !result.data && !result.error;
        if (result.data) {
            this.items = result.data.map(item => ({
                ...item,
                requiredLabel:    item.required ? 'Yes' : 'No',
                statusLabel:      item.uploaded ? 'Uploaded' : 'Missing',
                statusClass:      item.uploaded
                                    ? 'slds-text-color_success'
                                    : (item.required ? 'slds-text-color_destructive' : 'slds-text-color_weak'),
                matchedFilesText: (item.matchedFiles || []).join(', ')
            }));
            this.error = undefined;
        } else if (result.error) {
            this.error = this.extractError(result.error);
            this.items = [];
        }
    }

    get hasItems() {
        return this.items && this.items.length > 0;
    }

    get hasError() {
        return !!this.error;
    }

    get missingRequiredCount() {
        return this.items.filter(i => i.required && !i.uploaded).length;
    }

    get hasMissingRequired() {
        return this.missingRequiredCount > 0;
    }

    handleRefresh() {
        if (this.wiredResult) {
            this.isLoading = true;
            refreshApex(this.wiredResult).finally(() => {
                this.isLoading = false;
            });
        }
    }

    extractError(error) {
        if (!error) return 'Unknown error';
        if (error.body && error.body.message) return error.body.message;
        if (typeof error.message === 'string') return error.message;
        return JSON.stringify(error);
    }
}