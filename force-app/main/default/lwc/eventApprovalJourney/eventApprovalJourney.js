import { LightningElement, api, wire } from 'lwc';
import getJourney from '@salesforce/apex/EventApprovalJourneyController.getJourney';

export default class EventApprovalJourney extends LightningElement {
    @api recordId;

    journey;
    error;

    @wire(getJourney, { eventId: '$recordId' })
    wiredJourney({ data, error }) {
        if (data) {
            this.journey = {
                ...data,
                steps: (data.steps || []).map((s, idx) => ({
                    key: `s-${idx}`,
                    ...s,
                    iconClass: this.iconFor(s.status),
                    statusLabel: this.statusLabel(s.status)
                }))
            };
            this.error = undefined;
        } else if (error) {
            this.error = error?.body?.message || error?.message || 'Failed to load journey';
            this.journey = undefined;
        }
    }

    iconFor(status) {
        switch (status) {
            case 'Approved': return 'utility:success';
            case 'Rejected': return 'utility:close';
            case 'Pending': return 'utility:clock';
            case 'Started': return 'utility:play';
            default: return 'utility:dot';
        }
    }

    statusLabel(status) {
        if (!status) return '';
        if (status === 'Started') return 'Submitted';
        return status;
    }

    get hasJourney() {
        return this.journey && this.journey.hasProcess;
    }

    get noProcessYet() {
        return this.journey && !this.journey.hasProcess;
    }
}