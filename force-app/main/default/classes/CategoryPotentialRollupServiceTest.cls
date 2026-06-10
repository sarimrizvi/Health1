@IsTest
private class CategoryPotentialRollupServiceTest {

    @IsTest
    static void recompute_sumsChildren() {
        Account a = TestDataFactory.createAccount(new Map<String, Object>{
            'Name' => 'Hospital A'
        });
        // FP6E: Surgery_Type__c is now a dependent picklist on BU_Tag__c, so the
        // controlling value must be set explicitly when seeding CCP rows.
        insert new List<Customer_Category_Potential__c>{
            new Customer_Category_Potential__c(Account__c=a.Id, BU_Tag__c='Domestic_AS', Surgery_Type__c='Implants', Annual_Potential__c=10000, Number_of_Surgeries__c=50),
            new Customer_Category_Potential__c(Account__c=a.Id, BU_Tag__c='Domestic_AS', Surgery_Type__c='OB', Annual_Potential__c=5000, Number_of_Surgeries__c=30)
        };

        Test.startTest();
        CategoryPotentialRollupService.recompute(new List<List<String>>{ new List<String>{ a.Id } });
        Test.stopTest();

        Account refreshed = [
            SELECT Total_Annual_Category_Potential__c, Total_Surgery_Volume_Potential__c, Annual_Surgery_Volume__c
            FROM Account WHERE Id = :a.Id
        ];
        System.assertEquals(15000, refreshed.Total_Annual_Category_Potential__c);
        System.assertEquals(80, refreshed.Total_Surgery_Volume_Potential__c);
        // QA Tracker Account #1 (FP6E): legacy Annual_Surgery_Volume__c kept in sync.
        System.assertEquals(80, refreshed.Annual_Surgery_Volume__c);
    }

    @IsTest
    static void recompute_empty_isNoop() {
        Test.startTest();
        CategoryPotentialRollupService.recompute(new List<List<String>>());
        CategoryPotentialRollupService.recompute(null);
        Test.stopTest();
    }
}