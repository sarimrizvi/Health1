@isTest
private class BeatPlanLineBulkControllerTest {

    static Beat_Plan__c makeBp() {
        Beat_Plan__c bp = new Beat_Plan__c(
            Plan_Period__c = 'Weekly',
            Plan_Week_Start__c = Date.newInstance(2026, 12, 7)
        );
        insert bp;
        return bp;
    }

    @isTest
    static void createsLines_underBeatPlan() {
        Beat_Plan__c bp = makeBp();
        Account acct = TestDataFactory.createAccount();

        // Dates within plan week (Dec 7-13 2026). Visit_Type__c required.
        List<Beat_Plan_Line__c> rows = new List<Beat_Plan_Line__c>{
            new Beat_Plan_Line__c(Planned_Visit_Date__c = Date.newInstance(2026, 12, 8),
                                  Account__c = acct.Id, Visit_Type__c = 'Sales Call'),
            new Beat_Plan_Line__c(Planned_Visit_Date__c = Date.newInstance(2026, 12, 9),
                                  Account__c = acct.Id, Visit_Type__c = 'Sales Call')
        };

        Test.startTest();
        BeatPlanLineBulkController.CreateLinesResult result =
            BeatPlanLineBulkController.createLines(bp.Id, rows);
        Test.stopTest();

        System.assertEquals(true, result.allOk, 'expected all rows ok');
        System.assertEquals(2, result.successCount, 'expected 2 lines created');
        System.assertEquals(0, result.failCount, 'expected 0 failures');
        for (BeatPlanLineBulkController.RowResult r : result.rows) {
            System.assertEquals(true, r.ok, 'each row should be ok');
            System.assertNotEquals(null, r.recordId, 'each row should have a recordId');
        }
    }

    @isTest
    static void rejectsNullBeatPlan() {
        Boolean threw = false;
        try {
            BeatPlanLineBulkController.createLines(null, new List<Beat_Plan_Line__c>{ new Beat_Plan_Line__c() });
        } catch (AuraHandledException e) {
            threw = true;
        }
        System.assert(threw, 'expected AuraHandledException for null beat plan id');
    }

    @isTest
    static void emptyRowsReturnsEmpty() {
        Beat_Plan__c bp = makeBp();

        BeatPlanLineBulkController.CreateLinesResult result =
            BeatPlanLineBulkController.createLines(bp.Id, new List<Beat_Plan_Line__c>());
        System.assertEquals(0, result.successCount, 'empty input returns no successes');
        System.assertEquals(0, result.failCount, 'empty input returns no failures');
        System.assertEquals(true, result.allOk, 'empty input is trivially allOk');
    }

    @isTest
    static void partialFailureRollsBackAndReportsRowIndex() {
        Beat_Plan__c bp = makeBp();
        Account acct = TestDataFactory.createAccount();

        // Row 0 = valid. Row 1 = no target (no Account/Contact/Lead) — VR Beat_Plan_Line_Requires_Target fires.
        List<Beat_Plan_Line__c> rows = new List<Beat_Plan_Line__c>{
            new Beat_Plan_Line__c(Planned_Visit_Date__c = Date.newInstance(2026, 12, 8),
                                  Account__c = acct.Id, Visit_Type__c = 'Sales Call'),
            new Beat_Plan_Line__c(Planned_Visit_Date__c = Date.newInstance(2026, 12, 9),
                                  Visit_Type__c = 'Sales Call')
        };

        BeatPlanLineBulkController.CreateLinesResult result =
            BeatPlanLineBulkController.createLines(bp.Id, rows);

        System.assertEquals(false, result.allOk, 'mixed result is not allOk');
        System.assertEquals(1, result.failCount, 'one row should fail');
        System.assertEquals(2, result.rows.size(), 'expected per-row results for both inputs');
        System.assertEquals(1, result.rows[1].index, 'second result should carry index 1');
        System.assertEquals(false, result.rows[1].ok, 'second row should be marked failed');
        Integer linesAfter = [SELECT COUNT() FROM Beat_Plan_Line__c WHERE Beat_Plan__c = :bp.Id];
        System.assertEquals(0, linesAfter, 'rollback should leave zero saved lines');
    }
}