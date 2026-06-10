/**
 * visitCheckInCheckOut
 *
 * Two-button Visit record-page widget with always-visible status:
 *   "Check In"  enabled when Check_In_Time__c is null
 *   "Check Out" enabled once checked-in, until Check_Out_Time__c stamped
 */
import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import recordCheckIn from '@salesforce/apex/VisitCheckInController.recordCheckIn';
import recordCheckOut from '@salesforce/apex/VisitCheckInController.recordCheckOut';
import getVisitSnapshot from '@salesforce/apex/VisitCheckInController.getVisitSnapshot';
import computeDistanceMeters from '@salesforce/apex/VisitCheckInController.computeDistanceMeters';

const GEO_OPTIONS = { enableHighAccuracy: true, timeout: 10000, maximumAge: 0 };

/** QA Tracker Visit #25/#26 — non-blocking warning when rep is far from
 *  the registered hospital. Threshold mirrors GeoValidationService.WARN_THRESHOLD_METERS. */
const GEO_WARN_METERS = 500;

const fmt = (lat, lng) => {
    if (lat == null || lng == null) return null;
    return `${Number(lat).toFixed(5)}, ${Number(lng).toFixed(5)}`;
};

export default class VisitCheckInCheckOut extends LightningElement {
    @api recordId;

    checkInTime;
    checkOutTime;
    checkInLat;
    checkInLng;
    checkOutLat;
    checkOutLng;

    error;
    busy = false;

    // Distance-warning modal state (Visit #25/#26).
    showGeoWarning = false;
    pendingDistance;   // integer meters, surfaced in the modal copy
    pendingLat;
    pendingLng;

    wiredSnapshotRef;

    @wire(getVisitSnapshot, { recordId: '$recordId' })
    wiredSnapshot(result) {
        this.wiredSnapshotRef = result;
        const { data, error } = result;
        if (data) {
            this.checkInTime  = data.checkInTime  ?? null;
            this.checkOutTime = data.checkOutTime ?? null;
            this.checkInLat   = data.checkInLat   ?? null;
            this.checkInLng   = data.checkInLng   ?? null;
            this.checkOutLat  = data.checkOutLat  ?? null;
            this.checkOutLng  = data.checkOutLng  ?? null;
            this.error = undefined;
        } else if (error) {
            this.error = error?.body?.message || error?.message || 'Could not load Visit.';
        }
    }

    get hasCheckIn()       { return Boolean(this.checkInTime); }
    get hasCheckOut()      { return Boolean(this.checkOutTime); }
    get checkInDisabled()  { return this.hasCheckIn  || this.busy; }
    get checkOutDisabled() { return !this.hasCheckIn || this.hasCheckOut || this.busy; }
    get isCompleted()      { return this.hasCheckIn && this.hasCheckOut; }
    get checkInGeoLabel()  { return fmt(this.checkInLat, this.checkInLng); }
    get checkOutGeoLabel() { return fmt(this.checkOutLat, this.checkOutLng); }

    get durationMinutes() {
        if (!this.isCompleted) return null;
        const startMs = new Date(this.checkInTime).getTime();
        const endMs   = new Date(this.checkOutTime).getTime();
        if (Number.isNaN(startMs) || Number.isNaN(endMs) || endMs <= startMs) return null;
        return Math.round((endMs - startMs) / 60000);
    }

    async handleCheckIn() {
        // Pre-DML distance precheck (Visit #25/#26). Acquire coords, ask Apex
        // for distance vs Account billing coords, and if >500 m surface a
        // non-blocking modal with Proceed / Recheck.
        this.busy = true;
        try {
            const coords = await this.getCoords();
            if (coords.lat == null || coords.lng == null) {
                // No GPS fix — preserve existing behavior (record without geo).
                await this.executeCheckIn(coords.lat, coords.lng);
                return;
            }
            let distance = null;
            try {
                distance = await computeDistanceMeters({
                    visitId: this.recordId,
                    lat: coords.lat,
                    lng: coords.lng
                });
            } catch (precheckErr) {
                // Precheck failure must NOT block the rep — proceed silently
                // (matches BRD §6.1: warning is advisory, never blocks).
                // eslint-disable-next-line no-console
                console.warn('computeDistanceMeters failed, proceeding', precheckErr);
            }
            if (distance != null && distance > GEO_WARN_METERS) {
                this.pendingDistance = distance;
                this.pendingLat = coords.lat;
                this.pendingLng = coords.lng;
                this.showGeoWarning = true;
                this.busy = false;
                return;
            }
            await this.executeCheckIn(coords.lat, coords.lng);
        } catch (e) {
            this.toast('Action failed',
                e?.body?.message || e?.message || 'Unknown error',
                'error', 'sticky');
            this.busy = false;
        }
    }

    handleCheckOut() {
        this.runWithGeo(
            (lat, lng) => recordCheckOut({ recordId: this.recordId, lat, lng }),
            'Checked Out', 'Visit check-out captured.'
        );
    }

    /** Proceed button on the distance-warning modal — commit the check-in
     *  with the originally-acquired coords. */
    async handleGeoProceed() {
        this.showGeoWarning = false;
        this.busy = true;
        await this.executeCheckIn(this.pendingLat, this.pendingLng);
        this.pendingDistance = undefined;
        this.pendingLat = undefined;
        this.pendingLng = undefined;
    }

    /** Recheck button — re-acquire coords and re-run the precheck loop. */
    handleGeoRecheck() {
        this.showGeoWarning = false;
        this.pendingDistance = undefined;
        this.pendingLat = undefined;
        this.pendingLng = undefined;
        // Re-enter handleCheckIn so the user gets a fresh GPS sample.
        this.handleCheckIn();
    }

    /** Commits the check-in to Apex once the user has either passed the
     *  distance precheck or explicitly chosen Proceed on the modal. */
    async executeCheckIn(lat, lng) {
        try {
            const updated = await recordCheckIn({ recordId: this.recordId, lat, lng });
            this.applyUpdatedVisit(updated);
            this.toast('Checked In', 'Visit check-in captured.', 'success');
            refreshApex(this.wiredSnapshotRef).catch(() => {});
        } catch (e) {
            this.toast('Action failed',
                e?.body?.message || e?.message || 'Unknown error',
                'error', 'sticky');
        } finally {
            this.busy = false;
        }
    }

    get geoWarningMessage() {
        if (this.pendingDistance == null) return '';
        return `You are ${this.pendingDistance} meters away from this Account's registered location. Check in here anyway?`;
    }

    async runWithGeo(apexFactory, successTitle, successMsg) {
        this.busy = true;
        try {
            const coords = await this.getCoords();
            const updated = await apexFactory(coords.lat, coords.lng);
            this.applyUpdatedVisit(updated);
            this.toast(successTitle, successMsg, 'success');
            refreshApex(this.wiredSnapshotRef).catch(() => {});
        } catch (e) {
            this.toast('Action failed',
                e?.body?.message || e?.message || 'Unknown error',
                'error', 'sticky');
        } finally {
            this.busy = false;
        }
    }

    applyUpdatedVisit(rec) {
        if (!rec) return;
        this.checkInTime  = rec.Check_In_Time__c  ?? null;
        this.checkOutTime = rec.Check_Out_Time__c ?? null;
        this.checkInLat   = rec.Geo_Location__Latitude__s  ?? null;
        this.checkInLng   = rec.Geo_Location__Longitude__s ?? null;
        this.checkOutLat  = rec.Check_Out_Location__Latitude__s  ?? null;
        this.checkOutLng  = rec.Check_Out_Location__Longitude__s ?? null;
    }

    getCoords() {
        return new Promise((resolve) => {
            if (!navigator || !navigator.geolocation) {
                this.toast('Location unavailable',
                    'This device cannot provide a GPS fix; recording without geo.', 'warning');
                resolve({ lat: null, lng: null });
                return;
            }
            navigator.geolocation.getCurrentPosition(
                (pos) => resolve({ lat: pos.coords.latitude, lng: pos.coords.longitude }),
                (err) => {
                    this.toast('Location denied',
                        (err && err.message) ? err.message + ' Visit will record without geo.'
                                             : 'Browser denied location; recording without geo.',
                        'warning');
                    resolve({ lat: null, lng: null });
                },
                GEO_OPTIONS
            );
        });
    }

    toast(title, message, variant, mode) {
        this.dispatchEvent(new ShowToastEvent({
            title, message, variant, mode: mode || 'dismissable'
        }));
    }
}