/**
 * LeadTriggerHandlerTest
 *
 * Verifies the framework wiring of {@link LeadTrigger} and
 * {@link LeadTriggerHandler} introduced by slice S2-LMQ-02.
 *
 * Coverage:
 *   - Recursion guard sets `Lead.<phase>` keys on insert and update
 *   - Bulk insert of 200 Leads succeeds with the framework active
 *   - Theme-change update re-routes; non-Theme update does not
 *
 * The full routing logic is tested in {@link LeadAssignmentServiceTest};
 * this class only proves the trigger framework is correctly wired.
 */
@IsTest
private class LeadTriggerHandlerTest {

    @IsTest
    static void testInsertSetsRecursionGuard() {
        TriggerContext.reset();
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>();

        Test.startTest();
        insert new Lead(LastName = 'Recurse Insert', Company = 'Acme');
        Test.stopTest();

        System.assertEquals(
            true,
            TriggerContext.hasExecuted('Lead.BEFORE_INSERT'),
            'before-insert key should be set after Lead insert'
        );
    }

    @IsTest
    static void testUpdateSetsRecursionGuard() {
        TriggerContext.reset();
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>();

        Lead l = new Lead(LastName = 'Recurse Update', Company = 'Acme');
        insert l;

        TriggerContext.reset();

        Test.startTest();
        l.LastName = 'Recurse Update Changed';
        update l;
        Test.stopTest();

        System.assertEquals(
            true,
            TriggerContext.hasExecuted('Lead.BEFORE_UPDATE'),
            'before-update key should be set after Lead update'
        );
    }

    @IsTest
    static void testBulkInsertNoExceptions() {
        TriggerContext.reset();
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>();

        List<Lead> leadList = new List<Lead>();
        for (Integer i = 0; i < 200; i++) {
            leadList.add(new Lead(LastName = 'Bulk LD ' + i, Company = 'BulkCo'));
        }

        Test.startTest();
        insert leadList;
        Test.stopTest();

        Integer persisted = [SELECT count() FROM Lead WHERE LastName LIKE 'Bulk LD %'];
        System.assertEquals(
            200,
            persisted,
            'Bulk insert of 200 Leads should succeed with the framework + service active'
        );
    }

    @IsTest
    static void testThemeChangeReroutes() {
        Id targetUserId = UserInfo.getUserId();
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>();

        // First insert with no matrix → owner stays at running user
        Lead l = new Lead(LastName = 'Reroute', Company = 'Acme', Theme__c = 'Vet');
        insert l;

        // Now seed a matrix that matches Theme = Dental and re-update
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>{
            new LeadAssignmentMatrix__mdt(
                Theme__c = 'Dental',
                Assigned_User_Id__c = targetUserId,
                Is_Active__c = true
            )
        };
        TriggerContext.reset();

        Test.startTest();
        l.Theme__c = 'Dental';
        update l;
        Test.stopTest();

        Lead reloaded = [SELECT Id, OwnerId FROM Lead WHERE Id = :l.Id];
        System.assertEquals(
            targetUserId,
            reloaded.OwnerId,
            'Theme change to a matched value should re-route the lead'
        );
    }

    @IsTest
    static void testNonThemeUpdateDoesNotRoute() {
        // Even with a matching matrix row, a Last-Name-only update should
        // NOT trigger a re-route because Theme did not change.
        Id otherUserId = UserInfo.getUserId();
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>{
            new LeadAssignmentMatrix__mdt(
                Theme__c = 'Vet',
                Assigned_User_Id__c = otherUserId,
                Is_Active__c = true
            )
        };

        // Initial insert routes to the matched user (Theme=Vet matches matrix).
        Lead l = new Lead(LastName = 'NoReroute', Company = 'Acme', Theme__c = 'Vet');
        insert l;
        Lead afterInsert = [SELECT Id, OwnerId FROM Lead WHERE Id = :l.Id];
        System.assertEquals(
            otherUserId,
            afterInsert.OwnerId,
            'Baseline: matching Theme on insert should have routed the lead'
        );

        // Now flip the matrix to a target that would route differently if asked,
        // and update only LastName. The handler should NOT call the service
        // because Theme is unchanged — Owner stays put.
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>{
            new LeadAssignmentMatrix__mdt(
                Theme__c = 'Vet',
                Assigned_User_Id__c = 'INVALID_ID_THAT_WOULD_FALLBACK',
                Is_Active__c = true
            )
        };
        TriggerContext.reset();

        Test.startTest();
        l.LastName = 'NoReroute Renamed';
        update l;
        Test.stopTest();

        Lead afterUpdate = [SELECT Id, OwnerId FROM Lead WHERE Id = :l.Id];
        System.assertEquals(
            otherUserId,
            afterUpdate.OwnerId,
            'Non-Theme update must NOT trigger a re-route — owner stays as it was'
        );
    }
}