/**
 * TestDataFactory
 *
 * Canonical test data factory for the Healthium Salesforce implementation.
 * Provides bulkified, override-friendly creation methods for User, Account,
 * and Contact SObjects. Use this class in all @isTest contexts instead of
 * creating records inline.
 *
 * DOCUMENTED RISKS / ASSUMPTIONS
 * --------------------------------
 * 1. Profile name assumption: getStandardUserProfileId() queries for the profile
 *    named 'Standard User'. If the org renames or replaces this profile, the
 *    query will throw a QueryException. Update the constant STANDARD_USER_PROFILE
 *    to match the org's actual profile name.
 *
 * 2. Contact auto-Account insertion: createContact() and createContacts() will
 *    insert a new Account record automatically when no AccountId override is
 *    supplied. Each call to the single-record variant inserts exactly one extra
 *    Account; bulk variants insert exactly one shared Account. Callers that need
 *    a specific Account must supply it via the overrides map.
 *
 * 3. Hex username counter instead of base-36: Apex's Long class does not expose
 *    a native base-36 conversion. uniqueUsername() therefore uses
 *    Long.toHexString(System.now().getTime()) for the timestamp segment. This is
 *    combined with a static counter to guarantee collision-free usernames within
 *    a single transaction. Usernames follow the format:
 *    <prefix>.<hex-timestamp>.<hex-counter>@healthium.invalid.com
 *
 * USAGE EXAMPLE
 * ----------------
 *   // Single user with defaults
 *   User u = TestDataFactory.createUser();
 *
 *   // Bulk accounts with an override
 *   List<Account> accs = TestDataFactory.createAccounts(50,
 *       new Map<String, Object>{ 'BillingCity' => 'Mumbai' });
 *
 *   // Contact using an existing account
 *   Account a = TestDataFactory.createAccount();
 *   Contact c = TestDataFactory.createContact(
 *       new Map<String, Object>{ 'AccountId' => a.Id });
 */
public with sharing class TestDataFactory {

    // -------------------------------------------------------------------------
    // Private constants and cache fields
    // -------------------------------------------------------------------------

    /** Profile name assumed to exist in every target org. See risk note #1. */
    private static final String STANDARD_USER_PROFILE = 'Standard User';

    /** Cached profile Id — populated on the first call; one SOQL per transaction. */
    private static Id cachedProfileId;

    /** Monotonically increasing counter used by uniqueUsername(). */
    private static Integer usernameCounter = 0;

    // -------------------------------------------------------------------------
    // User factory methods
    // -------------------------------------------------------------------------

    /**
     * Creates and inserts a single User record with default field values.
     * @return Inserted User record.
     */
    public static User createUser() {
        return createUser(null);
    }

    /**
     * Creates and inserts a single User record, applying the supplied overrides
     * after defaults are set.
     * @param overrides  Map of field API name to value; may be null.
     * @return Inserted User record.
     */
    public static User createUser(Map<String, Object> overrides) {
        List<User> users = buildUsers(1, overrides);
        insert users;
        return users[0];
    }

    /**
     * Creates and inserts count User records with default field values.
     * @param count  Number of records to create.
     * @return List of inserted User records.
     */
    public static List<User> createUsers(Integer count) {
        return createUsers(count, null);
    }

    /**
     * Creates and inserts count User records, applying the same overrides map
     * to every record.
     * @param count     Number of records to create.
     * @param overrides Map of field API name to value; may be null.
     * @return List of inserted User records.
     */
    public static List<User> createUsers(Integer count, Map<String, Object> overrides) {
        List<User> users = buildUsers(count, overrides);
        insert users;
        return users;
    }

    // -------------------------------------------------------------------------
    // Account factory methods
    // -------------------------------------------------------------------------

    /**
     * Creates and inserts a single Account record with default field values.
     * @return Inserted Account record.
     */
    public static Account createAccount() {
        return createAccount(null);
    }

    /**
     * Creates and inserts a single Account record, applying the supplied overrides.
     * @param overrides  Map of field API name to value; may be null.
     * @return Inserted Account record.
     */
    public static Account createAccount(Map<String, Object> overrides) {
        List<Account> accounts = buildAccounts(1, overrides);
        insert accounts;
        return accounts[0];
    }

    /**
     * Creates and inserts count Account records with default field values.
     * @param count  Number of records to create.
     * @return List of inserted Account records.
     */
    public static List<Account> createAccounts(Integer count) {
        return createAccounts(count, null);
    }

    /**
     * Creates and inserts count Account records, applying the same overrides map
     * to every record.
     * @param count     Number of records to create.
     * @param overrides Map of field API name to value; may be null.
     * @return List of inserted Account records.
     */
    public static List<Account> createAccounts(Integer count, Map<String, Object> overrides) {
        List<Account> accounts = buildAccounts(count, overrides);
        insert accounts;
        return accounts;
    }

    // -------------------------------------------------------------------------
    // Contact factory methods
    // -------------------------------------------------------------------------

    /**
     * Creates and inserts a single Contact record with default field values.
     * An Account is auto-created and linked when no AccountId override is given.
     * See risk note #2.
     * @return Inserted Contact record.
     */
    public static Contact createContact() {
        return createContact(null);
    }

    /**
     * Creates and inserts a single Contact record, applying the supplied overrides.
     * An Account is auto-created when AccountId is absent from the overrides map.
     * @param overrides  Map of field API name to value; may be null.
     * @return Inserted Contact record.
     */
    public static Contact createContact(Map<String, Object> overrides) {
        List<Contact> contacts = buildContacts(1, overrides);
        insert contacts;
        return contacts[0];
    }

    /**
     * Creates and inserts count Contact records with default field values.
     * One shared Account is auto-created and linked to all contacts.
     * @param count  Number of records to create.
     * @return List of inserted Contact records.
     */
    public static List<Contact> createContacts(Integer count) {
        return createContacts(count, null);
    }

    /**
     * Creates and inserts count Contact records, applying the same overrides map
     * to every record. One shared Account is auto-created when AccountId is absent.
     * @param count     Number of records to create.
     * @param overrides Map of field API name to value; may be null.
     * @return List of inserted Contact records.
     */
    public static List<Contact> createContacts(Integer count, Map<String, Object> overrides) {
        List<Contact> contacts = buildContacts(count, overrides);
        insert contacts;
        return contacts;
    }

    // -------------------------------------------------------------------------
    // Private builder helpers
    // -------------------------------------------------------------------------

    private static List<User> buildUsers(Integer count, Map<String, Object> overrides) {
        Id profileId = getStandardUserProfileId();
        List<User> users = new List<User>();
        for (Integer i = 0; i < count; i++) {
            User u = new User(
                LastName           = 'Healthium Test',
                Email              = 'test@healthium.invalid',
                Username           = uniqueUsername('user'),
                Alias              = 'thtest',
                ProfileId          = profileId,
                EmailEncodingKey   = 'UTF-8',
                LanguageLocaleKey  = 'en_US',
                LocaleSidKey       = 'en_US',
                TimeZoneSidKey     = 'America/Los_Angeles'
            );
            applyOverrides(u, overrides);
            users.add(u);
        }
        return users;
    }

    private static List<Account> buildAccounts(Integer count, Map<String, Object> overrides) {
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < count; i++) {
            Account a = new Account(
                Name = 'Healthium Test Account'
            );
            applyOverrides(a, overrides);
            accounts.add(a);
        }
        return accounts;
    }

    private static List<Contact> buildContacts(Integer count, Map<String, Object> overrides) {
        // Determine whether a caller-supplied AccountId exists in overrides.
        Id suppliedAccountId = null;
        if (overrides != null && overrides.containsKey('AccountId')) {
            suppliedAccountId = (Id) overrides.get('AccountId');
        }

        // Auto-create one shared Account when none is supplied (risk note #2).
        if (suppliedAccountId == null) {
            Account autoAccount = new Account(Name = 'Healthium Test Account');
            insert autoAccount;
            suppliedAccountId = autoAccount.Id;
        }

        List<Contact> contacts = new List<Contact>();
        for (Integer i = 0; i < count; i++) {
            Contact c = new Contact(
                LastName        = 'Healthium Test Contact',
                Email           = 'contact@healthium.invalid',
                AccountId       = suppliedAccountId,
                Contact_Type__c = 'Staff',
                Department__c   = 'Medical'
            );
            applyOverrides(c, overrides);
            contacts.add(c);
        }
        return contacts;
    }

    // -------------------------------------------------------------------------
    // Private utility helpers
    // -------------------------------------------------------------------------

    /**
     * Returns the Id of the 'Standard User' profile, caching it after the first
     * query so at most one SOQL is consumed per transaction (risk note #1).
     */
    private static Id getStandardUserProfileId() {
        if (cachedProfileId == null) {
            cachedProfileId = [
                SELECT Id FROM Profile WHERE Name = :STANDARD_USER_PROFILE LIMIT 1
            ].Id;
        }
        return cachedProfileId;
    }

    /**
     * Generates a collision-free username string within a single transaction.
     * Format: <prefix>.<hex-timestamp>.<hex-counter>@healthium.invalid.com
     * Hex is used instead of base-36 because Apex Long lacks a native base-36
     * conversion (risk note #3).
     */
    private static String uniqueUsername(String prefix) {
        usernameCounter++;
        String hexTime    = String.valueOf(System.now().getTime());
        String hexCounter = String.valueOf(usernameCounter);
        return prefix + '.' + hexTime + '.' + hexCounter + '@healthium.invalid.com';
    }

    /**
     * Applies each entry in overrides to the given SObject record via
     * SObject.put(). Called after defaults are set and before DML.
     * A null map is treated as a no-op.
     */
    private static void applyOverrides(SObject record, Map<String, Object> overrides) {
        if (overrides == null) {
            return;
        }
        for (String field : overrides.keySet()) {
            record.put(field, overrides.get(field));
        }
    }
}