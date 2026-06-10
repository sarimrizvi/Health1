/**
 * ContactValidationRulesTest — S1-CDM-02.
 *
 * Covers the three Contact validation rules deployed in S1-CDM-02:
 *   1. Contact_Requires_Email_Or_Phone
 *   2. Contact_KOL_Requires_Specialty
 *   3. Contact_Doctor_Requires_Registration
 *
 * Each rule is tested with a violating fixture and a compliant fixture so
 * both the block path and the pass path are asserted. Uses DML.insert and
 * catches DmlException to read the per-record error text per the Salesforce
 * testing standard (no assertEquals on message strings — the error CODE is
 * what we lock in).
 *
 * NOTE: Contact_Requires_Account VR forces every Contact to have an
 * AccountId, and Contact_Requires_Type_And_Department VR forces
 * Contact_Type__c + Department__c (the ContactTriggerHandler defaults the
 * latter two to 'Staff'/'Medical' when blank). Each fixture below sets
 * AccountId from a shared test Account so the channel/KOL/Doctor rules
 * are the only ones with the opportunity to fire.
 */
@IsTest
private class ContactValidationRulesTest {

    private static Id getTestAccountId() {
        Account a = new Account(Name = 'VR Test Account');
        insert a;
        return a.Id;
    }

    @IsTest
    static void testContactRequiresEmailOrPhone_blockedWhenAllBlank() {
        Id accId = getTestAccountId();
        Contact c = new Contact(LastName = 'NoChannel', AccountId = accId);

        Test.startTest();
        Boolean threw = false;
        try {
            insert c;
        } catch (DmlException e) {
            threw = true;
            System.assert(e.getDmlMessage(0).contains('Email, Mobile, or Phone'), 'Error message should name the three channels; actual: ' + e.getDmlMessage(0));
        }
        Test.stopTest();

        System.assertEquals(true, threw, 'VR Contact_Requires_Email_Or_Phone should block a contact with no channel');
    }

    @IsTest
    static void testContactRequiresEmailOrPhone_allowedWithAnyOneChannel() {
        Id accId = getTestAccountId();
        Contact emailOnly  = new Contact(LastName = 'EmailOnly',  Email = 'a@b.com',                              AccountId = accId);
        Contact phoneOnly  = new Contact(LastName = 'PhoneOnly',  Phone = '+91 11 0000 0000',                     AccountId = accId);
        Contact mobileOnly = new Contact(LastName = 'MobileOnly', MobilePhone = '+91 98 0000 0000',               AccountId = accId);

        Test.startTest();
        insert new List<Contact>{ emailOnly, phoneOnly, mobileOnly };
        Test.stopTest();

        System.assertEquals(3, [SELECT COUNT() FROM Contact WHERE LastName IN ('EmailOnly','PhoneOnly','MobileOnly')], 'All three single-channel contacts should insert cleanly');
    }

    @IsTest
    static void testKolFlagRequiresSpecialty_blockedWhenSpecialtyBlank() {
        Id accId = getTestAccountId();
        // Provide Doctor_Registration_Number__c so the Doctor_Requires_Registration
        // VR (which also fires on any non-blank Engagement_Classification) is satisfied,
        // leaving the KOL specialty VR as the sole failure.
        Contact c = new Contact(
            LastName = 'KolNoSpecialty',
            Email = 'kol@example.com',
            AccountId = accId,
            Engagement_Classification__c = 'KOL',
            Doctor_Registration_Number__c = 'MCI-KOL-NO-SPEC-001'
        );

        Test.startTest();
        Boolean threw = false;
        try {
            insert c;
        } catch (DmlException e) {
            threw = true;
            System.assert(e.getDmlMessage(0).contains('Procedure Specialty'), 'Error message should name Procedure Specialty; actual: ' + e.getDmlMessage(0));
        }
        Test.stopTest();

        System.assertEquals(true, threw, 'VR Contact_KOL_Requires_Specialty should block a KOL contact without a specialty');
    }

    @IsTest
    static void testKolFlagAllowedWhenSpecialtySet() {
        Id accId = getTestAccountId();
        Contact c = new Contact(
            LastName = 'KolWithSpecialty',
            Email = 'kol@example.com',
            AccountId = accId,
            Engagement_Classification__c = 'KOL',
            Procedure_Specialty__c = 'Orthopaedic Surgery',
            Doctor_Registration_Number__c = 'MCI-KOL-001-UNIQUE'
        );

        Test.startTest();
        insert c;
        Test.stopTest();

        System.assertNotEquals(null, c.Id, 'KOL contact with Specialty set should insert');
    }

    @IsTest
    static void testDoctorTypeRequiresRegistration_blockedWhenRegistrationBlank() {
        Id accId = getTestAccountId();
        // Use Engagement_Classification = Prescriber (any non-blank value triggers the rule)
        // without setting Doctor_Registration_Number__c. Provide Procedure_Specialty__c
        // when needed so the KOL VR isn't what blocks us — but Prescriber doesn't
        // trigger Contact_KOL_Requires_Specialty.
        Contact c = new Contact(
            LastName = 'DoctorNoReg',
            Email = 'doc@example.com',
            AccountId = accId,
            Engagement_Classification__c = 'Prescriber'
        );

        Test.startTest();
        Boolean threw = false;
        try {
            insert c;
        } catch (DmlException e) {
            threw = true;
            System.assert(e.getDmlMessage(0).contains('Registration Number'), 'Error message should name Doctor Registration Number; actual: ' + e.getDmlMessage(0));
        }
        Test.stopTest();

        System.assertEquals(true, threw, 'VR Contact_Doctor_Requires_Registration should block a Doctor contact without a Registration Number');
    }

    @IsTest
    static void testDoctorTypeAllowedWithRegistration() {
        Id accId = getTestAccountId();
        Contact c = new Contact(
            LastName = 'DoctorWithReg',
            Email = 'doc@example.com',
            AccountId = accId,
            Engagement_Classification__c = 'Prescriber',
            Doctor_Registration_Number__c = 'MCI-TEST-001-UNIQUE'
        );

        Test.startTest();
        insert c;
        Test.stopTest();

        System.assertNotEquals(null, c.Id, 'Doctor contact with Registration Number should insert');
    }

    @IsTest
    static void testNonDoctorNonKolContact_stillPassesIfChannelSet() {
        Id accId = getTestAccountId();
        Contact c = new Contact(
            LastName = 'PlainContact',
            Email = 'plain@example.com',
            AccountId = accId
        );

        Test.startTest();
        insert c;
        Test.stopTest();

        System.assertNotEquals(null, c.Id, 'Plain (non-doctor non-KOL) contact with an email should still pass all three rules');
    }
}