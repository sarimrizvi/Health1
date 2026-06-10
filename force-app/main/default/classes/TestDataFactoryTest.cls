/**
 * TestDataFactoryTest
 *
 * Self-test class for TestDataFactory. Validates all public creation methods,
 * override application, bulk safety, and profile-lookup caching.
 *
 * Coverage target: 100% of TestDataFactory.
 * SeeAllData is intentionally false — all test data is self-contained.
 */
@isTest
private class TestDataFactoryTest {

    // -------------------------------------------------------------------------
    // User tests
    // -------------------------------------------------------------------------

    @isTest
    static void testCreateUserSingle() {
        Test.startTest();
        User u = TestDataFactory.createUser();
        Test.stopTest();

        System.assertNotEquals(null, u.Id,        'User Id must not be null after insert');
        System.assertEquals('Healthium Test',     u.LastName,  'Default LastName should match');
        System.assertEquals('test@healthium.invalid', u.Email, 'Default Email should match');
        System.assertNotEquals(null, u.Username,  'Username must be populated');
        System.assert(u.Username.endsWith('@healthium.invalid.com'),
            'Username should end with @healthium.invalid.com — got: ' + u.Username);
    }

    @isTest
    static void testCreateUserBulk200() {
        Test.startTest();
        List<User> users = TestDataFactory.createUsers(200);
        Test.stopTest();

        System.assertEquals(200, users.size(), 'Should return 200 User records');

        Set<String> usernames = new Set<String>();
        for (User u : users) {
            System.assertNotEquals(null, u.Id, 'Every user Id must not be null');
            usernames.add(u.Username);
        }
        System.assertEquals(200, usernames.size(),
            'All 200 usernames must be distinct; duplicates detected');
    }

    @isTest
    static void testCreateUserOverrides() {
        Map<String, Object> overrides = new Map<String, Object>{
            'LastName' => 'Override Last',
            'Email'    => 'override@healthium.invalid'
        };

        Test.startTest();
        User u = TestDataFactory.createUser(overrides);
        Test.stopTest();

        System.assertEquals('Override Last',            u.LastName, 'LastName override should be applied');
        System.assertEquals('override@healthium.invalid', u.Email,  'Email override should be applied');
        System.assertNotEquals(null, u.Id, 'User Id must not be null after insert');
    }

    // -------------------------------------------------------------------------
    // Account tests
    // -------------------------------------------------------------------------

    @isTest
    static void testCreateAccountSingle() {
        Test.startTest();
        Account a = TestDataFactory.createAccount();
        Test.stopTest();

        System.assertNotEquals(null, a.Id,   'Account Id must not be null after insert');
        System.assertEquals('Healthium Test Account', a.Name, 'Default Name should match');
    }

    @isTest
    static void testCreateAccountBulk200() {
        Test.startTest();
        List<Account> accounts = TestDataFactory.createAccounts(200);
        Test.stopTest();

        System.assertEquals(200, accounts.size(), 'Should return 200 Account records');
        for (Account a : accounts) {
            System.assertNotEquals(null, a.Id, 'Every Account Id must not be null');
        }
    }

    @isTest
    static void testCreateAccountOverrides() {
        Map<String, Object> overrides = new Map<String, Object>{
            'Name'        => 'Custom Account Name',
            'BillingCity' => 'Mumbai'
        };

        Test.startTest();
        Account a = TestDataFactory.createAccount(overrides);
        Test.stopTest();

        System.assertEquals('Custom Account Name', a.Name,        'Name override should be applied');
        // BillingCity is applied but not re-queried in the return; verify record was inserted.
        System.assertNotEquals(null, a.Id, 'Account Id must not be null after insert');
    }

    // -------------------------------------------------------------------------
    // Contact tests
    // -------------------------------------------------------------------------

    @isTest
    static void testCreateContactSingle() {
        Integer accountsBefore = [SELECT COUNT() FROM Account];

        Test.startTest();
        Contact c = TestDataFactory.createContact();
        Test.stopTest();

        System.assertNotEquals(null, c.Id,        'Contact Id must not be null after insert');
        System.assertNotEquals(null, c.AccountId, 'Contact AccountId must be populated after auto-create');
        System.assertEquals('Healthium Test Contact', c.LastName, 'Default LastName should match');

        Integer accountsAfter = [SELECT COUNT() FROM Account];
        System.assertEquals(accountsBefore + 1, accountsAfter,
            'Exactly one Account should have been auto-created');
    }

    @isTest
    static void testCreateContactWithExistingAccount() {
        Account existingAccount = TestDataFactory.createAccount();
        Integer accountCountAfterSetup = [SELECT COUNT() FROM Account];

        Test.startTest();
        Contact c = TestDataFactory.createContact(
            new Map<String, Object>{ 'AccountId' => existingAccount.Id }
        );
        Test.stopTest();

        System.assertEquals(existingAccount.Id, c.AccountId,
            'Contact should be linked to the supplied existing Account, not an auto-created one');
        System.assertNotEquals(null, c.Id, 'Contact Id must not be null after insert');

        Integer accountCountAfterContact = [SELECT COUNT() FROM Account];
        System.assertEquals(accountCountAfterSetup, accountCountAfterContact,
            'No extra Account should have been created when AccountId was supplied in overrides');
    }

    @isTest
    static void testCreateContactBulk() {
        Test.startTest();
        List<Contact> contacts = TestDataFactory.createContacts(50);
        Test.stopTest();

        System.assertEquals(50, contacts.size(), 'Should return 50 Contact records');
        Id sharedAccountId = contacts[0].AccountId;
        System.assertNotEquals(null, sharedAccountId, 'Contacts must have an AccountId');

        for (Contact c : contacts) {
            System.assertNotEquals(null, c.Id, 'Every Contact Id must not be null');
            System.assertEquals(sharedAccountId, c.AccountId,
                'All bulk contacts should share the same auto-created Account');
        }
    }

    // -------------------------------------------------------------------------
    // Profile lookup caching test
    // -------------------------------------------------------------------------

    @isTest
    static void testProfileLookupCaching() {
        // Force the cache to be cold (static state is reset per test method).
        Integer queriesBefore = Limits.getQueries();

        Test.startTest();
        TestDataFactory.createUser();
        Integer queriesAfterFirst = Limits.getQueries();

        TestDataFactory.createUser();
        Integer queriesAfterSecond = Limits.getQueries();
        Test.stopTest();

        // The profile SOQL should have fired at most once across both calls.
        // queriesAfterFirst - queriesBefore gives queries consumed by first createUser.
        // queriesAfterSecond - queriesAfterFirst gives queries by second createUser.
        // If caching works the second call adds 0 SOQL for the profile.
        Integer firstCallQueries  = queriesAfterFirst  - queriesBefore;
        Integer secondCallQueries = queriesAfterSecond - queriesAfterFirst;

        System.assert(firstCallQueries >= 1,
            'First createUser must issue at least one SOQL (profile lookup)');
        System.assert(secondCallQueries < firstCallQueries,
            'Second createUser should issue fewer SOQL than the first because profile is cached — '
            + 'firstCallQueries=' + firstCallQueries
            + ', secondCallQueries=' + secondCallQueries);
    }
}