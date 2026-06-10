import { LightningElement, wire } from 'lwc';
import getGuidance from '@salesforce/apex/EventDocumentGuidanceController.getGuidance';

export default class EventDocumentGuidance extends LightningElement {
    items = [];
    error;

    @wire(getGuidance)
    wired({ data, error }) {
        if (data) {
            this.items = data.map((row, idx) => ({
                key: `g-${idx}`,
                title: row.title,
                body: row.body,
                contextNote: row.contextNote,
                hasContext: Boolean(row.contextNote)
            }));
            this.error = undefined;
        } else if (error) {
            this.error = error?.body?.message || error?.message || 'Failed to load guidance';
            this.items = [];
        }
    }

    get hasItems() {
        return this.items && this.items.length > 0;
    }
}