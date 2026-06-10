import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import getProgress from '@salesforce/apex/EventApprovalProgressController.getProgress';

const STATUS_LABELS = {
    submitted: 'Submitted',
    approved: 'Approved',
    rejected: 'Rejected',
    pending: 'Pending',
    skipped: 'Skipped',
    not_started: 'Not Started'
};

export default class EventApprovalProgress extends LightningElement {
    @api recordId;
    @api displayMode = 'stepper'; // 'stepper' | 'table'
    @api cardTitle = 'Approval Progress';
    steps = [];
    processStatus = '';
    message = '';
    error;
    wiredResult;
    refreshing = false;

    @wire(getProgress, { eventId: '$recordId' })
    wired(result) {
        this.wiredResult = result;
        const { data, error } = result;
        if (data) {
            this.processStatus = data.processStatus;
            this.message = data.message;
            this.steps = (data.steps || []).map(s => ({
                ...s,
                labelClass: s.status === 'rejected' ? 'slds-text-body_small slds-text-color_error slds-m-top_x-small'
                          : s.status === 'approved' ? 'slds-text-body_small slds-text-color_success slds-m-top_x-small'
                          : s.status === 'pending'  ? 'slds-text-body_small slds-m-top_x-small slds-text-title_bold'
                          : 'slds-text-body_small slds-text-color_weak slds-m-top_x-small',
                statusLabel: STATUS_LABELS[s.status] || s.status,
                statusBadgeClass: this.badgeClassFor(s.status),
                actualApproverLabel: (s.status === 'approved' || s.status === 'rejected' || s.status === 'submitted')
                    ? (s.approverName || '—') : '—'
            }));
            this.error = undefined;
        } else if (error) {
            this.error = error?.body?.message || error?.message || 'Failed to load approval progress.';
            this.steps = [];
        }
    }

    async handleRefresh() {
        this.refreshing = true;
        try {
            await refreshApex(this.wiredResult);
        } finally {
            this.refreshing = false;
        }
    }

    badgeClassFor(status) {
        const base = 'slds-badge ';
        switch (status) {
            case 'approved':    return base + 'slds-theme_success';
            case 'rejected':    return base + 'slds-theme_error';
            case 'pending':     return base + 'slds-theme_warning';
            case 'submitted':   return base + 'slds-theme_info';
            case 'skipped':     return base + 'slds-badge_inverse';
            default:            return base + 'slds-badge_lightest';
        }
    }

    get hasSteps() { return this.steps && this.steps.length > 0; }
    get notSubmitted() { return this.processStatus === 'Not Submitted'; }
    get isStepperMode() { return (this.displayMode || 'stepper').toLowerCase() !== 'table'; }
    get isTableMode() { return (this.displayMode || '').toLowerCase() === 'table'; }
}