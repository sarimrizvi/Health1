/**
 * RepCoverageKpiWidget
 *
 * Rolling 30-day KPI widget for the running user. Four tiles: Days in
 * Field, Accounts Visited, Physicians Visited, Total Visits. Sourced from
 * RepCoverageController.getMyCoverageLast30Days (single SOQL with
 * COUNT_DISTINCT aggregates, cacheable). Closes ACT-002 AC73 coverage
 * part. Home page / App page only — no Account record target because
 * the widget is rep-scoped, not account-scoped.
 */
import { LightningElement, wire } from 'lwc';
import getMyCoverageLast30Days from '@salesforce/apex/RepCoverageController.getMyCoverageLast30Days';

export default class RepCoverageKpiWidget extends LightningElement {
    coverage;
    errorMessage;

    @wire(getMyCoverageLast30Days)
    wiredCoverage({ data, error }) {
        if (data) {
            this.coverage = data;
            this.errorMessage = '';
        } else if (error) {
            this.coverage = null;
            this.errorMessage = error.body && error.body.message
                ? error.body.message
                : 'Could not load coverage KPIs.';
        }
    }

    get hasData() {
        return this.coverage != null;
    }

    get daysInField()       { return this.coverage ? this.coverage.daysInField       : 0; }
    get accountsVisited()   { return this.coverage ? this.coverage.accountsVisited   : 0; }
    get physiciansVisited() { return this.coverage ? this.coverage.physiciansVisited : 0; }
    get totalVisits()       { return this.coverage ? this.coverage.totalVisits       : 0; }
}