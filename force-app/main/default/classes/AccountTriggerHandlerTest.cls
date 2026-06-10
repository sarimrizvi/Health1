/**
 * AccountTriggerHandlerTest
 *
 * Verifies the framework wiring of {@link AccountTrigger} and
 * {@link AccountTriggerHandler} introduced by slice S1-AML-05, with focused
 * coverage on the cycle-detection logic for the custom self-lookup
 * `Chain_Account_Parent__c` (the gap carried forward from S1-AML-02
 * OQ-AML-H03).
 *
 * Scope:
 *   - Recursion guard sets `Account.<phase>` keys on insert and update
 *   - Bulk insert of 200 Accounts succeeds with the framework active
 *   - Self-reference on `Chain_Account_Parent__c` is blocked at update time
 *   - A two-record cycle (A -> B then B -> A) is blocked at update time
 *   - A deep, valid linear chain (A <- B <- C <- D) saves successfully
 *   - Manually invoking {@code run()} twice outside a trigger context proves
 *     the recursion guard short-circuits re-entry
 */
@IsTest
private class AccountTriggerHandlerTest {

    @IsTest
    static void testInsertSetsRecursionGuard() {
        TriggerContext.reset();

        Test.startTest();
        insert new Account(Name = 'Recurse Insert');
        Test.stopTest();

        System.assertEquals(
            true,
            TriggerContext.hasExecuted('Account.BEFORE_INSERT'),
            'before-insert key should be set after Account insert'
        );
        System.assertEquals(
            true,
            TriggerContext.hasExecuted('Account.AFTER_INSERT'),
            'after-insert key should be set after Account insert'
        );
    }

    @IsTest
    static void testUpdateSetsRecursionGuard() {
        TriggerContext.reset();

        Account a = new Account(Name = 'Recurse Update');
        insert a;

        TriggerContext.reset();

        Test.startTest();
        a.Name = 'Recurse Update Changed';
        update a;
        Test.stopTest();

        System.assertEquals(
            true,
            TriggerContext.hasExecuted('Account.BEFORE_UPDATE'),
            'before-update key should be set after Account update'
        );
        System.assertEquals(
            true,
            TriggerContext.hasExecuted('Account.AFTER_UPDATE'),
            'after-update key should be set after Account update'
        );
    }

    @IsTest
    static void testBulkInsertNoExceptions() {
        TriggerContext.reset();

        List<Account> accts = new List<Account>();
        for (Integer i = 0; i < 200; i++) {
            accts.add(new Account(Name = 'Bulk Acct ' + i));
        }

        Test.startTest();
        insert accts;
        Test.stopTest();

        Integer persisted = [SELECT count() FROM Account WHERE Name LIKE 'Bulk Acct %'];
        System.assertEquals(
            200,
            persisted,
            'Bulk insert of 200 Accounts should succeed with the framework-only handler active'
        );
    }

    @IsTest
    static void testSelfReferenceBlocked() {
        TriggerContext.reset();

        Account a = new Account(Name = 'Self Ref Candidate');
        insert a;

        TriggerContext.reset();

        Test.startTest();
        a.Chain_Account_Parent__c = a.Id;
        DmlException caught = null;
        try {
            update a;
        } catch (DmlException ex) {
            caught = ex;
        }
        Test.stopTest();

        System.assertNotEquals(
            null,
            caught,
            'Self-reference on Chain_Account_Parent__c must raise a DmlException'
        );
        // Salesforce's platform-level CIRCULAR_DEPENDENCY check on the self-lookup
        // fires before our custom handler can run. Either error message is an
        // acceptable proof that the self-reference was blocked.
        String msg = caught.getMessage();
        System.assert(
            msg.contains('cannot be its own Chain Account Parent')
                || msg.contains('CIRCULAR_DEPENDENCY')
                || msg.contains('Hierarchy Constraint'),
            'Error message should explain a self-reference / circular dependency. Actual: ' + msg
        );
    }

    @IsTest
    static void testTwoRecordCycleBlocked() {
        TriggerContext.reset();

        Account a = new Account(Name = 'Cycle A');
        Account b = new Account(Name = 'Cycle B');
        insert new List<Account>{ a, b };

        // Wire B -> A first (legal: a is leaf, b is child of a)
        b.Chain_Account_Parent__c = a.Id;
        update b;

        TriggerContext.reset();

        // Now try to wire A -> B; this would create A -> B -> A
        Test.startTest();
        a.Chain_Account_Parent__c = b.Id;
        DmlException caught = null;
        try {
            update a;
        } catch (DmlException ex) {
            caught = ex;
        }
        Test.stopTest();

        System.assertNotEquals(
            null,
            caught,
            'A two-record cycle (A -> B -> A) must raise a DmlException'
        );
        System.assert(
            caught.getMessage().contains('cycle in the chain hierarchy'),
            'Error message should explain the cycle. Actual: ' + caught.getMessage()
        );
    }

    @IsTest
    static void testDeepLinearChainAllowed() {
        TriggerContext.reset();

        // Build a 4-level linear chain: D -> C -> B -> A (A is the root)
        Account a = new Account(Name = 'Chain Root A');
        insert a;
        Account b = new Account(Name = 'Chain B', Chain_Account_Parent__c = a.Id);
        insert b;
        Account c = new Account(Name = 'Chain C', Chain_Account_Parent__c = b.Id);
        insert c;

        TriggerContext.reset();

        Test.startTest();
        Account d = new Account(Name = 'Chain D', Chain_Account_Parent__c = c.Id);
        insert d;
        Test.stopTest();

        Account verify = [
            SELECT Id, Chain_Account_Parent__c
            FROM Account
            WHERE Id = :d.Id
        ];
        System.assertEquals(
            c.Id,
            verify.Chain_Account_Parent__c,
            'A 4-level linear chain must persist without cycle-detection false-positives'
        );
    }

    @IsTest
    static void testRecursionGuardBlocksReentry() {
        TriggerContext.reset();

        Integer sizeBefore = TriggerContext.size();

        Test.startTest();
        // Manual invocation outside a trigger context — operationType is null,
        // so the key is 'Account.null' and the switch lands in `when else`.
        new AccountTriggerHandler().run();
        Integer sizeAfterFirst = TriggerContext.size();
        System.assertEquals(
            sizeBefore + 1,
            sizeAfterFirst,
            'First manual run should register exactly one new recursion key'
        );

        new AccountTriggerHandler().run();
        Integer sizeAfterSecond = TriggerContext.size();
        Test.stopTest();

        System.assertEquals(
            sizeAfterFirst,
            sizeAfterSecond,
            'Second manual run should short-circuit via the recursion guard and add no new keys'
        );
    }
}