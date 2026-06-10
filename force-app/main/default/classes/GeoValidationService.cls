/**
 * GeoValidationService
 *
 * Computes the great-circle distance (Haversine) between a Visit's check-in
 * coordinates (`Visit__c.Geo_Location__c`) and the associated Account's
 * registered location (`Account.BillingLatitude` / `Account.BillingLongitude`),
 * populating `Visit__c.Distance_From_Hospital__c` in meters.
 *
 * Policy — BRD §6.1 stage 1:
 *   "if location is outside 500m of registered hospital... a warning is shown
 *    (NOT to block - rep can still proceed)"
 *
 * This service therefore only *populates* the distance. The UI / list view
 * surfaces the warning by rendering the field (optionally color-coded in a
 * future formula field or LWC). We never block the save.
 *
 * Introduced by slice S2-VPE-02.
 */
public with sharing class GeoValidationService {

    @TestVisible
    private static final Decimal WARN_THRESHOLD_METERS = 500;

    /** Earth mean radius in meters (IUGG standard). */
    @TestVisible
    private static final Double EARTH_RADIUS_METERS = 6371000.0;

    /**
     * Populates `Distance_From_Hospital__c` on each visit whose Geo_Location__c
     * AND Account__c are set, and whose linked Account has billing geocodes.
     *
     * Visits missing either side of the pair are left untouched — the field
     * remains blank, which the UI treats as "distance unknown" (not a warning).
     *
     * Bulk-safe: one SOQL for Account geocodes, purely in-memory distance math.
     *
     * @param visits Mutable list from Trigger.new in a before-* context.
     */
    public static void populateDistanceFromHospital(List<Visit__c> visits) {
        if (visits == null || visits.isEmpty()) {
            return;
        }
        // The Location compound (Geo_Location__c) reads as null on an unsaved
        // record even when its component fields are set — so we address the
        // component latitude/longitude directly throughout.
        Set<Id> accountIds = new Set<Id>();
        for (Visit__c v : visits) {
            if (v.Account__c != null
                && v.Geo_Location__Latitude__s != null
                && v.Geo_Location__Longitude__s != null) {
                accountIds.add(v.Account__c);
            }
        }
        if (accountIds.isEmpty()) {
            return;
        }
        Map<Id, Account> accountsById = new Map<Id, Account>(
            [SELECT Id, BillingLatitude, BillingLongitude
             FROM Account
             WHERE Id IN :accountIds]
        );
        for (Visit__c v : visits) {
            if (v.Account__c == null
                || v.Geo_Location__Latitude__s == null
                || v.Geo_Location__Longitude__s == null) {
                continue;
            }
            Account a = accountsById.get(v.Account__c);
            if (a == null || a.BillingLatitude == null || a.BillingLongitude == null) {
                continue;
            }
            Decimal distance = haversineMeters(
                v.Geo_Location__Latitude__s,
                v.Geo_Location__Longitude__s,
                a.BillingLatitude,
                a.BillingLongitude
            );
            v.Distance_From_Hospital__c = distance.setScale(0, System.RoundingMode.HALF_UP);
        }
    }

    /**
     * Great-circle distance in meters between two WGS84 lat/lng pairs.
     * Visible to tests so the Haversine math can be exercised directly
     * with known fixtures (1° latitude ≈ 111,194 m etc).
     */
    @TestVisible
    private static Decimal haversineMeters(Decimal lat1, Decimal lng1, Decimal lat2, Decimal lng2) {
        Double PI_OVER_180 = Math.PI / 180.0;
        Double dLatRad  = (Double.valueOf(lat2 - lat1)) * PI_OVER_180;
        Double dLngRad  = (Double.valueOf(lng2 - lng1)) * PI_OVER_180;
        Double lat1Rad  = Double.valueOf(lat1) * PI_OVER_180;
        Double lat2Rad  = Double.valueOf(lat2) * PI_OVER_180;
        Double sinHalfDLat = Math.sin(dLatRad / 2.0);
        Double sinHalfDLng = Math.sin(dLngRad / 2.0);
        Double a = (sinHalfDLat * sinHalfDLat)
                 + Math.cos(lat1Rad) * Math.cos(lat2Rad)
                 * (sinHalfDLng * sinHalfDLng);
        Double c = 2.0 * Math.atan2(Math.sqrt(a), Math.sqrt(1.0 - a));
        return Decimal.valueOf(EARTH_RADIUS_METERS * c);
    }
}