import { LightningElement, api, wire } from 'lwc';
import getYearlyCycles from '@salesforce/apex/ManagerCoachingDashboardController.getYearlyCycles';

export default class CoachingCycleYearlyHistory extends LightningElement {
    @api recordId;
    @api repProfileId;

    yearGroups = [];
    activeYears = [];
    errorMessage = '';
    loaded = false;

    get effectiveRepProfileId() {
        // Null (not undefined) so the @wire fires even when no Id is in scope.
        return this.repProfileId || this.recordId || null;
    }

    @wire(getYearlyCycles, { repProfileId: '$effectiveRepProfileId' })
    wiredHistory({ data, error }) {
        this.loaded = true;
        if (data) {
            this.yearGroups = data.map((y) => ({
                ...y,
                accordionLabel: `${y.label}  —  ${y.totalCycles} cycle(s)${
                    y.avgCoachScore != null ? `  •  avg coach ${y.avgCoachScore}` : ''
                }`
            }));
            this.activeYears = this.yearGroups.length > 0
                ? [String(this.yearGroups[0].year)]
                : [];
            this.errorMessage = '';
        } else if (error) {
            this.yearGroups = [];
            this.errorMessage = error.body && error.body.message
                ? error.body.message
                : 'Could not load yearly cycle history.';
        }
    }

    get hasGroups() {
        return Array.isArray(this.yearGroups) && this.yearGroups.length > 0;
    }

}