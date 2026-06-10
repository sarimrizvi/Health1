/**
 * IbCustomer360ControllerTest
 *
 * Coverage for IbCustomer360Controller used by the ibCustomer360Panel LWC.
 *
 *   - getBrandRegistrationMatrix:
 *       - null input returns empty list (no NPE)
 *       - Account with no BillingCountry returns empty list
 *       - Account with BillingCountry returns CMT rows for that country only
 *   - getContractStatus:
 *       - null input returns 'No Contract'
 *       - Account with no Contract_End_Date returns 'No Contract'
 *       - thresholds: Expired / Critical / Warning / Notice / Current
 *
 * Product_Registration__c records are inserted by each test (see
 * customMetadata/ folder). Tests rely on live CMT data — Argentina has
 * multiple divisions loaded, which exercises the per-country filter.
 */
@IsTest
private class IbCustomer360ControllerTest {

    @IsTest
    static void testMatrixNullInput() {
        Test.startTest();
        List<BrandRegistrationDTO> result =
            IbCustomer360Controller.getBrandRegistrationMatrix(null);
        Test.stopTest();
        System.assertEquals(0, result.size(), 'Null Account Id must return an empty list, not null');
    }

    @IsTest
    static void testMatrixNoCountry() {
        Account a = new Account(Name = 'IB Account No Country');
        insert a;

        Test.startTest();
        List<BrandRegistrationDTO> result =
            IbCustomer360Controller.getBrandRegistrationMatrix(a.Id);
        Test.stopTest();

        System.assertEquals(0, result.size(),
            'Account without BillingCountry must return empty matrix');
    }

    @IsTest
    static void testMatrixQueryRunsForCountryAccount() {
        // S3-QA-09: CMT → Custom Object migration means we can now insert
        // test records directly (previously tests had to work around the
        // CMT read-only-in-test limitation). This test inserts 3 registrations
        // for 'TestCountry' and asserts the matrix returns them.
        String testCountry = 'TestCountry';
        Product_Registration__c r1 = new Product_Registration__c(
            External_Id__c = testCountry + '_Alpha',
            Country__c = testCountry, Division__c = 'Alpha',
            Registration_Status__c = 'Registered');
        Product_Registration__c r2 = new Product_Registration__c(
            External_Id__c = testCountry + '_Beta',
            Country__c = testCountry, Division__c = 'Beta',
            Registration_Status__c = 'Pending');
        Product_Registration__c r3 = new Product_Registration__c(
            External_Id__c = 'OtherCountry_Alpha',
            Country__c = 'OtherCountry', Division__c = 'Alpha',
            Registration_Status__c = 'Registered');
        insert new List<Product_Registration__c>{ r1, r2, r3 };

        Account a = new Account(
            Name = 'IB Account With Country',
            BillingCountry = testCountry
        );
        insert a;

        Test.startTest();
        List<BrandRegistrationDTO> result =
            IbCustomer360Controller.getBrandRegistrationMatrix(a.Id);
        Test.stopTest();

        System.assertEquals(2, result.size(),
            'Only 2 registrations for TestCountry should return (OtherCountry row excluded)');
        // Shape assertion — if any rows return, division + status must be set.
        for (BrandRegistrationDTO row : result) {
            System.assertNotEquals(null, row.division,
                'Division must be set on every matrix row');
            System.assertNotEquals(null, row.status,
                'Registration status must be set on every matrix row');
        }
    }

    @IsTest
    static void testContractStatusNullInput() {
        Test.startTest();
        ContractStatusDTO s = IbCustomer360Controller.getContractStatus(null);
        Test.stopTest();
        System.assertEquals('No Contract', s.status,
            'Null Account Id must return status=No Contract');
    }

    @IsTest
    static void testContractStatusNoEndDate() {
        Account a = new Account(Name = 'IB Account No Contract');
        insert a;

        Test.startTest();
        ContractStatusDTO s = IbCustomer360Controller.getContractStatus(a.Id);
        Test.stopTest();

        System.assertEquals('No Contract', s.status,
            'Account without Contract_End_Date must return No Contract');
    }

    @IsTest
    static void testContractStatusThresholds() {
        Date today = Date.today();
        Account expired   = new Account(Name = 'Expired',  Contract_End_Date__c = today.addDays(-5));
        Account critical  = new Account(Name = 'Critical', Contract_End_Date__c = today.addDays(10));
        Account warning   = new Account(Name = 'Warning',  Contract_End_Date__c = today.addDays(25));
        Account notice    = new Account(Name = 'Notice',   Contract_End_Date__c = today.addDays(45));
        Account current   = new Account(Name = 'Current',  Contract_End_Date__c = today.addDays(180));
        insert new List<Account>{ expired, critical, warning, notice, current };

        Test.startTest();
        ContractStatusDTO sExpired  = IbCustomer360Controller.getContractStatus(expired.Id);
        ContractStatusDTO sCritical = IbCustomer360Controller.getContractStatus(critical.Id);
        ContractStatusDTO sWarning  = IbCustomer360Controller.getContractStatus(warning.Id);
        ContractStatusDTO sNotice   = IbCustomer360Controller.getContractStatus(notice.Id);
        ContractStatusDTO sCurrent  = IbCustomer360Controller.getContractStatus(current.Id);
        Test.stopTest();

        System.assertEquals('Expired',  sExpired.status);
        System.assertEquals('Critical', sCritical.status);
        System.assertEquals('Warning',  sWarning.status);
        System.assertEquals('Notice',   sNotice.status);
        System.assertEquals('Current',  sCurrent.status);

        System.assertEquals(-5,  sExpired.daysToExpiry);
        System.assertEquals(180, sCurrent.daysToExpiry);
    }
}