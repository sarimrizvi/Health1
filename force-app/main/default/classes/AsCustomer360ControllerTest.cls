/**
 * AsCustomer360ControllerTest
 *
 * Verifies the `getCategoryPotentials` getter used by the Customer 360
 * panel's Section 3. Takes only a primitive Id parameter — Aura
 * marshaller safe — so the tests directly invoke the static method,
 * which does exercise the real runtime code path for primitive @wire.
 */
@IsTest
private class AsCustomer360ControllerTest {

    @IsTest
    static void testReturnsEmptyForNullInput() {
        Test.startTest();
        List<CategoryPotentialDTO> result = AsCustomer360Controller.getCategoryPotentials(null);
        Test.stopTest();
        System.assertEquals(0, result.size(), 'Null input must return an empty list, not null');
    }

    @IsTest
    static void testReturnsAccountLinkedPotentialsSortedByAnnualPotentialDesc() {
        Account a = new Account(Name = 'Test Hosp');
        insert a;

        // Dynamic put() on Surgery_Type__c decouples this test from the static
        // field reference so the field can be swapped (Text → Picklist) without
        // breaking compilation during coordinated deploys. Slice S2-CCP-02.
        // FP6E (QA Tracker CCP #6): Surgery_Type__c is now dependent on BU_Tag__c,
        // so each CCP row must declare its BU explicitly. Dynamic put() preserves
        // the original deploy-decoupling pattern from slice S2-CCP-02.
        Customer_Category_Potential__c seed1 = new Customer_Category_Potential__c(
            Account__c = a.Id, Annual_Potential__c = 50000, Number_of_Surgeries__c = 100);
        seed1.put('BU_Tag__c', 'Domestic_AS');
        seed1.put('Surgery' + '_Type__c', 'Implants');
        Customer_Category_Potential__c seed2 = new Customer_Category_Potential__c(
            Account__c = a.Id, Annual_Potential__c = 200000, Number_of_Surgeries__c = 400);
        seed2.put('BU_Tag__c', 'Domestic_AS');
        seed2.put('Surgery' + '_Type__c', 'OB');
        Customer_Category_Potential__c seed3 = new Customer_Category_Potential__c(
            Account__c = a.Id, Annual_Potential__c = 120000, Number_of_Surgeries__c = 60);
        seed3.put('BU_Tag__c', 'Domestic_AS');
        seed3.put('Surgery' + '_Type__c', 'Implants');
        insert new List<Customer_Category_Potential__c>{ seed1, seed2, seed3 };

        Test.startTest();
        List<CategoryPotentialDTO> result = AsCustomer360Controller.getCategoryPotentials(a.Id);
        Test.stopTest();

        System.assertEquals(3, result.size(), '3 records expected');
        // Sorted descending by annualPotential
        System.assertEquals(200000, result[0].annualPotential, 'Row 0 should be the highest-potential entry');
        System.assertEquals('OB', result[0].surgeryType);
        System.assertEquals(120000, result[1].annualPotential);
        System.assertEquals(50000,  result[2].annualPotential);

        // Fields round-trip
        System.assertNotEquals(null, result[0].id);
        System.assertEquals(400, result[0].numberOfSurgeries);
    }

    @IsTest
    static void testReturnsOnlyTheSuppliedAccountsPotentials() {
        Account a = new Account(Name = 'A');
        Account b = new Account(Name = 'B');
        insert new List<Account>{ a, b };

        Customer_Category_Potential__c aSeed1 = new Customer_Category_Potential__c(Account__c = a.Id, Annual_Potential__c = 100, Number_of_Surgeries__c = 1);
        aSeed1.put('BU_Tag__c', 'Domestic_AS');
        aSeed1.put('Surgery' + '_Type__c', 'Implants');
        Customer_Category_Potential__c aSeed2 = new Customer_Category_Potential__c(Account__c = a.Id, Annual_Potential__c = 200, Number_of_Surgeries__c = 2);
        aSeed2.put('BU_Tag__c', 'Domestic_AS');
        aSeed2.put('Surgery' + '_Type__c', 'OB');
        Customer_Category_Potential__c bSeed  = new Customer_Category_Potential__c(Account__c = b.Id, Annual_Potential__c = 999, Number_of_Surgeries__c = 9);
        bSeed.put('BU_Tag__c', 'Domestic_AS');
        bSeed.put('Surgery' + '_Type__c', 'Implants');
        insert new List<Customer_Category_Potential__c>{ aSeed1, aSeed2, bSeed };

        Test.startTest();
        List<CategoryPotentialDTO> aResult = AsCustomer360Controller.getCategoryPotentials(a.Id);
        List<CategoryPotentialDTO> bResult = AsCustomer360Controller.getCategoryPotentials(b.Id);
        Test.stopTest();

        System.assertEquals(2, aResult.size(), 'Account A has 2 potentials');
        System.assertEquals(1, bResult.size(), 'Account B has 1 potential');
        for (CategoryPotentialDTO r : aResult) {
            System.assertNotEquals('Hernia Repair', r.surgeryType, 'Must not leak Account B rows into Account A result');
        }
    }
}