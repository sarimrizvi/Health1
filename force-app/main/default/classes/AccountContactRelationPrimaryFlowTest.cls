/**
 * AccountContactRelationPrimaryFlowTest
 *
 * Validates the after-save record-triggered flow
 * `AccountContactRelation_Enforce_Primary` introduced by slice
 * S1-CDM-03. The flow auto-clears `Is_Primary_Account__c` on every
 * OTHER AccountContactRelation (ACR) row that shares the same Contact
 * when an ACR is set primary (on insert or on update).
 *
 * Fixture rule (S1-CDM-03a rewrite — supersedes the original design)
 * -------------------------------------------------------------------
 * Salesforce does NOT allow inserting an AccountContactRelation for a
 * Contact that has no AccountId ("private contact"). The original
 * S1-CDM-03 test fixtures created private Contacts and tried to insert
 * ACRs, which always failed with INVALID_CROSS_REFERENCE_KEY. The
 * rewrite uses three Accounts per test:
 *   - `anchor` — set as Contact.AccountId. Salesforce auto-creates an
 *     ACR linking the Contact to anchor with `IsDirect=true` and the
 *     custom `Is_Primary_Account__c = false` (default from S1-CDM-01).
 *     This auto-direct ACR is NEVER touched by these tests and never
 *     trips the flow because its primary flag stays false.
 *   - `targetA` and `targetB` — destinations for the manually-inserted
 *     ACRs we use to exercise the primary-clearing logic.
 *
 * Every test captures the Ids of the manually-inserted ACRs and queries
 * `WHERE Id IN :insertedIds` so the auto-direct ACR is excluded from
 * sibling counts and assertions.
 *
 * Recursion safety
 * ----------------
 * The flow's start filter requires `Is_Primary_Account__c = true`.
 * When the record-update element clears siblings, those cleared rows no
 * longer satisfy the start filter and do not re-enter the flow. Fan-out
 * is bounded to a single generation; no Apex guard is required.
 */
@IsTest
private class AccountContactRelationPrimaryFlowTest {

    private static Account makeAccount(String name) {
        Account a = new Account(Name = name);
        insert a;
        return a;
    }

    /**
     * Helper: create a Contact with AccountId set so it is NOT a private
     * contact and is eligible to receive additional manually-inserted
     * AccountContactRelation rows.
     */
    private static Contact makeContact(String lastName, Id anchorAccountId) {
        // Email satisfies the S1-CDM-02 VR Contact_Requires_Email_Or_Phone.
        Contact c = new Contact(LastName = lastName, AccountId = anchorAccountId, Email = lastName.replaceAll(' ', '') + '@test.invalid');
        insert c;
        return c;
    }

    @IsTest
    static void testInsertNewPrimaryClearsExistingPrimary() {
        Account anchor = makeAccount('Insert Anchor');
        Contact c = makeContact('Primary Insert', anchor.Id);

        Account a1 = makeAccount('Insert A1');
        Account a2 = makeAccount('Insert A2');

        AccountContactRelation acr1 = new AccountContactRelation(
            ContactId = c.Id,
            AccountId = a1.Id,
            Is_Primary_Account__c = true
        );
        insert acr1;

        AccountContactRelation acr2 = new AccountContactRelation(
            ContactId = c.Id,
            AccountId = a2.Id,
            Is_Primary_Account__c = true
        );

        Test.startTest();
        insert acr2;
        Test.stopTest();

        Set<Id> insertedIds = new Set<Id>{ acr1.Id, acr2.Id };
        Map<Id, AccountContactRelation> reloaded = new Map<Id, AccountContactRelation>([
            SELECT Id, Is_Primary_Account__c
            FROM AccountContactRelation
            WHERE Id IN :insertedIds
        ]);

        System.assertEquals(
            false,
            reloaded.get(acr1.Id).Is_Primary_Account__c,
            'Flow must clear the previously-primary ACR when a new primary is inserted for the same Contact'
        );
        System.assertEquals(
            true,
            reloaded.get(acr2.Id).Is_Primary_Account__c,
            'Newly-inserted primary ACR must remain primary'
        );
    }

    @IsTest
    static void testUpdateExistingToPrimaryClearsOldPrimary() {
        Account anchor = makeAccount('Update Anchor');
        Contact c = makeContact('Primary Update', anchor.Id);

        Account a1 = makeAccount('Update A1');
        Account a2 = makeAccount('Update A2');

        AccountContactRelation acr1 = new AccountContactRelation(
            ContactId = c.Id,
            AccountId = a1.Id,
            Is_Primary_Account__c = true
        );
        AccountContactRelation acr2 = new AccountContactRelation(
            ContactId = c.Id,
            AccountId = a2.Id,
            Is_Primary_Account__c = false
        );
        insert new List<AccountContactRelation>{ acr1, acr2 };

        Test.startTest();
        acr2.Is_Primary_Account__c = true;
        update acr2;
        Test.stopTest();

        Set<Id> insertedIds = new Set<Id>{ acr1.Id, acr2.Id };
        Map<Id, AccountContactRelation> reloaded = new Map<Id, AccountContactRelation>([
            SELECT Id, Is_Primary_Account__c
            FROM AccountContactRelation
            WHERE Id IN :insertedIds
        ]);

        System.assertEquals(
            false,
            reloaded.get(acr1.Id).Is_Primary_Account__c,
            'Previously-primary ACR must be cleared after sibling is updated to primary'
        );
        System.assertEquals(
            true,
            reloaded.get(acr2.Id).Is_Primary_Account__c,
            'Updated ACR must remain primary'
        );
    }

    @IsTest
    static void testTwoContactsIndependent() {
        Account anchor1 = makeAccount('Indep Anchor 1');
        Account anchor2 = makeAccount('Indep Anchor 2');

        Contact c1 = makeContact('Independent C1', anchor1.Id);
        Contact c2 = makeContact('Independent C2', anchor2.Id);

        Account a1 = makeAccount('Indep A1');
        Account a2 = makeAccount('Indep A2');

        AccountContactRelation acr1a = new AccountContactRelation(
            ContactId = c1.Id, AccountId = a1.Id, Is_Primary_Account__c = true
        );
        AccountContactRelation acr1b = new AccountContactRelation(
            ContactId = c1.Id, AccountId = a2.Id, Is_Primary_Account__c = false
        );
        AccountContactRelation acr2a = new AccountContactRelation(
            ContactId = c2.Id, AccountId = a1.Id, Is_Primary_Account__c = true
        );
        AccountContactRelation acr2b = new AccountContactRelation(
            ContactId = c2.Id, AccountId = a2.Id, Is_Primary_Account__c = false
        );
        insert new List<AccountContactRelation>{ acr1a, acr1b, acr2a, acr2b };

        Test.startTest();
        acr1b.Is_Primary_Account__c = true;
        update acr1b;
        Test.stopTest();

        Set<Id> insertedIds = new Set<Id>{ acr1a.Id, acr1b.Id, acr2a.Id, acr2b.Id };
        Map<Id, AccountContactRelation> reloaded = new Map<Id, AccountContactRelation>([
            SELECT Id, Is_Primary_Account__c
            FROM AccountContactRelation
            WHERE Id IN :insertedIds
        ]);

        System.assertEquals(
            false,
            reloaded.get(acr1a.Id).Is_Primary_Account__c,
            'Contact1 previous primary must be cleared'
        );
        System.assertEquals(
            true,
            reloaded.get(acr1b.Id).Is_Primary_Account__c,
            'Contact1 new primary must remain primary'
        );
        System.assertEquals(
            true,
            reloaded.get(acr2a.Id).Is_Primary_Account__c,
            'Contact2 primary must be UNTOUCHED — different Contact must not be affected'
        );
        System.assertEquals(
            false,
            reloaded.get(acr2b.Id).Is_Primary_Account__c,
            'Contact2 non-primary must remain non-primary'
        );
    }

    @IsTest
    static void testFalseValueIsNoOp() {
        Account anchor = makeAccount('NoOp Anchor');
        Contact c = makeContact('NoOp Contact', anchor.Id);

        Account a1 = makeAccount('NoOp A1');
        Account a2 = makeAccount('NoOp A2');

        AccountContactRelation acr1 = new AccountContactRelation(
            ContactId = c.Id, AccountId = a1.Id, Is_Primary_Account__c = true
        );
        AccountContactRelation acr2 = new AccountContactRelation(
            ContactId = c.Id, AccountId = a2.Id, Is_Primary_Account__c = false
        );
        insert new List<AccountContactRelation>{ acr1, acr2 };

        Set<Id> insertedIds = new Set<Id>{ acr1.Id, acr2.Id };
        Map<Id, AccountContactRelation> reloaded = new Map<Id, AccountContactRelation>([
            SELECT Id, Is_Primary_Account__c
            FROM AccountContactRelation
            WHERE Id IN :insertedIds
        ]);

        System.assertEquals(
            true,
            reloaded.get(acr1.Id).Is_Primary_Account__c,
            'Primary ACR must remain primary — no manual sibling was primary at time of insert, so flow had nothing to clear'
        );
        System.assertEquals(
            false,
            reloaded.get(acr2.Id).Is_Primary_Account__c,
            'Non-primary ACR must remain non-primary — flow entry condition requires Is_Primary_Account__c=true'
        );
    }

    @IsTest
    static void testBulkPrimarySwap() {
        Account anchor = makeAccount('Bulk Anchor');
        Account target = makeAccount('Bulk Target');

        List<Contact> contacts = new List<Contact>();
        for (Integer i = 0; i < 50; i++) {
            // Email satisfies the S1-CDM-02 VR Contact_Requires_Email_Or_Phone.
            contacts.add(new Contact(LastName = 'BulkPrimary ' + i, AccountId = anchor.Id, Email = 'bulkprimary-' + i + '@test.invalid'));
        }
        insert contacts;

        List<AccountContactRelation> acrList = new List<AccountContactRelation>();
        for (Contact c : contacts) {
            acrList.add(new AccountContactRelation(
                ContactId = c.Id,
                AccountId = target.Id,
                Is_Primary_Account__c = true
            ));
        }

        Test.startTest();
        insert acrList;
        Test.stopTest();

        Set<Id> insertedIds = new Set<Id>();
        for (AccountContactRelation acr : acrList) {
            insertedIds.add(acr.Id);
        }

        List<AccountContactRelation> reloaded = [
            SELECT Id, Is_Primary_Account__c
            FROM AccountContactRelation
            WHERE Id IN :insertedIds
        ];
        System.assertEquals(
            50,
            reloaded.size(),
            'All 50 bulk-inserted ACRs must be persisted'
        );
        for (AccountContactRelation acr : reloaded) {
            System.assertEquals(
                true,
                acr.Is_Primary_Account__c,
                'Each bulk ACR is the sole MANUAL primary for its Contact (anchor auto-direct ACR has Is_Primary_Account__c=false) — none should have been cleared'
            );
        }
    }
}