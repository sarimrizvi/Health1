/**
 * GeoValidationServiceTest
 *
 * Unit tests for the Haversine distance math and the bulk populate entry
 * point of {@link GeoValidationService}. Uses a direct-call pattern so the
 * test asserts the computed distance in meters rather than relying on the
 * trigger stack (see {@link VisitTriggerHandlerTest} for the trigger path).
 *
 * Introduced by slice S2-VPE-02.
 */
@IsTest
private class GeoValidationServiceTest {

    // Bangalore city centre — the test fixtures use this as the "hospital"
    // and add small latitude offsets to construct known distances:
    //   0.001° lat ≈ 111.2 m
    //   0.004° lat ≈ 445  m  (within the 500 m threshold)
    //   0.005° lat ≈ 556  m  (just outside the threshold)
    //   0.01°  lat ≈ 1112 m  (clearly outside)
    private static final Decimal HOSPITAL_LAT = 12.9716;
    private static final Decimal HOSPITAL_LNG = 77.5946;

    @IsTest
    static void haversine_sameLocation_returnsZero() {
        Test.startTest();
        Decimal distance = (Decimal) invokeHaversine(
            HOSPITAL_LAT, HOSPITAL_LNG, HOSPITAL_LAT, HOSPITAL_LNG
        );
        Test.stopTest();

        System.assert(distance < 1, 'Same lat/lng must be effectively zero meters, got ' + distance);
    }

    @IsTest
    static void haversine_oneDegreeLatitude_isAboutOneElevenKm() {
        Test.startTest();
        Decimal distance = (Decimal) invokeHaversine(0.0, 0.0, 1.0, 0.0);
        Test.stopTest();

        // 1° latitude ≈ 111,195 m at the equator (spherical model). Allow 50 m wiggle.
        System.assert(distance > 111000 && distance < 111400,
            'One latitude degree should be ~111,195 m, got ' + distance);
    }

    @IsTest
    static void haversine_tenMeterOffset_isWithinThreshold() {
        Test.startTest();
        Decimal distance = (Decimal) invokeHaversine(
            HOSPITAL_LAT, HOSPITAL_LNG,
            HOSPITAL_LAT + 0.004, HOSPITAL_LNG
        );
        Test.stopTest();

        System.assert(distance < GeoValidationService.WARN_THRESHOLD_METERS,
            '~445m offset should be under the 500m threshold, got ' + distance);
    }

    @IsTest
    static void haversine_fiveHundredMeterOffset_crossesThreshold() {
        Test.startTest();
        Decimal distance = (Decimal) invokeHaversine(
            HOSPITAL_LAT, HOSPITAL_LNG,
            HOSPITAL_LAT + 0.005, HOSPITAL_LNG
        );
        Test.stopTest();

        System.assert(distance > GeoValidationService.WARN_THRESHOLD_METERS,
            '~556m offset should exceed the 500m threshold, got ' + distance);
    }

    @IsTest
    static void populate_noVisits_isNoOp() {
        Test.startTest();
        GeoValidationService.populateDistanceFromHospital(null);
        GeoValidationService.populateDistanceFromHospital(new List<Visit__c>());
        Test.stopTest();
        // No assertion beyond "does not throw" — the service must guard the
        // empty and null inputs so a trigger firing on an empty batch is safe.
        System.assert(true, 'Null and empty input must be tolerated');
    }

    @IsTest
    static void populate_visitWithinThreshold_populatesDistance() {
        Account hospital = buildHospital();
        insert hospital;

        Visit__c v = new Visit__c(
            Account__c = hospital.Id,
            Visit_Status__c = 'Planned'
        );
        v.Geo_Location__Latitude__s  = HOSPITAL_LAT + 0.004;
        v.Geo_Location__Longitude__s = HOSPITAL_LNG;

        Test.startTest();
        GeoValidationService.populateDistanceFromHospital(new List<Visit__c>{ v });
        Test.stopTest();

        System.assertNotEquals(null, v.Distance_From_Hospital__c,
            'Distance must be populated when both geolocations are present');
        System.assert(v.Distance_From_Hospital__c > 400 && v.Distance_From_Hospital__c < 500,
            '0.004° lat offset must compute to ~445m, got ' + v.Distance_From_Hospital__c);
    }

    @IsTest
    static void populate_visitMissingGeoLocation_leavesDistanceBlank() {
        Account hospital = buildHospital();
        insert hospital;

        Visit__c v = new Visit__c(
            Account__c = hospital.Id,
            Visit_Status__c = 'Planned'
        );
        // No Geo_Location__c set.

        Test.startTest();
        GeoValidationService.populateDistanceFromHospital(new List<Visit__c>{ v });
        Test.stopTest();

        System.assertEquals(null, v.Distance_From_Hospital__c,
            'Visits without a check-in geolocation must not receive a distance');
    }

    @IsTest
    static void populate_accountMissingBillingGeo_leavesDistanceBlank() {
        // Account WITHOUT billing geo.
        Account hospital = new Account(Name = 'Ungeocoded Hospital');
        insert hospital;

        Visit__c v = new Visit__c(
            Account__c = hospital.Id,
            Visit_Status__c = 'Planned'
        );
        v.Geo_Location__Latitude__s  = HOSPITAL_LAT;
        v.Geo_Location__Longitude__s = HOSPITAL_LNG;

        Test.startTest();
        GeoValidationService.populateDistanceFromHospital(new List<Visit__c>{ v });
        Test.stopTest();

        System.assertEquals(null, v.Distance_From_Hospital__c,
            'Distance cannot be computed when the account has no billing geocode');
    }

    // -------------------------------------------------------------------
    // Fixtures
    // -------------------------------------------------------------------

    private static Account buildHospital() {
        Account a = new Account(
            Name = 'Fixture Hospital',
            BillingLatitude  = HOSPITAL_LAT,
            BillingLongitude = HOSPITAL_LNG
        );
        return a;
    }

    /**
     * Thin wrapper so the test source mentions the helper once; the
     * `@TestVisible` annotation on `haversineMeters` grants test-class
     * access to a private static, keeping the production surface area
     * unchanged.
     */
    private static Object invokeHaversine(Decimal lat1, Decimal lng1, Decimal lat2, Decimal lng2) {
        return GeoValidationService.haversineMeters(lat1, lng1, lat2, lng2);
    }
}