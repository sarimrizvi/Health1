import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { getRecord } from 'lightning/uiRecordApi';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getState from '@salesforce/apex/EventSubmitController.getState';
import submitForApproval from '@salesforce/apex/EventSubmitController.submitForApproval';

// Track these fields via LDS so inline-edits on Status / budget auto-refresh the pre-flight state.
const TRACKED_FIELDS = [
    'Event__c.Status__c',
    'Event__c.Total_Budget_Cost__c',
    'Event__c.Budget_Cost__c'
];

export default class EventSubmit extends LightningElement {
    @api recordId;

    wiredStateRef;
    state;
    error;
    showSubmitDialog = false;
    submitting = false;
    comments = '';
    initialRecordLoaded = false;

    @wire(getState, { eventId: '$recordId' })
    wiredState(result) {
        this.wiredStateRef = result;
        if (result.data) {
            this.state = result.data;
            this.error = undefined;
        } else if (result.error) {
            this.error = result.error?.body?.message || result.error?.message || 'Failed to load';
            this.state = undefined;
        }
    }

    @wire(getRecord, { recordId: '$recordId', fields: TRACKED_FIELDS })
    wiredRecord(result) {
        // First fire is the initial load; subsequent fires mean a tracked field changed (inline-edit save).
        // In either case, refresh the imperative getState so blockerReason / attachmentCount are current.
        if (result.data) {
            if (this.initialRecordLoaded && this.wiredStateRef) {
                refreshApex(this.wiredStateRef);
            }
            this.initialRecordLoaded = true;
        }
    }

    get hasState() { return Boolean(this.state); }
    // Only the record owner sees this component — approvers/others cannot resubmit (incl. Rejected events).
    get isOwner() { return this.state?.isOwner === true; }
    get canSubmit() { return this.state?.canSubmit === true; }
    get blockerReason() { return this.state?.blockerReason; }
    get attachmentCount() { return this.state?.attachmentCount ?? 0; }
    get hasAttachments() { return this.attachmentCount > 0; }
    get statusLabel() { return this.state?.currentStatus || ''; }
    get noAttachmentWarning() { return !this.hasAttachments; }
    get submitButtonLabel() { return this.hasAttachments ? 'Submit' : 'Go ahead without Attachment'; }
    get submitButtonVariant() { return this.hasAttachments ? 'brand' : 'destructive'; }
    get modalTitle() { return this.hasAttachments ? 'Submit for Approval' : 'No attachment'; }

    handleCommentsChange(event) { this.comments = event.target.value; }

    async handleSubmitClick() {
        if (!this.canSubmit) {
            this.toast('Cannot submit', this.blockerReason, 'warning', 'sticky');
            return;
        }
        // Refresh state so the latest attachmentCount is reflected (uploads from a sibling LWC
        // don't auto-invalidate this wire's cache).
        await refreshApex(this.wiredStateRef);
        this.comments = '';
        this.showSubmitDialog = true;
    }

    handleGoBack() { this.showSubmitDialog = false; }

    async handleConfirmSubmit() {
        this.showSubmitDialog = false;
        await this.doSubmit();
    }

    async doSubmit() {
        this.submitting = true;
        try {
            await submitForApproval({
                eventId: this.recordId,
                comments: this.comments || 'Submitted via Event Submit LWC'
            });
            this.toast('Submitted', 'Event sent for approval.', 'success');
            await refreshApex(this.wiredStateRef);
        } catch (e) {
            this.toast('Submission failed', e?.body?.message || e?.message || 'Unknown error', 'error', 'sticky');
        } finally {
            this.submitting = false;
        }
    }

    toast(title, message, variant, mode) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant, mode: mode || 'dismissable' }));
    }
}