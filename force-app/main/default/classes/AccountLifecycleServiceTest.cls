/**
 * AccountLifecycleServiceTest
 *
 * Pure unit tests for the lifecycle ruleset. No DML, no SOQL — every test
 * builds in-memory Account instances with `new Account(...)` because the
 * service under test is a pure function. TestDataFactory is intentionally
 * not used here; it would require unnecessary inserts.
 */
@IsTest
private class AccountLifecycleServiceTest {

    private static Account buildEvaluable(String status, Date invoiceDate) {
        return new Account(
            Name = 'AML Test',
            Lifecycle_Status__c = status,
            Last_Invoice_Date__c = invoiceDate
        );
    }

    @IsTest
    static void testActiveOver90DaysBecomesDormant() {
        Account a = buildEvaluable('Active', Date.today().addDays(-91));
        List<Account> result = AccountLifecycleService.evaluate(new List<Account>{ a });
        System.assertEquals(1, result.size(), 'Active + invoice 91 days ago must be flagged for update');
        System.assertEquals('Dormant', result[0].Lifecycle_Status__c, 'Status must transition to Dormant');
    }

    @IsTest
    static void testActiveAt90DaysExactStaysActive() {
        Account a = buildEvaluable('Active', Date.today().addDays(-90));
        List<Account> result = AccountLifecycleService.evaluate(new List<Account>{ a });
        System.assertEquals(0, result.size(), 'Boundary: invoice exactly 90 days ago must NOT trigger Dormant');
    }

    @IsTest
    static void testActiveUnder90DaysStaysActive() {
        Account a = buildEvaluable('Active', Date.today().addDays(-30));
        List<Account> result = AccountLifecycleService.evaluate(new List<Account>{ a });
        System.assertEquals(0, result.size(), 'Active with recent invoice must not transition');
    }

    @IsTest
    static void testActiveWithNullInvoiceStaysActive() {
        Account a = buildEvaluable('Active', null);
        List<Account> result = AccountLifecycleService.evaluate(new List<Account>{ a });
        System.assertEquals(0, result.size(), 'Active with null invoice must not transition');
    }

    @IsTest
    static void testDormantWithRecentInvoiceBecomesActive() {
        Account a = buildEvaluable('Dormant', Date.today().addDays(-5));
        List<Account> result = AccountLifecycleService.evaluate(new List<Account>{ a });
        System.assertEquals(1, result.size(), 'Dormant + recent invoice must trigger reactivation');
        System.assertEquals('Active', result[0].Lifecycle_Status__c, 'Status must transition to Active');
    }

    @IsTest
    static void testDormantOver90DaysStaysDormant() {
        Account a = buildEvaluable('Dormant', Date.today().addDays(-200));
        List<Account> result = AccountLifecycleService.evaluate(new List<Account>{ a });
        System.assertEquals(0, result.size(), 'Dormant + ancient invoice must not transition');
    }

    @IsTest
    static void testInactiveStaysInactive() {
        Account a = buildEvaluable('Inactive', Date.today().addDays(-5));
        List<Account> result = AccountLifecycleService.evaluate(new List<Account>{ a });
        System.assertEquals(0, result.size(), 'Inactive is terminal and must never transition');
    }

    @IsTest
    static void testNullStatusStaysUnchanged() {
        Account a = buildEvaluable(null, Date.today().addDays(-5));
        List<Account> result = AccountLifecycleService.evaluate(new List<Account>{ a });
        System.assertEquals(0, result.size(), 'Null lifecycle status must be skipped');
    }

    @IsTest
    static void testFutureInvoiceDateStaysActive() {
        Account a = buildEvaluable('Active', Date.today().addDays(30));
        List<Account> result = AccountLifecycleService.evaluate(new List<Account>{ a });
        System.assertEquals(0, result.size(), 'Future invoice date is a data anomaly and must be skipped');
    }

    @IsTest
    static void testBulk200Mixed() {
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < 50; i++) {
            accounts.add(buildEvaluable('Active', Date.today().addDays(-100)));
        }
        for (Integer i = 0; i < 50; i++) {
            accounts.add(buildEvaluable('Active', Date.today().addDays(-30)));
        }
        for (Integer i = 0; i < 50; i++) {
            accounts.add(buildEvaluable('Dormant', Date.today().addDays(-10)));
        }
        for (Integer i = 0; i < 50; i++) {
            accounts.add(buildEvaluable('Dormant', Date.today().addDays(-200)));
        }

        Test.startTest();
        List<Account> result = AccountLifecycleService.evaluate(accounts);
        Test.stopTest();

        System.assertEquals(100, result.size(), 'Bulk: 50 Active->Dormant + 50 Dormant->Active = 100');
        Integer dormantCount = 0;
        Integer activeCount = 0;
        for (Account a : result) {
            if (a.Lifecycle_Status__c == 'Dormant') dormantCount++;
            if (a.Lifecycle_Status__c == 'Active')  activeCount++;
        }
        System.assertEquals(50, dormantCount, 'Bulk: 50 must transition to Dormant');
        System.assertEquals(50, activeCount,  'Bulk: 50 must transition to Active');
    }
}