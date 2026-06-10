import { LightningElement, wire } from 'lwc';
import getDirectReportsSummary from '@salesforce/apex/ManagerCoachingDashboardController.getDirectReportsSummary';

const DASHBOARD_COLUMNS = [
    { label: 'Rep',                  fieldName: 'repName',               type: 'text' },
    { label: 'Role',                 fieldName: 'roleType',              type: 'text' },
    { label: 'Form Type',            fieldName: 'formType',              type: 'text' },
    { label: 'Cycle Status',         fieldName: 'latestCycleStatus',     type: 'text' },
    { label: 'Cycle End',            fieldName: 'latestCycleEnd',        type: 'date' },
    { label: 'Sessions Submitted',   fieldName: 'submittedSessionCount', type: 'number',
      cellAttributes: { alignment: 'center' } },
    { label: 'Sessions Pending',     fieldName: 'pendingSessionCount',   type: 'number',
      cellAttributes: { alignment: 'center' } },
    { label: 'Self Score',           fieldName: 'selfScoreAvg',          type: 'number',
      typeAttributes: { maximumFractionDigits: 2 } },
    { label: 'Coach Score',          fieldName: 'coachScoreAvg',         type: 'number',
      typeAttributes: { maximumFractionDigits: 2 } },
    { label: 'Combined Score',       fieldName: 'combinedScoreAvg',      type: 'number',
      typeAttributes: { maximumFractionDigits: 2 } }
];

export default class ManagerCoachingDashboard extends LightningElement {
    columns = DASHBOARD_COLUMNS;
    rows = [];
    errorMessage = '';

    @wire(getDirectReportsSummary)
    wiredSummary({ data, error }) {
        if (data) {
            this.rows = data;
            this.errorMessage = '';
        } else if (error) {
            this.rows = [];
            this.errorMessage = error.body && error.body.message
                ? error.body.message
                : 'Could not load coaching summary.';
        }
    }

    get hasRows() {
        return Array.isArray(this.rows) && this.rows.length > 0;
    }

    get reportCount() {
        return this.rows ? this.rows.length : 0;
    }
}