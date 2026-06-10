import { LightningElement, api, wire } from 'lwc';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import STATUS_FIELD from '@salesforce/schema/Coaching_Cycle__c.Status__c';

export default class CoachingCycleLockedBanner extends LightningElement {
    @api recordId;

    @wire(getRecord, { recordId: '$recordId', fields: [STATUS_FIELD] })
    cycle;

    get status() {
        return getFieldValue(this.cycle.data, STATUS_FIELD);
    }

    get isLocked() {
        return this.status === 'Completed' || this.status === 'Locked';
    }

    get bannerLabel() {
        return this.status === 'Locked'
            ? 'Cycle locked — edit window has closed.'
            : 'Cycle submitted — read-only. Contact L&D admin to reopen.';
    }
}