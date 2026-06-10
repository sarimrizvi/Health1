/**
 * RepProfileTriggerHandlerTest
 *
 * Tests for the L1_Manager__c auto-populate path on Rep_Profile__c. The
 * handler walks the trigger batch, collects rep user IDs for rows whose
 * L1_Manager__c is blank, queries User.ManagerId, and assigns it. Existing
 * L1_Manager__c values are never overwritten.
 *
 * Introduced by slice S4-LDC-01a.
 */
@IsTest
private class RepProfileTriggerHandlerTest {

    @IsTest
    static void beforeInsert_populatesL1FromUserManager() {
        User manager = TestDataFactory.createUser();
        User rep     = TestDataFactory.createUser(
            new Map<String, Object>{ 'ManagerId' => manager.Id }
        );

        // The User after-save flow LD_RepProfileAutoCreate has already created
        // a Rep_Profile__c for `rep` AND fired the before-insert handler, which
        // set the TriggerContext key 'Rep_Profile__c.BEFORE_INSERT'. Reset the
        // context so our explicit insert below re-enters the handler.
        TriggerContext.reset();

        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = rep.Id);

        Test.startTest();
        insert rp;
        Test.stopTest();

        Rep_Profile__c reloaded = [SELECT Id, L1_Manager__c FROM Rep_Profile__c WHERE Id = :rp.Id];
        System.assertEquals(manager.Id, reloaded.L1_Manager__c,
            'L1_Manager__c must auto-populate from Rep.ManagerId on insert');
    }

    @IsTest
    static void beforeInsert_respectsExistingL1Value() {
        User hrManager   = TestDataFactory.createUser();
        User customL1    = TestDataFactory.createUser();
        User rep         = TestDataFactory.createUser(
            new Map<String, Object>{ 'ManagerId' => hrManager.Id }
        );

        // Reset the trigger guard set by LD_RepProfileAutoCreate's flow-driven
        // Rep_Profile__c insert during the User insert above.
        TriggerContext.reset();

        // Admin supplies a different L1 than HR's assignment — the trigger
        // must not overwrite the explicit value.
        Rep_Profile__c rp = new Rep_Profile__c(
            Rep__c = rep.Id,
            L1_Manager__c = customL1.Id
        );

        Test.startTest();
        insert rp;
        Test.stopTest();

        Rep_Profile__c reloaded = [SELECT Id, L1_Manager__c FROM Rep_Profile__c WHERE Id = :rp.Id];
        System.assertEquals(customL1.Id, reloaded.L1_Manager__c,
            'Explicit L1_Manager__c must survive; trigger only fills blanks');
    }

    @IsTest
    static void beforeInsert_repWithoutManager_leavesBlank() {
        User repWithNoManager = TestDataFactory.createUser();
        // No ManagerId override; default user has no manager.

        // Reset the trigger guard set by LD_RepProfileAutoCreate's flow-driven
        // Rep_Profile__c insert during the User insert above.
        TriggerContext.reset();

        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = repWithNoManager.Id);

        Test.startTest();
        insert rp;
        Test.stopTest();

        Rep_Profile__c reloaded = [SELECT Id, L1_Manager__c FROM Rep_Profile__c WHERE Id = :rp.Id];
        System.assertEquals(null, reloaded.L1_Manager__c,
            'Rep without a User.ManagerId leaves L1_Manager__c blank');
    }

    @IsTest
    static void beforeUpdate_onRepChange_refillsBlankL1() {
        User manager1 = TestDataFactory.createUser();
        User manager2 = TestDataFactory.createUser();
        User rep1     = TestDataFactory.createUser(
            new Map<String, Object>{ 'ManagerId' => manager1.Id }
        );
        User rep2     = TestDataFactory.createUser(
            new Map<String, Object>{ 'ManagerId' => manager2.Id }
        );

        // Reset guard set by LD_RepProfileAutoCreate flow during User inserts.
        TriggerContext.reset();

        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = rep1.Id);
        insert rp;  // fills L1 from manager1

        // Admin manually clears L1 and re-parents to rep2 — trigger should
        // now fill from manager2.
        TriggerContext.reset();
        rp.L1_Manager__c = null;
        rp.Rep__c = rep2.Id;

        Test.startTest();
        update rp;
        Test.stopTest();

        Rep_Profile__c reloaded = [SELECT Id, L1_Manager__c FROM Rep_Profile__c WHERE Id = :rp.Id];
        System.assertEquals(manager2.Id, reloaded.L1_Manager__c,
            'Re-parenting to a different rep must refill L1_Manager__c');
    }

    @IsTest
    static void bulkInsert_usesOneQuery() {
        User manager = TestDataFactory.createUser();
        List<User> reps = TestDataFactory.createUsers(50,
            new Map<String, Object>{ 'ManagerId' => manager.Id }
        );

        // Reset guard set by LD_RepProfileAutoCreate flow during User inserts.
        TriggerContext.reset();

        List<Rep_Profile__c> rps = new List<Rep_Profile__c>();
        for (User u : reps) {
            rps.add(new Rep_Profile__c(Rep__c = u.Id));
        }

        Test.startTest();
        Integer queriesBefore = Limits.getQueries();
        insert rps;
        Integer queriesAfter = Limits.getQueries();
        Test.stopTest();

        // The trigger must issue exactly one SOQL for the User.ManagerId lookup,
        // regardless of batch size. Two or fewer to allow for test SOQL noise.
        System.assert((queriesAfter - queriesBefore) <= 2,
            'Bulk insert must consume at most 2 SOQL queries; consumed '
            + (queriesAfter - queriesBefore));
        Integer populated = [
            SELECT COUNT()
            FROM Rep_Profile__c
            WHERE Id IN :rps AND L1_Manager__c = :manager.Id
        ];
        System.assertEquals(50, populated,
            'All 50 bulk-inserted profiles must have L1_Manager__c populated');
    }
}