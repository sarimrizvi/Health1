/**
 * VisitTriggerHandlerTest
 *
 * Integration-style tests covering BEFORE_INSERT geo population +
 * BEFORE_UPDATE conditional recompute + bulk safety. AFTER_INSERT seeder
 * behaviour is exercised by {@link VisitParticipantEcosystemTest}.
 */
@IsTest
private class VisitTriggerHandlerTest {

    private static final Decimal HOSPITAL_LAT = 12.9716;
    private static final Decimal HOSPITAL_LNG = 77.5946;

    @IsTest
    static void beforeInsert_populatesDistance() {
        Account hospital = buildHospitalWithGeo();
        insert hospital;

        Visit__c v = new Visit__c(
            Account__c = hospital.Id,
            Visit_Status__c = 'Planned'
        );
        v.Geo_Location__Latitude__s  = HOSPITAL_LAT + 0.001;
        v.Geo_Location__Longitude__s = HOSPITAL_LNG;

        Test.startTest();
        insert v;
        Test.stopTest();

        Visit__c reloaded = [SELECT Id, Distance_From_Hospital__c FROM Visit__c WHERE Id = :v.Id];
        System.assertNotEquals(null, reloaded.Distance_From_Hospital__c,
            'Distance must be populated on before-insert');
        System.assert(reloaded.Distance_From_Hospital__c > 90
            && reloaded.Distance_From_Hospital__c < 140,
            'Distance should be ~111m for a 0.001° latitude offset, got '
            + reloaded.Distance_From_Hospital__c);
    }

    @IsTest
    static void beforeUpdate_recomputesOnlyWhenGeoChanges() {
        Account hospital = buildHospitalWithGeo();
        insert hospital;

        Visit__c v = new Visit__c(
            Account__c = hospital.Id,
            Visit_Status__c = 'Planned'
        );
        v.Geo_Location__Latitude__s  = HOSPITAL_LAT;
        v.Geo_Location__Longitude__s = HOSPITAL_LNG;
        insert v;

        Visit__c afterInsert = [SELECT Id, Distance_From_Hospital__c FROM Visit__c WHERE Id = :v.Id];
        Decimal insertDistance = afterInsert.Distance_From_Hospital__c;

        TriggerContext.reset();
        v.Post_Call_Notes__c = 'Unrelated edit';
        update v;
        Visit__c afterUnrelatedEdit = [SELECT Id, Distance_From_Hospital__c FROM Visit__c WHERE Id = :v.Id];
        System.assertEquals(insertDistance, afterUnrelatedEdit.Distance_From_Hospital__c,
            'Distance must not change when neither Geo_Location nor Account changes');

        TriggerContext.reset();
        Test.startTest();
        v.Geo_Location__Latitude__s = HOSPITAL_LAT + 0.005;
        update v;
        Test.stopTest();

        Visit__c afterGeoChange = [SELECT Id, Distance_From_Hospital__c FROM Visit__c WHERE Id = :v.Id];
        System.assert(afterGeoChange.Distance_From_Hospital__c > 500,
            'Moving check-in 0.005° north (~556m) must push distance above 500m, got '
            + afterGeoChange.Distance_From_Hospital__c);
    }

    @IsTest
    static void bulkInsert_respectsGovernorLimits() {
        Account hospital = buildHospitalWithGeo();
        insert hospital;

        List<Visit__c> visits = new List<Visit__c>();
        for (Integer i = 0; i < 200; i++) {
            Visit__c v = new Visit__c(
                Account__c = hospital.Id,
                Visit_Status__c = 'Planned'
            );
            v.Geo_Location__Latitude__s  = HOSPITAL_LAT + 0.001;
            v.Geo_Location__Longitude__s = HOSPITAL_LNG;
            visits.add(v);
        }

        Test.startTest();
        Integer queriesBefore = Limits.getQueries();
        insert visits;
        Integer queriesAfter = Limits.getQueries();
        Test.stopTest();

        // After-insert phase now includes: seeder (User lookup + existing-VP
        // dedupe), VP trigger fan-out (Visit__Share lookup, owner lookup,
        // calendar sync x2). All bulkified — constant ceiling regardless of
        // batch size. Keep generous headroom for future bounded slices.
        Integer queriesUsed = queriesAfter - queriesBefore;
        System.assert(queriesUsed <= 30,
            'Bulk insert of 200 visits must consume a bulk-safe fixed number of SOQLs (<=30); consumed '
            + queriesUsed);
        Integer populated = [
            SELECT COUNT()
            FROM Visit__c
            WHERE Id IN :visits AND Distance_From_Hospital__c != null
        ];
        System.assertEquals(200, populated,
            'All 200 bulk-inserted visits must have Distance_From_Hospital__c populated');
    }

    @IsTest
    static void recursionGuard_preventsDoubleDispatch() {
        TriggerContext.reset();
        Integer keysBefore = TriggerContext.size();

        Test.startTest();
        new VisitTriggerHandler().run();
        new VisitTriggerHandler().run();
        Test.stopTest();

        Integer keysAfter = TriggerContext.size();
        System.assertEquals(keysBefore + 1, keysAfter,
            'Recursion guard should register exactly one key for the null-phase invocation');
    }

    private static Account buildHospitalWithGeo() {
        return new Account(
            Name = 'Fixture Hospital',
            BillingLatitude  = HOSPITAL_LAT,
            BillingLongitude = HOSPITAL_LNG
        );
    }
}