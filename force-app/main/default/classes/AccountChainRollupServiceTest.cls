/**
 * Minimal coverage test for AccountChainRollupService.
 * Asserts that invoking the service on a parent Account ID recomputes
 * Chain_Children_Revenue_HML and Chain_Children_Surgery_Volume from
 * the children's Annual_Revenue_HML and Annual_Surgery_Volume.
 */
@IsTest
private class AccountChainRollupServiceTest {

    @IsTest
    static void recompute_sumsChildren() {
        Account parent = new Account(Name = 'Chain Test Parent', BillingCity = 'Mumbai');
        insert parent;

        Account child1 = new Account(
            Name = 'Chain Child 1',
            BillingCity = 'Mumbai',
            ParentId = parent.Id,
            Annual_Revenue_HML__c = 1000,
            Annual_Surgery_Volume__c = 50
        );
        Account child2 = new Account(
            Name = 'Chain Child 2',
            BillingCity = 'Mumbai',
            ParentId = parent.Id,
            Annual_Revenue_HML__c = 500,
            Annual_Surgery_Volume__c = 25
        );
        insert new List<Account>{ child1, child2 };

        Test.startTest();
        AccountChainRollupService.recompute(new List<List<String>>{ new List<String>{ parent.Id } });
        Test.stopTest();

        Account refreshed = [
            SELECT Chain_Children_Revenue_HML__c, Chain_Children_Surgery_Volume__c
            FROM Account WHERE Id = :parent.Id
        ];
        System.assertEquals(1500, refreshed.Chain_Children_Revenue_HML__c, 'Revenue should sum to 1500');
        System.assertEquals(75, refreshed.Chain_Children_Surgery_Volume__c, 'Surgery volume should sum to 75');
    }

    @IsTest
    static void recompute_emptyInput_noop() {
        Test.startTest();
        AccountChainRollupService.recompute(new List<List<String>>());
        AccountChainRollupService.recompute(null);
        Test.stopTest();
        // No assertion needed — just confirms no exception
    }
}