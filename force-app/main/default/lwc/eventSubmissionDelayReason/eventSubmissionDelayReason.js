import { LightningElement, api, wire } from 'lwc';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import START_DATE_FIELD from '@salesforce/schema/Event__c.Start_Date__c';

const DAYS_THRESHOLD = 15;

export default class EventSubmissionDelayReason extends LightningElement {
    @api recordId;

    @wire(getRecord, { recordId: '$recordId', fields: [START_DATE_FIELD] })
    event;

    get startDate() {
        return getFieldValue(this.event.data, START_DATE_FIELD);
    }

    get daysUntilStart() {
        const s = this.startDate;
        if (!s) return null;
        const start = new Date(s + 'T00:00:00');
        const today = new Date();
        today.setHours(0, 0, 0, 0);
        const ms = start.getTime() - today.getTime();
        return Math.round(ms / 86400000);
    }

    get isVisible() {
        const d = this.daysUntilStart;
        return d !== null && d < DAYS_THRESHOLD;
    }

    get bannerText() {
        const d = this.daysUntilStart;
        if (d === null) return '';
        if (d < 0) return `Start date is ${Math.abs(d)} day(s) in the past — explain the delay.`;
        return `Only ${d} day(s) until Start Date — under the 15-day rule, please explain the delay.`;
    }
}