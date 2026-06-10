import { LightningElement, api, wire } from 'lwc';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import STATUS_FIELD from '@salesforce/schema/Event__c.Status__c';

const POST_EVENT_FIELDS = [
    'Actual_Event_Date__c',
    'Actual_Attendees__c',
    'Photograph_Count__c',
    'Final_Actual_Cost__c',
    'Total_Actual_From_Lines__c',
    'CSAT_Score__c',
    'MSO_Closer__c',
    'Closure_Date__c'
];

export default class EventPostEventSection extends LightningElement {
    @api recordId;

    @wire(getRecord, { recordId: '$recordId', fields: [STATUS_FIELD] })
    eventRecord;

    get status() {
        return getFieldValue(this.eventRecord.data, STATUS_FIELD);
    }

    get isVisible() {
        const s = this.status;
        return s === 'Approved' || s === 'Completed' || s === 'Closed';
    }

    get fields() {
        return POST_EVENT_FIELDS;
    }
}