import { LightningElement, api, wire } from 'lwc';
import getChecklist from '@salesforce/apex/EventDocumentChecklistController.getChecklist';

const POST_APPROVAL_STATUSES = ['Approved', 'Completed', 'Closed'];

export default class EventDocumentChecklist extends LightningElement {
    @api recordId;

    items = [];
    helpText = '';
    status;
    error;

    @wire(getChecklist, { eventId: '$recordId' })
    wired({ data, error }) {
        if (data) {
            this.items = (data.items || []).map((row, idx) => ({
                key: `doc-${idx}`,
                documentType: row.documentType,
                uploaded: row.uploaded,
                count: row.count,
                icon: row.uploaded ? 'utility:success' : 'utility:close',
                variant: row.uploaded ? 'success' : 'error',
                statusLabel: row.uploaded ? 'Uploaded' : 'Missing'
            }));
            this.helpText = data.helpText;
            this.status = data.status;
            this.error = undefined;
        } else if (error) {
            this.error = error?.body?.message || error?.message || 'Failed to load checklist';
            this.items = [];
        }
    }

    get hasItems() {
        return this.items && this.items.length > 0;
    }

    get isVisible() {
        return POST_APPROVAL_STATUSES.includes(this.status);
    }
}