/**
 * IbCustomer360Panel
 *
 * Customer 360 panel for the Healthium IB business unit.
 *
 * Rendering state after S3-ACM-02 (2026-04-23):
 *   - Section 1 — Account Profile: LIVE (Account custom fields + standard BillingCountry)
 *   - Section 2 — Contract Status: LIVE — @wire to
 *     IbCustomer360Controller.getContractStatus. Badge mirrors the 60/30/15/0-day
 *     thresholds used by Account_Contract_Renewal_Reminder flow so the UI and
 *     alert scheduler stay in sync.
 *   - Section 3 — Product Registration Matrix: LIVE — @wire to
 *     IbCustomer360Controller.getBrandRegistrationMatrix. Reads Account
 *     BillingCountry and queries Product_Registration__c. Satisfies
 *     IB-ACC-004 AC1/AC4 (formula-live when records update).
 *   - Section 4 — Regulatory & EXIM: LIVE (EXIM_Compliant__c + standard Files via related list)
 *   - Section 5 — Revenue (SAP): STUB, waiting SAP integration (Phase 2 per BRD §9.1)
 *   - Section 6 — Secondary Sales Trend: STUB, waiting S2-SSC-01 Sprint rollup
 *
 * IB-only placement is enforced by admin routing (IB Lightning apps), not
 * client-side BU filtering. Matches the pattern used by asCustomer360Panel.
 */
import { LightningElement, api, wire } from 'lwc';
import getBrandRegistrationMatrix from '@salesforce/apex/IbCustomer360Controller.getBrandRegistrationMatrix';
import getContractStatus from '@salesforce/apex/IbCustomer360Controller.getContractStatus';

const MATRIX_COLUMNS = [
    { label: 'Brand / Division', fieldName: 'division',    type: 'text' },
    { label: 'Status',           fieldName: 'status',      type: 'text' },
    { label: 'Expiry',           fieldName: 'expiryDate',  type: 'date-local' },
    { label: 'Notes',            fieldName: 'notes',       type: 'text', wrapText: true }
];

const BADGE_VARIANT = {
    Expired:      'error',
    Critical:     'warning',
    Warning:      'warning',
    Notice:       'info',
    Current:      'success',
    'No Contract': 'inverse'
};

export default class IbCustomer360Panel extends LightningElement {
    @api recordId;

    matrixColumns = MATRIX_COLUMNS;
    matrixRows = [];
    matrixError = '';
    contract = { status: 'No Contract' };
    contractError = '';

    @wire(getBrandRegistrationMatrix, { accountId: '$recordId' })
    wiredMatrix({ data, error }) {
        if (data) {
            this.matrixRows = data;
            this.matrixError = '';
        } else if (error) {
            this.matrixRows = [];
            this.matrixError = error.body && error.body.message
                ? error.body.message
                : 'Could not load product registration matrix.';
        }
    }

    @wire(getContractStatus, { accountId: '$recordId' })
    wiredContract({ data, error }) {
        if (data) {
            this.contract = data;
            this.contractError = '';
        } else if (error) {
            this.contract = { status: 'No Contract' };
            this.contractError = error.body && error.body.message
                ? error.body.message
                : 'Could not load contract status.';
        }
    }

    get hasMatrix() {
        return Array.isArray(this.matrixRows) && this.matrixRows.length > 0;
    }

    get matrixCount() {
        return this.matrixRows ? this.matrixRows.length : 0;
    }

    get contractBadgeVariant() {
        return BADGE_VARIANT[this.contract.status] || 'inverse';
    }

    get contractBadgeLabel() {
        if (!this.contract || !this.contract.status) return 'No Contract';
        if (this.contract.status === 'No Contract' || this.contract.status === 'Expired') {
            return this.contract.status;
        }
        const days = this.contract.daysToExpiry;
        return `${this.contract.status} — ${days} day${days === 1 ? '' : 's'} to expiry`;
    }

    get hasContract() {
        return this.contract && this.contract.status !== 'No Contract';
    }
}