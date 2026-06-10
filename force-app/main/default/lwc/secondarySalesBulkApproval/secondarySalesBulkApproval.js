/**
 * secondarySalesBulkApproval — S2-SSC-03
 *
 * Manager-facing grid of Pending/Submitted Secondary_Sales__c records owned
 * by the running user's direct reports. Manager selects rows + Approve OR
 * Reject (Reject prompts for reason, which is now required by VR
 * SS_Rejection_Reason_Required). BRD §9.5.
 *
 * Apex surface:
 *   getPendingForManager()         — cacheable @wire
 *   updateApproval(String jsonBody) — accepts {ids, action, reason}
 */
import { LightningElement, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getPendingForManager
    from '@salesforce/apex/SecondarySalesApprovalController.getPendingForManager';
import updateApproval
    from '@salesforce/apex/SecondarySalesApprovalController.updateApproval';

const COLUMNS = [
    { label: 'Record',    fieldName: 'name',        type: 'text' },
    { label: 'Account',   fieldName: 'accountName', type: 'text' },
    { label: 'Owner',     fieldName: 'ownerName',   type: 'text' },
    { label: 'Sale Date', fieldName: 'saleDate',    type: 'date' },
    { label: 'Qty',       fieldName: 'quantity',    type: 'number' },
    { label: 'Value',     fieldName: 'totalValue',  type: 'currency' }
];

export default class SecondarySalesBulkApproval extends LightningElement {
    columns = COLUMNS;
    rows = [];
    errorMessage = '';
    selectedIds = [];
    wiredResult;
    showRejectModal = false;
    rejectionReason = '';

    @wire(getPendingForManager)
    wired(result) {
        this.wiredResult = result;
        if (result.data) {
            this.rows = result.data;
            this.errorMessage = '';
        } else if (result.error) {
            this.rows = [];
            this.errorMessage = this.readError(result.error);
        }
    }

    handleRowSelection(event) {
        this.selectedIds = event.detail.selectedRows.map((r) => r.id);
    }

    handleApprove() {
        this.submit('Approve', null);
    }

    handleReject() {
        if (!this.selectedIds.length) {
            this.toast('No selection', 'Select at least one row first.', 'warning');
            return;
        }
        this.rejectionReason = '';
        this.showRejectModal = true;
    }

    handleRejectReasonChange(event) {
        this.rejectionReason = event.target.value;
    }

    confirmReject() {
        if (!this.rejectionReason || !this.rejectionReason.trim()) {
            this.toast('Reason required', 'Enter a rejection reason.', 'warning');
            return;
        }
        this.showRejectModal = false;
        this.submit('Reject', this.rejectionReason.trim());
    }

    cancelReject() {
        this.showRejectModal = false;
        this.rejectionReason = '';
    }

    submit(action, reason) {
        if (!this.selectedIds.length) {
            this.toast('No selection', 'Select at least one row first.', 'warning');
            return;
        }
        const payload = { ids: this.selectedIds, action };
        if (reason) payload.reason = reason;
        const jsonBody = JSON.stringify(payload);
        updateApproval({ jsonBody })
            .then(() => {
                this.toast('Done', `${action}d ${this.selectedIds.length} record(s).`, 'success');
                this.selectedIds = [];
                return refreshApex(this.wiredResult);
            })
            .catch((err) => {
                this.toast('Error', this.readError(err), 'error');
            });
    }

    readError(err) {
        if (!err) return 'Unknown error.';
        if (err.body && err.body.message) return err.body.message;
        if (err.message) return err.message;
        return JSON.stringify(err);
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    get hasRows() {
        return Array.isArray(this.rows) && this.rows.length > 0;
    }

    get selectionCount() {
        return this.selectedIds.length;
    }
}