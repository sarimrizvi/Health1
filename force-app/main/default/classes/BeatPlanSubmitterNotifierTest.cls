@isTest
private class BeatPlanSubmitterNotifierTest {

    @isTest static void no_op_on_empty_input() {
        Test.startTest();
        BeatPlanSubmitterNotifier.notifySubmitter(null);
        BeatPlanSubmitterNotifier.notifySubmitter(new List<BeatPlanSubmitterNotifier.Request>());
        // Also send a Request with null id (filter branch)
        BeatPlanSubmitterNotifier.Request blank = new BeatPlanSubmitterNotifier.Request();
        BeatPlanSubmitterNotifier.notifySubmitter(new List<BeatPlanSubmitterNotifier.Request>{ blank });
        Test.stopTest();
    }

    @isTest static void approved_path() {
        Profile p = [SELECT Id FROM Profile WHERE Name='Standard User' LIMIT 1];
        User rep = new User(FirstName='BP', LastName='SubA', Email='bp.suba@x.com',
            Username='bp.suba.submitter@x.com.invalid', Alias='bpsa',
            ProfileId=p.Id, TimeZoneSidKey='Asia/Kolkata', LocaleSidKey='en_IN',
            EmailEncodingKey='UTF-8', LanguageLocaleKey='en_US', IsActive=true);
        insert rep;

        Beat_Plan__c bp;
        System.runAs(rep) {
            bp = new Beat_Plan__c(Plan_Period__c='Weekly', Plan_Week_Start__c=Date.today().toStartOfWeek().addDays(8));
            insert bp;
        }
        // System-context status flip
        bp.Status__c = 'Approved';
        update bp;

        BeatPlanSubmitterNotifier.Request r = new BeatPlanSubmitterNotifier.Request();
        r.beatPlanId = bp.Id;
        Test.startTest();
        BeatPlanSubmitterNotifier.notifySubmitter(new List<BeatPlanSubmitterNotifier.Request>{ r });
        // Drive Queueable.execute branch
        System.enqueueJob(new BeatPlanSubmitterNotifier.NotifyJob(new Set<Id>{ bp.Id }));
        Test.stopTest();
    }

    @isTest static void rejected_path_with_and_without_comments() {
        Profile p = [SELECT Id FROM Profile WHERE Name='Standard User' LIMIT 1];
        User rep = new User(FirstName='BP', LastName='SubR', Email='bp.subr@x.com',
            Username='bp.subr.submitter@x.com.invalid', Alias='bpsr',
            ProfileId=p.Id, TimeZoneSidKey='Asia/Kolkata', LocaleSidKey='en_IN',
            EmailEncodingKey='UTF-8', LanguageLocaleKey='en_US', IsActive=true);
        insert rep;

        Beat_Plan__c bp1;
        Beat_Plan__c bp2;
        System.runAs(rep) {
            bp1 = new Beat_Plan__c(Plan_Period__c='Weekly', Plan_Week_Start__c=Date.today().toStartOfWeek().addDays(8));
            insert bp1;
            bp2 = new Beat_Plan__c(Plan_Period__c='Weekly', Plan_Week_Start__c=Date.today().toStartOfWeek().addDays(15));
            insert bp2;
        }
        bp1.Status__c = 'Rejected';
        bp1.Approval_Comments__c = 'Please re-plan Tue/Wed.';
        update bp1;
        bp2.Status__c = 'Rejected'; // no comments
        update bp2;

        BeatPlanSubmitterNotifier.Request r1 = new BeatPlanSubmitterNotifier.Request();
        r1.beatPlanId = bp1.Id;
        BeatPlanSubmitterNotifier.Request r2 = new BeatPlanSubmitterNotifier.Request();
        r2.beatPlanId = bp2.Id;

        Test.startTest();
        BeatPlanSubmitterNotifier.notifySubmitter(new List<BeatPlanSubmitterNotifier.Request>{ r1, r2 });
        Test.stopTest();
    }

    @isTest static void ignores_non_final_status() {
        Profile p = [SELECT Id FROM Profile WHERE Name='Standard User' LIMIT 1];
        User rep = new User(FirstName='BP', LastName='SubN', Email='bp.subn@x.com',
            Username='bp.subn.submitter@x.com.invalid', Alias='bpsn',
            ProfileId=p.Id, TimeZoneSidKey='Asia/Kolkata', LocaleSidKey='en_IN',
            EmailEncodingKey='UTF-8', LanguageLocaleKey='en_US', IsActive=true);
        insert rep;

        Beat_Plan__c bp;
        System.runAs(rep) {
            bp = new Beat_Plan__c(Plan_Period__c='Weekly', Plan_Week_Start__c=Date.today().toStartOfWeek().addDays(8));
            insert bp;
        }
        // Status is Draft — should be skipped by processNow's guard.
        BeatPlanSubmitterNotifier.Request r = new BeatPlanSubmitterNotifier.Request();
        r.beatPlanId = bp.Id;
        Test.startTest();
        BeatPlanSubmitterNotifier.notifySubmitter(new List<BeatPlanSubmitterNotifier.Request>{ r });
        Test.stopTest();
    }
}