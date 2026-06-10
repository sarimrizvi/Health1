import { LightningElement, api, wire, track } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getRatingsForSession from '@salesforce/apex/LDRatingHistoryController.getRatingsForSession';
import saveRating from '@salesforce/apex/LDRatingHistoryController.saveRating';
import submitSession from '@salesforce/apex/LDRatingHistoryController.submitSession';

const RATING_OPTIONS = [
    { label: '1 - Basic', value: '1' },
    { label: '2 - Intermediate', value: '2' },
    { label: '3 - Advanced', value: '3' },
    { label: '4 - Role Model', value: '4' }
];

const FORM_LABELS = {
    'Sales Leader — FLM/SLM': {
        self: 'Baseline',
        reviewer: 'By Manager'
    },
    'Frontline — Tender': {
        self: 'Baseline',
        reviewer: 'By Manager'
    },
    'Frontline — Trade/KA/Endo/Sironix': {
        self: 'Baseline',
        reviewer: 'By Manager'
    }
};

const DEFAULT_LABELS = { self: 'Baseline', reviewer: 'By Manager' };

function avg(nums) {
    const cleaned = nums.filter((n) => n !== null && n !== undefined && !Number.isNaN(n));
    if (cleaned.length === 0) return null;
    const sum = cleaned.reduce((a, b) => a + b, 0);
    return Number((sum / cleaned.length).toFixed(2));
}

export default class LdRatingHistoryGrid extends LightningElement {
    @api recordId;
    @track rows = [];
    @track formType;
    @track currentSessionType;
    @track currentSessionStatus;
    @track isLocked = false;
    @track currentUserRole = 'Viewer';
    @track isLoading = false;
    wiredResult;

    ratingOptions = RATING_OPTIONS;

    @wire(getRatingsForSession, { sessionId: '$recordId' })
    wiredRatings(result) {
        this.wiredResult = result;
        if (result.data) {
            this.formType = result.data.formType;
            this.currentSessionType = result.data.currentSessionType;
            this.currentSessionStatus = result.data.currentSessionStatus;
            this.isLocked = result.data.isLocked === true;
            this.currentUserRole = result.data.currentUserRole || 'Viewer';
            this.rows = (result.data.rows || []).map((row) => ({ ...row, _dirty: false }));
        } else if (result.error) {
            this.showToast('Error', this.errorMessage(result.error), 'error');
        }
    }

    get hasRows() {
        return this.rows && this.rows.length > 0;
    }

    get selfLabel() {
        return (FORM_LABELS[this.formType] || DEFAULT_LABELS).self;
    }

    get reviewerLabel() {
        return (FORM_LABELS[this.formType] || DEFAULT_LABELS).reviewer;
    }

    get isCoachee() {
        return this.currentUserRole === 'Coachee';
    }

    get isCoach() {
        return this.currentUserRole === 'Coach';
    }

    // Final lock — no edits by anyone (except L&D Admin via VR bypass).
    get isFinalLocked() {
        return this.currentSessionStatus === 'Submitted'
            || this.currentSessionStatus === 'Locked'
            || this.isLocked;
    }

    // Coachee has handed off but coach has not yet finalised.
    get isReadyForCoachReview() {
        return this.currentSessionStatus === 'Ready for Coach Review'
            || this.currentSessionStatus === 'In Progress — Coach Review';
    }

    // Banner / overall-read-only flag. Keep the legacy `isSubmitted` name for the
    // template binding but make it role-aware: Coach can still edit during the
    // "Ready for Coach Review" stage.
    get isSubmitted() {
        if (this.isFinalLocked) return true;
        // Coachee post-handoff: form is read-only for them but NOT for the coach.
        if (this.isReadyForCoachReview && this.isCoachee) return true;
        return false;
    }

    get cardTitle() {
        if (this.isFinalLocked) {
            return 'Coaching Form (Submitted — Read-Only)';
        }
        if (this.isReadyForCoachReview) {
            return this.isCoachee
                ? 'Coaching Form (Submitted — Awaiting Coach Review)'
                : 'Coaching Form (Awaiting Your Review)';
        }
        return 'Coaching Form';
    }

    get showCoacheeHandoffBanner() {
        return this.isReadyForCoachReview && this.isCoachee;
    }

    get showCoachHandoffBanner() {
        return this.isReadyForCoachReview && this.isCoach;
    }

    get gridCssClass() {
        return this.isSubmitted ? 'grid-scroll slds-p-horizontal_small submitted-form' : 'grid-scroll slds-p-horizontal_small';
    }

    // Both Coachee and Coach see both columns. The column they don't own is read-only.
    get showReviewerColumn() {
        return true;
    }

    // Self column read-only once Coachee submits (handoff to coach) or final lock.
    get selfReadOnly() {
        if (this.isFinalLocked) return true;
        if (this.isReadyForCoachReview) return true; // Coachee handed off; nobody edits self.
        return !this.isCoachee;
    }

    // Reviewer column editable for the Coach until the Final lock (Submitted).
    get reviewerReadOnly() {
        if (this.isFinalLocked) return true;
        return !this.isCoach;
    }

    get observationsReadOnly() {
        if (this.isFinalLocked) return true;
        return !this.isCoach;
    }

    // Save: Coachee saves until they've handed off; Coach saves until final lock.
    get showSaveButton() {
        if (this.isFinalLocked) return false;
        if (this.isCoach) return true; // Coach can save through "Ready for Coach Review" too.
        if (this.isCoachee) return !this.isReadyForCoachReview;
        return false;
    }

    // Submit visibility mirrors save — but with role-specific availability per stage:
    //  - Coachee can submit (handoff) only while status is pre-handoff.
    //  - Coach can submit (final lock) only after Coachee has handed off (Ready for Coach Review) — or as a single-shot if cycle is already in coach phase.
    get showSubmitButton() {
        if (this.isFinalLocked) return false;
        if (this.isCoach) return true;
        if (this.isCoachee) return !this.isReadyForCoachReview;
        return false;
    }

    // Disable Submit until the submitting role's column is complete.
    // Coachee needs every self filled; Coach needs every reviewer filled.
    get submitDisabled() {
        if (this.isLoading) return true;
        if (!this.rows || this.rows.length === 0) return true;
        if (this.isFinalLocked) return true;
        if (this.isCoach) {
            // Coach can submit at any pre-lock stage as long as reviewer column is complete.
            return this.rows.some((r) => !r.reviewerRating);
        }
        if (this.isCoachee) {
            if (this.isReadyForCoachReview) return true; // already handed off
            return this.rows.some((r) => !r.selfRating);
        }
        return true;
    }

    get showBaseline() {
        return this.currentSessionType && this.currentSessionType !== 'Baseline' && this.currentSessionType !== 'Month 1';
    }

    get showS1() {
        return this.currentSessionType === 'Session 2' || this.currentSessionType === 'Session 3';
    }

    get showS2() {
        return this.currentSessionType === 'Session 3';
    }

    get groups() {
        if (!this.rows || this.rows.length === 0) return [];
        const groupsByName = new Map();
        for (const r of this.rows) {
            const key = r.competency || '—';
            if (!groupsByName.has(key)) {
                groupsByName.set(key, { competency: key, headerKey: 'h-' + key, summaryKey: 's-' + key, rows: [] });
            }
            groupsByName.get(key).rows.push(r);
        }
        const out = [];
        for (const grp of groupsByName.values()) {
            grp.rows = grp.rows.map((r, i) => ({
                ...r,
                displayCompetency: i === 0 ? grp.competency : ''
            }));
            const selfNums = grp.rows.map((r) => (r.selfRating ? parseFloat(r.selfRating) : null));
            const reviewerNums = grp.rows.map((r) => (r.reviewerRating ? parseFloat(r.reviewerRating) : null));
            const avgNums = grp.rows.map((r) => (r.averageRating != null ? Number(r.averageRating) : null));
            const baselineNums = grp.rows.map((r) => (r.baselineAvg != null ? Number(r.baselineAvg) : null));
            const s1Nums = grp.rows.map((r) => (r.s1Avg != null ? Number(r.s1Avg) : null));
            const s2Nums = grp.rows.map((r) => (r.s2Avg != null ? Number(r.s2Avg) : null));
            grp.selfAvg = avg(selfNums);
            grp.reviewerAvg = avg(reviewerNums);
            grp.overallAvg = avg(avgNums);
            grp.baselineGroupAvg = avg(baselineNums);
            grp.s1GroupAvg = avg(s1Nums);
            grp.s2GroupAvg = avg(s2Nums);
            out.push(grp);
        }
        return out;
    }

    handleSelfRatingChange(event) {
        const ratingId = event.target.dataset.id;
        const value = event.detail.value;
        this.rows = this.rows.map((r) =>
            r.ratingId === ratingId ? { ...r, selfRating: value, _dirty: true } : r
        );
    }

    handleReviewerRatingChange(event) {
        const ratingId = event.target.dataset.id;
        const value = event.detail.value;
        this.rows = this.rows.map((r) =>
            r.ratingId === ratingId ? { ...r, reviewerRating: value, _dirty: true } : r
        );
    }

    handleObservationsChange(event) {
        const ratingId = event.target.dataset.id;
        const value = event.target.value;
        this.rows = this.rows.map((r) =>
            r.ratingId === ratingId ? { ...r, observations: value, _dirty: true } : r
        );
    }

    async handleSaveAll() {
        const dirtyRows = this.rows.filter((r) => r._dirty);
        if (dirtyRows.length === 0) {
            this.showToast('No changes', 'Nothing to save.', 'info');
            return;
        }
        this.isLoading = true;
        try {
            for (const r of dirtyRows) {
                await saveRating({
                    ratingId: r.ratingId,
                    selfRating: r.selfRating || null,
                    reviewerRating: r.reviewerRating || null,
                    observations: r.observations || null
                });
            }
            await refreshApex(this.wiredResult);
            this.showToast('Saved', `${dirtyRows.length} rating(s) updated.`, 'success');
        } catch (err) {
            this.showToast('Save failed', this.errorMessage(err), 'error');
        } finally {
            this.isLoading = false;
        }
    }

    async handleSubmit() {
        if (this.submitDisabled) {
            this.showToast('Cannot submit', 'All ratings must have both scores before submitting.', 'warning');
            return;
        }
        // Save any pending edits before submitting.
        const dirtyRows = this.rows.filter((r) => r._dirty);
        this.isLoading = true;
        try {
            for (const r of dirtyRows) {
                await saveRating({
                    ratingId: r.ratingId,
                    selfRating: r.selfRating || null,
                    reviewerRating: r.reviewerRating || null,
                    observations: r.observations || null
                });
            }
            // Capture role BEFORE refresh — refreshApex will repaint state.
            const submittingAsCoachee = this.isCoachee;
            await submitSession({ sessionId: this.recordId });
            await refreshApex(this.wiredResult);
            if (submittingAsCoachee) {
                this.showToast(
                    'Submitted for coach review',
                    'Your ratings are handed off to your coach. They will review and finalize.',
                    'success'
                );
            } else {
                this.showToast('Submitted', 'Session locked. No further edits allowed.', 'success');
            }
        } catch (err) {
            this.showToast('Submit failed', this.errorMessage(err), 'error');
        } finally {
            this.isLoading = false;
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    errorMessage(error) {
        if (!error) return 'Unknown error';
        if (error.body && error.body.message) return error.body.message;
        if (error.message) return error.message;
        return JSON.stringify(error);
    }
}