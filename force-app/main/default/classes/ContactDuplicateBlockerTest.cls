@isTest
private class ContactDuplicateBlockerTest {

    private static Account createAccount() {
        Account a = new Account(Name = 'Dup Test Hospital');
        insert a;
        return a;
    }

    private static Contact makeContact(String last, String email, String mobile, Id accId) {
        return new Contact(
            LastName = last, Email = email, MobilePhone = mobile, AccountId = accId,
            Contact_Type__c = 'Doctor', Department__c = 'Medical'
        );
    }

    @isTest static void blocks_same_lastname_email_when_mobile_differs() {
        Account a = createAccount();
        insert makeContact('Sharma', 'rs@example.com', '9999999991', a.Id);
        TriggerContext.reset();

        Contact dup = makeContact('Sharma', 'rs@example.com', '9999999992', a.Id);
        try {
            insert dup;
            System.assert(false, 'Insert should have been blocked');
        } catch (DmlException e) {
            System.assert(e.getMessage().contains('Last Name and Email'), e.getMessage());
        }
    }

    @isTest static void blocks_same_lastname_mobile_when_email_differs() {
        Account a = createAccount();
        insert makeContact('Patel', 'p1@example.com', '9888888881', a.Id);
        TriggerContext.reset();

        Contact dup = makeContact('Patel', 'p2@example.com', '9888888881', a.Id);
        try {
            insert dup;
            System.assert(false, 'Insert should have been blocked');
        } catch (DmlException e) {
            System.assert(e.getMessage().contains('Last Name and Mobile Phone'), e.getMessage());
        }
    }

    @isTest static void allows_different_lastname_even_if_email_and_mobile_identical() {
        Account a = createAccount();
        insert makeContact('Singh', 'shared@example.com', '9777777771', a.Id);
        TriggerContext.reset();

        Contact distinct = makeContact('Kumar', 'shared@example.com', '9777777771', a.Id);
        Test.startTest();
        insert distinct;
        Test.stopTest();
        System.assertNotEquals(null, distinct.Id);
    }

    @isTest static void blocks_triple_match_lastname_email_mobile() {
        // QA Tracker Contact #7 (FP6E): exact (LastName, Email, MobilePhone) triple
        // match against a single existing Contact should be blocked with the
        // dedicated triple-match message.
        Account a = createAccount();
        insert makeContact('Verma', 'tv@example.com', '9444444441', a.Id);
        TriggerContext.reset();

        Contact dup = makeContact('Verma', 'tv@example.com', '9444444441', a.Id);
        try {
            insert dup;
            System.assert(false, 'Insert should have been blocked');
        } catch (DmlException e) {
            System.assert(
                e.getMessage().contains('Last Name, Email AND Mobile Phone'),
                'Should surface the triple-match message. Actual: ' + e.getMessage()
            );
        }
    }

    @isTest static void allows_self_update_with_unchanged_identifiers() {
        Account a = createAccount();
        Contact c = makeContact('Mehta', 'm@example.com', '9555555551', a.Id);
        insert c;
        TriggerContext.reset();

        c.Seniority_Level__c = 'Mid';
        Test.startTest();
        update c;
        Test.stopTest();
    }
}