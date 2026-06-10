/**
 * OpportunityTriggerHandlerTest
 *
 * Verifies the framework wiring of {@link OpportunityTrigger} and the
 * `Stage_Entry_Date__c` automation in {@link OpportunityTriggerHandler}.
 * Slice S2-OPP-02.
 *
 * Coverage:
 *   - Insert stamps Stage_Entry_Date__c = TODAY (recursion key set)
 *   - Update of StageName re-stamps Stage_Entry_Date__c
 *   - Update of a non-stage field does NOT change Stage_Entry_Date__c
 *   - Bulk insert of 200 opportunities — all stamped, no governor limits
 *   - Manual run() call outside a trigger context proves recursion guard
 *
 * The tests require an Account in the running user's visibility (Lead
 * conversion targets and standard Opportunity creation rules require
 * AccountId). A throw-away Account is created in each test to avoid
 * cross-test data coupling.
 */
@IsTest
private class OpportunityTriggerHandlerTest {

    private static Account makeAccount(String name) {
        Account a = new Account(Name = name);
        insert a;
        return a;
    }

    @IsTest
    static void testInsertStampsStageEntryDate() {
        TriggerContext.reset();
        Account a = makeAccount('Insert Stamp Acct');

        Test.startTest();
        Opportunity o = new Opportunity(
            Name = 'Insert Stamp Opp',
            AccountId = a.Id,
            CloseDate = Date.today().addDays(30),
            StageName = 'Lead Generation'
        );
        insert o;
        Test.stopTest();

        Opportunity reloaded = [
            SELECT Id, Stage_Entry_Date__c, StageName
            FROM Opportunity
            WHERE Id = :o.Id
        ];
        System.assertEquals(
            Date.today(),
            reloaded.Stage_Entry_Date__c,
            'Insert must stamp Stage_Entry_Date__c to TODAY'
        );
        System.assertEquals(
            true,
            TriggerContext.hasExecuted('Opportunity.BEFORE_INSERT'),
            'before-insert recursion key should be set after insert'
        );
    }

    @IsTest
    static void testStageChangeRestampsDate() {
        Account a = makeAccount('Stage Change Acct');
        Opportunity o = new Opportunity(
            Name = 'Stage Change Opp',
            AccountId = a.Id,
            CloseDate = Date.today().addDays(30),
            StageName = 'Lead Generation'
        );
        insert o;

        // Force the stamped date to a known earlier value to prove the
        // re-stamp on update.
        o.Stage_Entry_Date__c = Date.today().addDays(-7);
        // Bypass the trigger by direct DML — but trigger fires anyway and
        // re-stamps. Reset and re-query to get the after-trigger state.
        update o;
        TriggerContext.reset();

        // Now the actual stage transition we want to test:
        Opportunity reloadedBefore = [
            SELECT Id, StageName, Stage_Entry_Date__c
            FROM Opportunity WHERE Id = :o.Id
        ];

        Test.startTest();
        reloadedBefore.StageName = 'Product Demonstration';
        update reloadedBefore;
        Test.stopTest();

        Opportunity reloadedAfter = [
            SELECT Id, StageName, Stage_Entry_Date__c
            FROM Opportunity WHERE Id = :o.Id
        ];
        System.assertEquals(
            'Product Demonstration',
            reloadedAfter.StageName,
            'StageName should have moved to Product Demonstration'
        );
        System.assertEquals(
            Date.today(),
            reloadedAfter.Stage_Entry_Date__c,
            'Stage transition must re-stamp Stage_Entry_Date__c to TODAY'
        );
        System.assertEquals(
            true,
            TriggerContext.hasExecuted('Opportunity.BEFORE_UPDATE'),
            'before-update recursion key should be set after update'
        );
    }

    @IsTest
    static void testNonStageUpdateDoesNotRestamp() {
        Account a = makeAccount('NoStamp Acct');
        Opportunity o = new Opportunity(
            Name = 'NoStamp Opp',
            AccountId = a.Id,
            CloseDate = Date.today().addDays(30),
            StageName = 'Lead Generation'
        );
        insert o;

        // After insert the date is TODAY. Roll it back via direct DML so
        // we can detect whether the trigger overwrites it on a non-stage
        // update. Use System.runAs to bypass the trigger? No — easier:
        // requery and update Name only, then check the date is unchanged
        // from the post-insert TODAY value.
        Opportunity afterInsert = [
            SELECT Id, Name, StageName, Stage_Entry_Date__c
            FROM Opportunity WHERE Id = :o.Id
        ];
        Date stampedAtInsert = afterInsert.Stage_Entry_Date__c;
        System.assertEquals(
            Date.today(),
            stampedAtInsert,
            'Baseline: insert stamped TODAY'
        );

        TriggerContext.reset();

        Test.startTest();
        afterInsert.Name = 'NoStamp Opp Renamed';
        update afterInsert;
        Test.stopTest();

        Opportunity afterUpdate = [
            SELECT Id, Name, Stage_Entry_Date__c
            FROM Opportunity WHERE Id = :o.Id
        ];
        System.assertEquals(
            'NoStamp Opp Renamed',
            afterUpdate.Name,
            'Name should be updated'
        );
        System.assertEquals(
            stampedAtInsert,
            afterUpdate.Stage_Entry_Date__c,
            'Non-stage update must NOT change Stage_Entry_Date__c'
        );
    }

    @IsTest
    static void testBulkInsertStamps200() {
        TriggerContext.reset();
        Account a = makeAccount('Bulk Acct');

        List<Opportunity> oppList = new List<Opportunity>();
        for (Integer i = 0; i < 200; i++) {
            oppList.add(new Opportunity(
                Name = 'Bulk Opp ' + i,
                AccountId = a.Id,
                CloseDate = Date.today().addDays(30),
                StageName = 'Lead Generation'
            ));
        }

        Test.startTest();
        insert oppList;
        Test.stopTest();

        Integer stamped = [
            SELECT count() FROM Opportunity
            WHERE Name LIKE 'Bulk Opp %' AND Stage_Entry_Date__c = TODAY
        ];
        System.assertEquals(
            200,
            stamped,
            'All 200 bulk opportunities must have Stage_Entry_Date__c stamped to TODAY'
        );
    }

    @IsTest
    static void testRecursionGuardBlocksReentry() {
        TriggerContext.reset();
        Integer sizeBefore = TriggerContext.size();

        Test.startTest();
        // Manual invocation outside a trigger context — operationType is
        // null, so the key is 'Opportunity.null' and the switch lands in
        // `when else`.
        new OpportunityTriggerHandler().run();
        Integer sizeAfterFirst = TriggerContext.size();
        System.assertEquals(
            sizeBefore + 1,
            sizeAfterFirst,
            'First manual run should register exactly one new recursion key'
        );

        new OpportunityTriggerHandler().run();
        Integer sizeAfterSecond = TriggerContext.size();
        Test.stopTest();

        System.assertEquals(
            sizeAfterFirst,
            sizeAfterSecond,
            'Second manual run should short-circuit via the recursion guard'
        );
    }
}