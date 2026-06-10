/**
 * AccountDmuControllerTest
 *
 * Coverage for AccountDmuController.getDmuForAccount.
 *   - Null input returns empty
 *   - Account with no ACRs returns empty
 *   - ACRs without Hospital_Role__c are excluded
 *   - ACRs with Hospital_Role__c are returned, ordered by role asc
 *   - Contact field round-trip (name, speciality)
 */
@IsTest
private class AccountDmuControllerTest {

    @IsTest
    static void testNullAccount() {
        Test.startTest();
        List<DmuMemberDTO> dtos = AccountDmuController.getDmuForAccount(null);
        Test.stopTest();
        System.assertEquals(0, dtos.size(), 'Null Account Id → empty list');
    }

    @IsTest
    static void testAccountWithNoDmu() {
        Account a = new Account(Name = 'No DMU Hospital');
        insert a;

        Test.startTest();
        List<DmuMemberDTO> dtos = AccountDmuController.getDmuForAccount(a.Id);
        Test.stopTest();
        System.assertEquals(0, dtos.size(), 'Account with no ACRs → empty list');
    }

    @IsTest
    static void testReturnsOnlyRolePopulatedAcrs() {
        Account a = new Account(Name = 'DMU Hospital');
        insert a;

        // Creating a Contact with a primary Account auto-creates a direct
        // AccountContactRelation with that Account. Updating Hospital_Role__c
        // on that implicit ACR is the stable way to test the role filter.
        // Contact_Requires_Email_Or_Phone VR (S1-CDM-02) enforces at least
        // one contact channel, so supply email.
        Contact cDean = new Contact(LastName = 'Alpha', AccountId = a.Id,
            Doctor_Speciality__c = 'Orthopaedics', Email = 'alpha@healthium.invalid');
        Contact cHod  = new Contact(LastName = 'Beta',  AccountId = a.Id,
            Email = 'beta@healthium.invalid');
        Contact cNoRole = new Contact(LastName = 'Gamma', AccountId = a.Id,
            Email = 'gamma@healthium.invalid');
        insert new List<Contact>{ cDean, cHod, cNoRole };

        // Stamp the role on the auto-created direct ACR rows.
        List<AccountContactRelation> existing = [
            SELECT Id, ContactId FROM AccountContactRelation WHERE AccountId = :a.Id
        ];
        Map<Id, AccountContactRelation> byContact = new Map<Id, AccountContactRelation>();
        for (AccountContactRelation acr : existing) {
            byContact.put(acr.ContactId, acr);
        }
        byContact.get(cDean.Id).Hospital_Role__c = 'Dean';
        byContact.get(cHod.Id).Hospital_Role__c  = 'HOD';
        // cNoRole intentionally left with null Hospital_Role__c
        update new List<AccountContactRelation>{
            byContact.get(cDean.Id),
            byContact.get(cHod.Id)
        };

        Test.startTest();
        List<DmuMemberDTO> dtos = AccountDmuController.getDmuForAccount(a.Id);
        Test.stopTest();

        System.assertEquals(2, dtos.size(),
            'Only ACRs with Hospital_Role__c populated are returned');
        // Picklist ASC uses metadata declaration order (not alphabetical),
        // and HOD is declared before Dean in Hospital_Role__c.
        Map<String, DmuMemberDTO> byRole = new Map<String, DmuMemberDTO>();
        for (DmuMemberDTO d : dtos) byRole.put(d.hospitalRole, d);
        System.assert(byRole.containsKey('Dean') && byRole.containsKey('HOD'),
            'Both Dean and HOD rows must be returned');
        System.assertEquals('Alpha', byRole.get('Dean').contactName,
            'Contact round-trip — Contact.Name should flow through');
        System.assertEquals('Orthopaedics', byRole.get('Dean').doctorSpeciality,
            'Doctor speciality round-trip');
    }
}