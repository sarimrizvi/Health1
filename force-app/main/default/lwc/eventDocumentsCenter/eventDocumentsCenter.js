import { LightningElement, api, wire, track } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getCenterData from '@salesforce/apex/EventDocumentsCenterController.getCenterData';
import tagUploadedFiles from '@salesforce/apex/EventDocumentsCenterController.tagUploadedFiles';

export default class EventDocumentsCenter extends LightningElement {
    @api recordId;
    @track guidance = [];
    @track files = [];
    @track docTypeOptions = [];
    selectedDocType;
    error;
    wiredResult;

    acceptedFormats = '.pdf,.png,.jpg,.jpeg,.doc,.docx,.xls,.xlsx,.ppt,.pptx,.txt,.csv';

    @wire(getCenterData, { eventId: '$recordId' })
    wired(result) {
        this.wiredResult = result;
        const { data, error } = result;
        if (data) {
            this.guidance = (data.guidance || []).map((g, idx) => ({
                key: `g-${idx}`,
                title: g.title,
                body: g.body,
                contextNote: g.contextNote,
                hasContext: Boolean(g.contextNote)
            }));
            this.files = data.files || [];
            this.docTypeOptions = (data.docTypes || []).map(o => ({ label: o.label, value: o.value }));
            this.error = undefined;
        } else if (error) {
            this.error = error?.body?.message || error?.message || 'Failed to load documents.';
            this.guidance = [];
            this.files = [];
            this.docTypeOptions = [];
        }
    }

    get hasGuidance() { return this.guidance && this.guidance.length > 0; }
    get hasFiles() { return this.files && this.files.length > 0; }
    get uploadDisabled() { return !this.selectedDocType; }

    handleDocTypeChange(event) {
        this.selectedDocType = event.detail.value;
    }

    async handleUploaded(event) {
        const uploaded = event.detail.files || [];
        if (uploaded.length === 0) return;
        const cdIds = uploaded.map(f => f.documentId);
        try {
            await tagUploadedFiles({
                eventId: this.recordId,
                contentDocumentIds: cdIds,
                docType: this.selectedDocType
            });
            this.dispatchEvent(new ShowToastEvent({
                title: 'Uploaded',
                message: `${uploaded.length} file(s) tagged as "${this.selectedDocType}".`,
                variant: 'success'
            }));
            this.selectedDocType = undefined;
            return refreshApex(this.wiredResult);
        } catch (e) {
            const msg = e?.body?.message || e?.message || 'Could not tag the uploaded file(s).';
            this.dispatchEvent(new ShowToastEvent({
                title: 'Upload tagging failed',
                message: msg,
                variant: 'error'
            }));
        }
    }
}