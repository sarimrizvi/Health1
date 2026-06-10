import { LightningElement, api, wire } from 'lwc';
import getHistory from '@salesforce/apex/BeatPlanHistoryController.getHistory';

export default class BeatPlanHistory extends LightningElement {
    @api recordId;

    history;
    error;

    @wire(getHistory, { beatPlanId: '$recordId' })
    wiredHistory({ data, error }) {
        if (data) {
            this.history = {
                ...data,
                approvalSteps: (data.approvalSteps || []).map((s, idx) => ({
                    key: `s-${idx}`,
                    ...s,
                    iconClass: this.iconFor(s.status),
                    statusLabel: this.statusLabel(s.status)
                })),
                fieldHistory: (data.fieldHistory || []).map((r, idx) => ({
                    key: `h-${idx}`,
                    ...r
                }))
            };
            this.error = undefined;
        } else if (error) {
            this.error = error?.body?.message || error?.message || 'Failed to load history';
            this.history = undefined;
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

    get hasApproval() {
        return this.history?.hasApprovalProcess === true;
    }

    get hasApprovalSteps() {
        return (this.history?.approvalSteps || []).length > 0;
    }

    get submissionStep() {
        const steps = this.history?.approvalSteps || [];
        return steps.find(s => s.status === 'Started') || null;
    }

    get hasSubmission() {
        return !!this.submissionStep;
    }

    get approvalActionSteps() {
        return (this.history?.approvalSteps || []).filter(s => s.status !== 'Started');
    }

    get hasApprovalActions() {
        return this.approvalActionSteps.length > 0;
    }

    get hasFieldHistory() {
        return (this.history?.fieldHistory || []).length > 0;
    }

    get approvalStatus() {
        return this.history?.overallApprovalStatus || '';
    }
}