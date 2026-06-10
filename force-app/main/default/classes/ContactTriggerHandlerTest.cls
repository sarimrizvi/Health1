/**
 * ContactTriggerHandlerTest
 *
 * Verifies the framework wiring of {@link ContactTrigger} and
 * {@link ContactTriggerHandler} introduced by slice S1-CDM-03.
 *
 * Scope of this test class is deliberately narrow — it exercises only the
 * trigger/handler scaffolding:
 *   - the operation-phase recursion key is written to {@link TriggerContext}
 *     on both insert and update paths
 *   - bulk insert of 200 Contacts does not raise exceptions or hit governor
 *     limits (proves the handler is bulk-safe even though all phase stubs
 *     are no-ops today)
 *   - invoking {@code new ContactTriggerHandler().run()} twice outside of a
 *     trigger context (where {@code Trigger.operationType} is null and the
 *     recursion key collapses to {@code 'Contact.null'}) proves the guard
 *     short-circuits re-entry
 *
 * Primary-contact enforcement is declarative (flow
 * {@code AccountContactRelation_Enforce_Primary}) and is covered by
 * {@link AccountContactRelationPrimaryFlowTest}, not here.
 *
 * Fixture rule: Contacts are created WITHOUT an {@code AccountId} so that
 * Salesforce does not auto-create a direct AccountContactRelation row that
 * would pollute counts and assertions.
 */
@IsTest
private class ContactTriggerHandlerTest {

    private static Id getAccountId() {
        Account a = new Account(Name = 'CTH Test Hospital');
        insert a;
        return a.Id;
    }

    @IsTest
    static void testInsertSetsRecursionGuard() {
        TriggerContext.reset();
        Id acc = getAccountId();

        Test.startTest();
        insert new Contact(
            LastName = 'Recurse Insert', Email = 'recurse-insert@test.invalid',
            AccountId = acc, Contact_Type__c = 'Doctor', Department__c = 'Medical'
        );
        Test.stopTest();

        System.assertEquals(
            true,
            TriggerContext.hasExecuted('Contact.BEFORE_INSERT'),
            'before-insert key should be set after Contact insert'
        );
        System.assertEquals(
            true,
            TriggerContext.hasExecuted('Contact.AFTER_INSERT'),
            'after-insert key should be set after Contact insert'
        );
    }

    @IsTest
    static void testUpdateSetsRecursionGuard() {
        TriggerContext.reset();
        Id acc = getAccountId();

        Contact c = new Contact(
            LastName = 'Recurse Update', Email = 'recurse-update@test.invalid',
            AccountId = acc, Contact_Type__c = 'Doctor', Department__c = 'Medical'
        );
        insert c;

        // Clear the insert-phase keys so only the update phase keys remain
        // after the assertion block below.
        TriggerContext.reset();

        Test.startTest();
        c.LastName = 'Recurse Update Changed';
        update c;
        Test.stopTest();

        System.assertEquals(
            true,
            TriggerContext.hasExecuted('Contact.BEFORE_UPDATE'),
            'before-update key should be set after Contact update'
        );
        System.assertEquals(
            true,
            TriggerContext.hasExecuted('Contact.AFTER_UPDATE'),
            'after-update key should be set after Contact update'
        );
    }

    @IsTest
    static void testBulkInsertNoExceptions() {
        TriggerContext.reset();
        Id acc = getAccountId();

        List<Contact> cts = new List<Contact>();
        for (Integer i = 0; i < 200; i++) {
            cts.add(new Contact(
                LastName = 'Bulk ' + i, Email = 'bulk-' + i + '@test.invalid',
                AccountId = acc, Contact_Type__c = 'Doctor', Department__c = 'Medical'
            ));
        }

        Test.startTest();
        insert cts;
        Test.stopTest();

        Integer persisted = [SELECT count() FROM Contact WHERE LastName LIKE 'Bulk %'];
        System.assertEquals(
            200,
            persisted,
            'Bulk insert of 200 Contacts should succeed with the framework-only handler active'
        );
    }

    @IsTest
    static void testRecursionGuardBlocksReentry() {
        TriggerContext.reset();

        Integer sizeBefore = TriggerContext.size();

        Test.startTest();
        // Invoke outside a trigger context — Trigger.operationType is null,
        // so the switch lands in the `when else` branch and the recursion key
        // becomes 'Contact.null'. The handler still writes the key to
        // TriggerContext, which is what we assert on.
        new ContactTriggerHandler().run();
        Integer sizeAfterFirst = TriggerContext.size();
        System.assertEquals(
            sizeBefore + 1,
            sizeAfterFirst,
            'First manual run should register exactly one new recursion key'
        );

        new ContactTriggerHandler().run();
        Integer sizeAfterSecond = TriggerContext.size();
        Test.stopTest();

        System.assertEquals(
            sizeAfterFirst,
            sizeAfterSecond,
            'Second manual run should short-circuit via the recursion guard and add no new keys'
        );
    }
}