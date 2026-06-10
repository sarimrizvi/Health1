/**
 * VisitCheckInController
 *
 * Apex controller for the visitCheckInCheckOut LWC. Captures the rep's
 * check-in and check-out timestamps plus the device-reported lat/lng on the
 * associated Visit__c. Addresses QA Tracker Visit #1 "Check-in/out not built"
 * and BRD §6.1 / Solutioning §"Check-in/check-out" (lines 93, 682, 701-702, 721):
 *   "Check-in and check-out must be captured. Visit should capture check-in
 *    time, check-out time, geo location, duration."
 *
 * Geo persistence
 *   - Check-in coordinates land on Visit__c.Geo_Location__c (the canonical
 *     check-in geolocation, used by GeoValidationService for the
 *     Distance_From_Hospital__c rollup).
 *   - Check-out coordinates land on Visit__c.Check_Out_Location__c.
 *   - Null lat/lng is tolerated (browser denial / no GPS fix) — the
 *     timestamp still records, the geo fields are left null.
 *
 * Sharing: `with sharing` so the rep can only stamp visits they have
 * record-level access to. The method additionally verifies UserRecordAccess
 * to surface a clear AuraHandledException when sharing forbids the edit
 * (otherwise the DML would throw a less-friendly INSUFFICIENT_ACCESS error).
 *
 * Both methods are NOT cacheable — they perform DML.
 */
public with sharing class VisitCheckInController {

    /** Decimal places retained for lat/lng (matches Geolocation field scale). */
    @TestVisible
    private static final Integer GEO_SCALE = 6;

    /**
     * Stamps Check_In_Time__c = Datetime.now() and writes Geo_Location__c
     * (lat/lng components) on the given Visit. Idempotent guards:
     *   - Throws if the visit is missing.
     *   - Throws if the running user lacks Edit access.
     *   - Throws if Check_In_Time__c is already populated (re-check-in
     *     would otherwise silently overwrite the original audit timestamp).
     *
     * @param recordId Visit__c Id.
     * @param lat      Latitude in decimal degrees; null when geo unavailable.
     * @param lng      Longitude in decimal degrees; null when geo unavailable.
     * @return Updated Visit__c with Check_In_Time__c populated.
     */
    @AuraEnabled
    public static Visit__c recordCheckIn(Id recordId, Decimal lat, Decimal lng) {
        Visit__c v = loadEditableVisit(recordId);
        if (v.Check_In_Time__c != null) {
            throw new AuraHandledException(
                'Visit is already checked-in at ' + String.valueOf(v.Check_In_Time__c) + '.'
            );
        }
        v.Check_In_Time__c = Datetime.now();
        applyGeo(v, 'Geo_Location__Latitude__s', 'Geo_Location__Longitude__s', lat, lng);
        update v;
        return requeryVisit(v.Id);
    }

    /**
     * Stamps Check_Out_Time__c = Datetime.now() and writes Check_Out_Location__c
     * (lat/lng components) on the given Visit. Guards:
     *   - Throws if the visit is missing or Edit access is denied.
     *   - Throws if Check_In_Time__c is null (cannot check out without
     *     checking in first).
     *   - Throws if Check_Out_Time__c is already populated.
     *
     * @param recordId Visit__c Id.
     * @param lat      Latitude in decimal degrees; null when geo unavailable.
     * @param lng      Longitude in decimal degrees; null when geo unavailable.
     * @return Updated Visit__c with Check_Out_Time__c populated.
     */
    @AuraEnabled
    public static Visit__c recordCheckOut(Id recordId, Decimal lat, Decimal lng) {
        Visit__c v = loadEditableVisit(recordId);
        if (v.Check_In_Time__c == null) {
            throw new AuraHandledException(
                'Cannot check out before check-in has been captured.'
            );
        }
        if (v.Check_Out_Time__c != null) {
            throw new AuraHandledException(
                'Visit is already checked-out at ' + String.valueOf(v.Check_Out_Time__c) + '.'
            );
        }
        if (v.Product_Discussed_P1__c == null) {
            throw new AuraHandledException(
                'Add at least one Product Discussed (P1) before checking out.'
            );
        }
        if (v.Post_Call_Notes__c == null || String.isBlank(v.Post_Call_Notes__c)) {
            throw new AuraHandledException(
                'Add Post-Call Notes before checking out.'
            );
        }
        v.Check_Out_Time__c = Datetime.now();
        v.Visit_Status__c = 'Completed';
        applyGeo(v, 'Check_Out_Location__Latitude__s', 'Check_Out_Location__Longitude__s', lat, lng);
        update v;
        return requeryVisit(v.Id);
    }

    // -------------------------------------------------------------------------
    // Private helpers
    // -------------------------------------------------------------------------

    /**
     * Loads the Visit and validates the running user has Edit access. Throws
     * AuraHandledException on missing record or denied access. Returned record
     * carries the fields needed by the guards above (timestamps + geo components).
     */
    private static Visit__c loadEditableVisit(Id recordId) {
        if (recordId == null) {
            throw new AuraHandledException('No Visit Id provided.');
        }
        List<Visit__c> rows = [
            SELECT Id, Check_In_Time__c, Check_Out_Time__c,
                   Geo_Location__Latitude__s, Geo_Location__Longitude__s,
                   Check_Out_Location__Latitude__s, Check_Out_Location__Longitude__s,
                   Product_Discussed_P1__c, Post_Call_Notes__c
            FROM Visit__c
            WHERE Id = :recordId
            LIMIT 1
        ];
        if (rows.isEmpty()) {
            throw new AuraHandledException('Visit not found or you lack access to it.');
        }
        // UserRecordAccess gives a deterministic check independent of FLS so
        // we can surface a clean error instead of a raw DML exception.
        List<UserRecordAccess> ura = [
            SELECT RecordId, HasEditAccess
            FROM UserRecordAccess
            WHERE UserId = :UserInfo.getUserId()
              AND RecordId = :recordId
        ];
        if (ura.isEmpty() || ura[0].HasEditAccess != true) {
            throw new AuraHandledException('You do not have Edit access to this Visit.');
        }
        return rows[0];
    }

    /**
     * Re-queries the Visit so the LWC receives a fresh snapshot post-DML
     * (including compound Geolocation rendering and Duration_Hours__c if
     * the org has a formula computing it).
     */
    private static Visit__c requeryVisit(Id recordId) {
        return [
            SELECT Id, Check_In_Time__c, Check_Out_Time__c,
                   Geo_Location__Latitude__s, Geo_Location__Longitude__s,
                   Check_Out_Location__Latitude__s, Check_Out_Location__Longitude__s,
                   Visit_Status__c
            FROM Visit__c
            WHERE Id = :recordId
            LIMIT 1
        ];
    }

    /**
     * Writes lat/lng onto the supplied compound-component field API names.
     * Null inputs are silently tolerated — the policy is "don't fail if the
     * browser denied location" (BRD §6.1 stage 1).
     */
    private static void applyGeo(Visit__c v, String latField, String lngField,
                                 Decimal lat, Decimal lng) {
        if (lat == null || lng == null) {
            return;
        }
        v.put(latField, lat.setScale(GEO_SCALE, System.RoundingMode.HALF_UP));
        v.put(lngField, lng.setScale(GEO_SCALE, System.RoundingMode.HALF_UP));
    }

    /**
     * Snapshot wrapper used by the LWC's @wire so the page-refresh case
     * can show check-in time, check-out time, AND the geolocation subfields
     * (UI API getRecord can't reliably expose custom Geolocation subfields
     * — SOQL can).
     */
    public class VisitSnapshot {
        @AuraEnabled public Datetime checkInTime;
        @AuraEnabled public Datetime checkOutTime;
        @AuraEnabled public Decimal checkInLat;
        @AuraEnabled public Decimal checkInLng;
        @AuraEnabled public Decimal checkOutLat;
        @AuraEnabled public Decimal checkOutLng;
    }

    /**
     * Pre-DML geo precheck for QA Tracker Visit #25/#26.
     *
     * Computes Haversine distance (meters) between the supplied device
     * coordinates and the Visit's Account.BillingLatitude/BillingLongitude.
     * Used by the LWC to surface a non-blocking "you are X meters away"
     * warning BEFORE recordCheckIn is invoked, so the rep can choose to
     * Proceed or re-acquire GPS (BRD §6.1: warning, not block).
     *
     * Behavior contract for the LWC:
     *   - Visit Id null              -> AuraHandledException
     *   - device lat/lng null        -> returns null (skip warning)
     *   - Account null               -> returns null (skip warning)
     *   - Account has no BillingLat  -> returns null (skip warning)
     *   - All present                -> returns Decimal meters (integer scale)
     *
     * No DML. cacheable=false because the result depends on freshly-acquired
     * device coordinates that vary per click.
     */
    @AuraEnabled(cacheable=false)
    public static Decimal computeDistanceMeters(Id visitId, Decimal lat, Decimal lng) {
        if (visitId == null) {
            throw new AuraHandledException('No Visit Id provided.');
        }
        if (lat == null || lng == null) {
            return null;
        }
        List<Visit__c> rows = [
            SELECT Id, Account__c,
                   Account__r.BillingLatitude, Account__r.BillingLongitude
            FROM Visit__c
            WHERE Id = :visitId
            LIMIT 1
        ];
        if (rows.isEmpty() || rows[0].Account__c == null) {
            return null;
        }
        Decimal accLat = rows[0].Account__r.BillingLatitude;
        Decimal accLng = rows[0].Account__r.BillingLongitude;
        if (accLat == null || accLng == null) {
            return null;
        }
        // Haversine inline (mirrors GeoValidationService.haversineMeters which
        // is @TestVisible private and not accessible from this class).
        final Double EARTH_RADIUS_METERS = 6371000.0;
        Double PI_OVER_180 = Math.PI / 180.0;
        Double dLatRad = (Double.valueOf(accLat - lat)) * PI_OVER_180;
        Double dLngRad = (Double.valueOf(accLng - lng)) * PI_OVER_180;
        Double lat1Rad = Double.valueOf(lat)    * PI_OVER_180;
        Double lat2Rad = Double.valueOf(accLat) * PI_OVER_180;
        Double sinHalfDLat = Math.sin(dLatRad / 2.0);
        Double sinHalfDLng = Math.sin(dLngRad / 2.0);
        Double a = (sinHalfDLat * sinHalfDLat)
                 + Math.cos(lat1Rad) * Math.cos(lat2Rad)
                 * (sinHalfDLng * sinHalfDLng);
        Double c = 2.0 * Math.atan2(Math.sqrt(a), Math.sqrt(1.0 - a));
        Decimal meters = Decimal.valueOf(EARTH_RADIUS_METERS * c);
        return meters.setScale(0, System.RoundingMode.HALF_UP);
    }

    @AuraEnabled(cacheable=true)
    public static VisitSnapshot getVisitSnapshot(Id recordId) {
        VisitSnapshot s = new VisitSnapshot();
        if (recordId == null) return s;
        List<Visit__c> rows = [
            SELECT Check_In_Time__c, Check_Out_Time__c,
                   Geo_Location__Latitude__s, Geo_Location__Longitude__s,
                   Check_Out_Location__Latitude__s, Check_Out_Location__Longitude__s
            FROM Visit__c WHERE Id = :recordId LIMIT 1
        ];
        if (rows.isEmpty()) return s;
        Visit__c v = rows[0];
        s.checkInTime  = v.Check_In_Time__c;
        s.checkOutTime = v.Check_Out_Time__c;
        s.checkInLat   = v.Geo_Location__Latitude__s;
        s.checkInLng   = v.Geo_Location__Longitude__s;
        s.checkOutLat  = v.Check_Out_Location__Latitude__s;
        s.checkOutLng  = v.Check_Out_Location__Longitude__s;
        return s;
    }
}