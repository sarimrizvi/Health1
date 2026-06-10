/**
 * VisitCheckInControllerTest
 *
 * Coverage for VisitCheckInController.recordCheckIn / recordCheckOut.
 * Addresses QA Tracker Visit #1 "Check-in/out not built".
 *
 *  - recordCheckIn: happy path with geo, no-geo fallback (browser denied),
 *    double-check-in rejection, null id rejection.
 *  - recordCheckOut: happy path with geo, rejects check-out before check-in,
 *    rejects double check-out.
 */
@IsTest
private class VisitCheckInControllerTest {

    /** Mumbai-ish fixture coords. */
    private static final Decimal LAT = 19.076;
    private static final Decimal LNG = 72.877;

    /**
     * Builds a minimal Visit__c with Account + Contact + Call_Type + Visit_Status.
     * Matches the smoke-test payload in the task brief.
     */
    private static Visit__c makeVisit() {
        Account a = TestDataFactory.createAccount();
        // Live Contact_Requires_Email_Or_Phone validation rule on devorg is
        // currently ISBLANK(MobilePhone) (rule-formula drift from source) —
        // supply MobilePhone so the factory insert satisfies it.
        Contact c = TestDataFactory.createContact(
            new Map<String, Object>{
                'AccountId'   => a.Id,
                'MobilePhone' => '+91-9000000001',
                'Email'       => 'qa-visit-checkin@example.com'
            });
        Visit__c v = new Visit__c();
        v.Account__c       = a.Id;
        v.Contact__c       = c.Id;
        v.Call_Type__c     = 'Sales Call';
        v.Visit_Status__c  = 'Planned';
        insert v;
        return v;
    }

    private static Id getProductId() {
        for (Product2 p : [SELECT Id FROM Product2 WHERE IsActive=true LIMIT 1]) return p.Id;
        Product2 p = new Product2(Name='Test Product', IsActive=true);
        insert p;
        return p.Id;
    }

    // -------------------------------------------------------------------------
    // recordCheckIn
    // -------------------------------------------------------------------------

    @IsTest
    static void recordCheckIn_setsTimestampAndGeo() {
        Visit__c v = makeVisit();

        Test.startTest();
        Visit__c out = VisitCheckInController.recordCheckIn(v.Id, LAT, LNG);
        Test.stopTest();

        System.assertNotEquals(null, out.Check_In_Time__c,
            'Check_In_Time__c must be stamped');
        System.assertEquals(LAT, out.Geo_Location__Latitude__s,
            'Lat should round-trip into Geo_Location__c');
        System.assertEquals(LNG, out.Geo_Location__Longitude__s,
            'Lng should round-trip into Geo_Location__c');
    }

    @IsTest
    static void recordCheckIn_noGeo_stillStampsTimestamp() {
        Visit__c v = makeVisit();

        Test.startTest();
        Visit__c out = VisitCheckInController.recordCheckIn(v.Id, null, null);
        Test.stopTest();

        System.assertNotEquals(null, out.Check_In_Time__c,
            'Timestamp must record even when geo denied');
        System.assertEquals(null, out.Geo_Location__Latitude__s,
            'Latitude stays null when geo not provided');
        System.assertEquals(null, out.Geo_Location__Longitude__s,
            'Longitude stays null when geo not provided');
    }

    @IsTest
    static void recordCheckIn_rejectsDoubleCheckIn() {
        Visit__c v = makeVisit();
        VisitCheckInController.recordCheckIn(v.Id, LAT, LNG);

        Boolean threw = false;
        Test.startTest();
        try {
            VisitCheckInController.recordCheckIn(v.Id, LAT, LNG);
        } catch (AuraHandledException ex) {
            threw = true;
        }
        Test.stopTest();
        System.assert(threw, 'Second check-in attempt must throw');
    }

    @IsTest
    static void recordCheckIn_rejectsNullId() {
        Boolean threw = false;
        try {
            VisitCheckInController.recordCheckIn(null, LAT, LNG);
        } catch (AuraHandledException ex) {
            threw = true;
        }
        System.assert(threw, 'Null Visit Id must throw');
    }

    // -------------------------------------------------------------------------
    // recordCheckOut
    // -------------------------------------------------------------------------

    @IsTest
    static void recordCheckOut_setsTimestampAndGeo() {
        Visit__c v = makeVisit();
        VisitCheckInController.recordCheckIn(v.Id, LAT, LNG);
        // Populate required pre-checkout fields
        update new Visit__c(Id=v.Id, Product_Discussed_1__c=getProductId(), Post_Call_Notes__c='Test notes');

        Test.startTest();
        Visit__c out = VisitCheckInController.recordCheckOut(v.Id, LAT, LNG);
        Test.stopTest();

        System.assertNotEquals(null, out.Check_Out_Time__c,
            'Check_Out_Time__c must be stamped');
        System.assertEquals(LAT, out.Check_Out_Location__Latitude__s,
            'Check-out lat should round-trip');
        System.assertEquals(LNG, out.Check_Out_Location__Longitude__s,
            'Check-out lng should round-trip');
        System.assertEquals('Completed', out.Visit_Status__c,
            'Visit_Status__c must flip to Completed on check-out');
    }

    @IsTest
    static void recordCheckOut_rejectsBeforeCheckIn() {
        Visit__c v = makeVisit();

        Boolean threw = false;
        Test.startTest();
        try {
            VisitCheckInController.recordCheckOut(v.Id, LAT, LNG);
        } catch (AuraHandledException ex) {
            threw = true;
        }
        Test.stopTest();
        System.assert(threw, 'Check-out without check-in must throw');
    }

    @IsTest
    static void recordCheckOut_rejectsDoubleCheckOut() {
        Visit__c v = makeVisit();
        VisitCheckInController.recordCheckIn(v.Id, LAT, LNG);
        update new Visit__c(Id=v.Id, Product_Discussed_1__c=getProductId(), Post_Call_Notes__c='Test notes');
        VisitCheckInController.recordCheckOut(v.Id, LAT, LNG);

        Boolean threw = false;
        Test.startTest();
        try {
            VisitCheckInController.recordCheckOut(v.Id, LAT, LNG);
        } catch (AuraHandledException ex) {
            threw = true;
        }
        Test.stopTest();
        System.assert(threw, 'Second check-out attempt must throw');
    }

    @IsTest
    static void recordCheckOut_rejectsWhenProductDiscussedMissing() {
        Visit__c v = makeVisit();
        VisitCheckInController.recordCheckIn(v.Id, LAT, LNG);
        update new Visit__c(Id=v.Id, Post_Call_Notes__c='Notes only');
        // Product_Discussed_1__c intentionally null
        Boolean threw = false;
        Test.startTest();
        try {
            VisitCheckInController.recordCheckOut(v.Id, LAT, LNG);
        } catch (AuraHandledException ex) {
            threw = true;
        }
        Test.stopTest();
        System.assert(threw, 'Check-out without Product_Discussed_1 must throw');
    }

    // -------------------------------------------------------------------------
    // computeDistanceMeters (Visit #25/#26 pre-DML geo precheck)
    // -------------------------------------------------------------------------

    @IsTest
    static void computeDistanceMeters_returnsNullWhenLatLngMissing() {
        Visit__c v = makeVisit();
        Test.startTest();
        Decimal d1 = VisitCheckInController.computeDistanceMeters(v.Id, null, null);
        Decimal d2 = VisitCheckInController.computeDistanceMeters(v.Id, LAT, null);
        Decimal d3 = VisitCheckInController.computeDistanceMeters(v.Id, null, LNG);
        Test.stopTest();
        System.assertEquals(null, d1, 'Null lat/lng -> null distance');
        System.assertEquals(null, d2, 'Null lng -> null distance');
        System.assertEquals(null, d3, 'Null lat -> null distance');
    }

    @IsTest
    static void computeDistanceMeters_returnsNullWhenAccountHasNoCoords() {
        Visit__c v = makeVisit();
        // TestDataFactory.createAccount does not seed BillingLatitude.
        Test.startTest();
        Decimal d = VisitCheckInController.computeDistanceMeters(v.Id, LAT, LNG);
        Test.stopTest();
        System.assertEquals(null, d,
            'Account without BillingLat/Lng must yield null (skip warning)');
    }

    @IsTest
    static void computeDistanceMeters_returnsMetersForKnownCoords() {
        Visit__c v = makeVisit();
        // Seed BillingLatitude/Longitude on the linked Account.
        Account a = [SELECT Id FROM Account WHERE Id = :v.Account__c];
        a.BillingLatitude  = 19.076;
        a.BillingLongitude = 72.877;
        update a;

        Test.startTest();
        // Same point -> ~0 meters
        Decimal sameSpot = VisitCheckInController.computeDistanceMeters(v.Id, 19.076, 72.877);
        // 1 degree of latitude ~= 111,194 m; supply 19.076 + ~0.00449 deg ~= 500 m north
        Decimal halfKm = VisitCheckInController.computeDistanceMeters(v.Id, 19.08049, 72.877);
        // ~1 degree of latitude ~= 111 km
        Decimal oneDegLat = VisitCheckInController.computeDistanceMeters(v.Id, 20.076, 72.877);
        Test.stopTest();

        System.assertNotEquals(null, sameSpot, 'Same-point distance must not be null');
        System.assert(sameSpot <= 1, 'Same-point distance should round to ~0 m, got ' + sameSpot);
        System.assertNotEquals(null, halfKm, '500m fixture must not be null');
        System.assert(halfKm >= 450 && halfKm <= 550,
            '500m fixture should be ~500 m, got ' + halfKm);
        System.assertNotEquals(null, oneDegLat, '1-deg-lat fixture must not be null');
        System.assert(oneDegLat >= 110000 && oneDegLat <= 112000,
            '1 deg latitude should yield ~111 km, got ' + oneDegLat);
    }

    @IsTest
    static void computeDistanceMeters_rejectsNullVisitId() {
        Boolean threw = false;
        try {
            VisitCheckInController.computeDistanceMeters(null, LAT, LNG);
        } catch (AuraHandledException ex) {
            threw = true;
        }
        System.assert(threw, 'Null Visit Id must throw');
    }

    @IsTest
    static void recordCheckOut_rejectsWhenPostCallNotesMissing() {
        Visit__c v = makeVisit();
        VisitCheckInController.recordCheckIn(v.Id, LAT, LNG);
        update new Visit__c(Id=v.Id, Product_Discussed_1__c=getProductId());
        // Post_Call_Notes__c intentionally null
        Boolean threw = false;
        Test.startTest();
        try {
            VisitCheckInController.recordCheckOut(v.Id, LAT, LNG);
        } catch (AuraHandledException ex) {
            threw = true;
        }
        Test.stopTest();
        System.assert(threw, 'Check-out without Post_Call_Notes must throw');
    }
}