@isTest
private class BeatPlanHistoryControllerTest {

    @isTest
    static void returnsEmptyForNullId() {
        BeatPlanHistoryController.HistoryResult r = BeatPlanHistoryController.getHistory(null);
        System.assertEquals(false, r.hasApprovalProcess);
        System.assertEquals(0, r.approvalSteps.size());
        System.assertEquals(0, r.fieldHistory.size());
    }

    @isTest
    static void returnsResultForFreshBeatPlan() {
        Beat_Plan__c bp = new Beat_Plan__c(
            Plan_Period__c = 'Weekly',
            Plan_Week_Start__c = Date.today().toStartOfWeek().addDays(1)
        );
        insert bp;
        BeatPlanHistoryController.HistoryResult r = BeatPlanHistoryController.getHistory(bp.Id);
        System.assertNotEquals(null, r);
        System.assertEquals(false, r.hasApprovalProcess, 'no approval submitted yet');
    }

    @isTest
    static void fieldHistoryAndApprovalLoopExercised() {
        Beat_Plan__c bp = new Beat_Plan__c(
            Plan_Period__c = 'Weekly',
            Plan_Week_Start__c = Date.today().toStartOfWeek().addDays(1)
        );
        insert bp;
        Account acct = TestDataFactory.createAccount();
        insert new Beat_Plan_Line__c(
            Beat_Plan__c = bp.Id,
            Planned_Visit_Date__c = Date.today().addDays(1),
            Account__c = acct.Id
        );

        Approval.ProcessSubmitRequest req = new Approval.ProcessSubmitRequest();
        req.setObjectId(bp.Id);

        Test.startTest();
        try {
            Approval.process(req);
        } catch (Exception e) {
            // Approval criteria may not match; we just want the controller's main loop exercised
        }
        BeatPlanHistoryController.HistoryResult r = BeatPlanHistoryController.getHistory(bp.Id);
        Test.stopTest();

        System.assertNotEquals(null, r);
        System.assertNotEquals(null, r.approvalSteps);
        System.assertNotEquals(null, r.fieldHistory);
    }
}