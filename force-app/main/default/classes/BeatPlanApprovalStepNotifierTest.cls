@isTest
private class BeatPlanApprovalStepNotifierTest {
    @isTest static void no_op_on_empty_input() {
        Test.startTest();
        BeatPlanApprovalStepNotifier.notifyCurrentApprover(null);
        BeatPlanApprovalStepNotifier.notifyCurrentApprover(new List<BeatPlanApprovalStepNotifier.Request>());
        Test.stopTest();
    }

    @isTest static void real_workitem_full_path() {
        Profile p = [SELECT Id FROM Profile WHERE Name='Standard User' LIMIT 1];
        User mgr = new User(FirstName='BP', LastName='ApprMgr', Email='bp.apprmgr@x.com',
            Username='bp.apprmgr.notifier@x.com.invalid', Alias='bpamgr',
            ProfileId=p.Id, TimeZoneSidKey='Asia/Kolkata', LocaleSidKey='en_IN',
            EmailEncodingKey='UTF-8', LanguageLocaleKey='en_US', IsActive=true);
        insert mgr;
        User rep = new User(FirstName='BP', LastName='ApprRep', Email='bp.apprrep@x.com',
            Username='bp.apprrep.notifier@x.com.invalid', Alias='bparep',
            ProfileId=p.Id, TimeZoneSidKey='Asia/Kolkata', LocaleSidKey='en_IN',
            EmailEncodingKey='UTF-8', LanguageLocaleKey='en_US', IsActive=true,
            ManagerId=mgr.Id);
        insert rep;

        Beat_Plan__c bp;
        System.runAs(rep) {
            bp = new Beat_Plan__c(Plan_Period__c='Weekly', Plan_Week_Start__c=Date.today().toStartOfWeek().addDays(1));
            insert bp;
            Approval.ProcessSubmitRequest req = new Approval.ProcessSubmitRequest();
            req.setObjectId(bp.Id);
            req.setComments('test');
            try { Approval.process(req); } catch (Exception ignored) {}
        }

        BeatPlanApprovalStepNotifier.Request r = new BeatPlanApprovalStepNotifier.Request();
        r.beatPlanId = bp.Id;
        Test.startTest();
        BeatPlanApprovalStepNotifier.notifyCurrentApprover(new List<BeatPlanApprovalStepNotifier.Request>{ r });
        BeatPlanApprovalStepNotifier.notifyCurrentApprover(new List<BeatPlanApprovalStepNotifier.Request>{ r });
        System.enqueueJob(new BeatPlanApprovalStepNotifier.NotifyJob(new Set<Id>{ bp.Id }));
        Test.stopTest();
    }
}