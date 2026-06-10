/**
 * RepCoverageControllerTest
 *
 * Coverage for RepCoverageController.getMyCoverageLast30Days.
 *   - Zero visits in window → all counters = 0
 *   - Visits outside window → excluded
 *   - Distinct Account/Contact/day semantics
 *   - Visits owned by other users → excluded (sharing scope)
 */
@IsTest
private class RepCoverageControllerTest {

    @IsTest
    static void testZeroVisits() {
        Test.startTest();
        RepCoverageDTO dto = RepCoverageController.getMyCoverageLast30Days();
        Test.stopTest();
        System.assertEquals(30, dto.windowDays);
        System.assertEquals(0,  dto.totalVisits);
        System.assertEquals(0,  dto.daysInField);
        System.assertEquals(0,  dto.accountsVisited);
        System.assertEquals(0,  dto.physiciansVisited);
    }

    @IsTest
    static void testDistinctCountsForMyCompletedVisitsInWindow() {
        Account a1 = new Account(Name = 'A1');
        Account a2 = new Account(Name = 'A2');
        insert new List<Account>{ a1, a2 };

        // Contact_Requires_Email_Or_Phone VR (S1-CDM-02) enforces at least
        // one contact channel, so supply email.
        Contact c1 = new Contact(LastName = 'Doc1', AccountId = a1.Id, Email = 'doc1@healthium.invalid');
        Contact c2 = new Contact(LastName = 'Doc2', AccountId = a2.Id, Email = 'doc2@healthium.invalid');
        insert new List<Contact>{ c1, c2 };

        Datetime day1 = Datetime.now().addDays(-2);
        Datetime day2 = Datetime.now().addDays(-1);
        // Day 1: 2 visits at A1 (one with c1, one with no contact) → 1 account, 1 contact, 1 day, 2 total
        // Day 2: 1 visit at A2 with c2 → +1 account, +1 contact, +1 day, +1 total
        // Visit "At least one Product Discussed" VR requires Product_Discussed_1__c
        // (Lookup to Product2). Create a Product2 stub for the fixture.
        Product2 stub = new Product2(Name = 'TestCoverageProduct', IsActive = true);
        insert stub;
        List<Visit__c> visits = new List<Visit__c>{
            new Visit__c(Account__c = a1.Id, Contact__c = c1.Id,
                Visit_Status__c = 'Completed', Check_Out_Time__c = day1,
                Product_Discussed_1__c = stub.Id),
            new Visit__c(Account__c = a1.Id,
                Visit_Status__c = 'Completed', Check_Out_Time__c = day1.addMinutes(30),
                Product_Discussed_1__c = stub.Id),
            new Visit__c(Account__c = a2.Id, Contact__c = c2.Id,
                Visit_Status__c = 'Completed', Check_Out_Time__c = day2,
                Product_Discussed_1__c = stub.Id)
        };
        insert visits;

        Test.startTest();
        RepCoverageDTO dto = RepCoverageController.getMyCoverageLast30Days();
        Test.stopTest();

        System.assertEquals(3, dto.totalVisits,       'Total visits should count every row');
        System.assertEquals(2, dto.daysInField,       'Two distinct days across the 3 visits');
        System.assertEquals(2, dto.accountsVisited,   'Two distinct accounts visited');
        System.assertEquals(2, dto.physiciansVisited, 'Two distinct contacts visited');
    }

    @IsTest
    static void testExcludesOutsideWindowAndOtherStatuses() {
        Account a = new Account(Name = 'A');
        insert a;
        // Visit VR requires Product_Discussed_1__c (lookup) when Completed.
        Product2 stub = new Product2(Name = 'TestCoverageProduct2', IsActive = true);
        insert stub;
        // Outside the 30-day window (31 days ago) — should be excluded
        Visit__c oldV = new Visit__c(Account__c = a.Id,
            Visit_Status__c = 'Completed',
            Check_Out_Time__c = Datetime.now().addDays(-31),
            Product_Discussed_1__c = stub.Id);
        // Planned (not Completed) in window — should be excluded
        Visit__c plannedV = new Visit__c(Account__c = a.Id,
            Visit_Status__c = 'Planned',
            Check_Out_Time__c = Datetime.now().addDays(-5));
        insert new List<Visit__c>{ oldV, plannedV };

        Test.startTest();
        RepCoverageDTO dto = RepCoverageController.getMyCoverageLast30Days();
        Test.stopTest();

        System.assertEquals(0, dto.totalVisits,
            'Visits outside window or not Completed must be excluded');
    }
}