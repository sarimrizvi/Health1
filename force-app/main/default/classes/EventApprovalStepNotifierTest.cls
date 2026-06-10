@isTest
private class EventApprovalStepNotifierTest {

    @isTest
    static void nullAndEmpty_inputs_areSafe() {
        Test.startTest();
        EventApprovalStepNotifier.notifyCurrentApprover(null);
        EventApprovalStepNotifier.notifyCurrentApprover(new List<EventApprovalStepNotifier.Request>());
        Test.stopTest();
    }

    @isTest
    static void real_workitem_path() {
        Profile p = [SELECT Id FROM Profile WHERE Name='Standard User' LIMIT 1];
        User mgr = new User(FirstName='Evt', LastName='Mgr', Email='evt.mgr@x.com',
            Username='evt.mgr.notifier@x.com.invalid', Alias='evtmgr',
            ProfileId=p.Id, TimeZoneSidKey='Asia/Kolkata', LocaleSidKey='en_IN',
            EmailEncodingKey='UTF-8', LanguageLocaleKey='en_US', IsActive=true);
        insert mgr;
        User rep = new User(FirstName='Evt', LastName='Rep', Email='evt.rep@x.com',
            Username='evt.rep.notifier@x.com.invalid', Alias='evtrep',
            ProfileId=p.Id, TimeZoneSidKey='Asia/Kolkata', LocaleSidKey='en_IN',
            EmailEncodingKey='UTF-8', LanguageLocaleKey='en_US', IsActive=true,
            ManagerId=mgr.Id);
        insert rep;

        Event__c e;
        System.runAs(rep) {
            e = new Event__c(
                Event_Name__c = 'Notif Probe',
                Type__c = 'Healthium Awareness Program',
                Start_Date__c = Date.today().addDays(30),
                End_Date__c = Date.today().addDays(30),
                Approximate_Attendees__c = 50,
                Sponsorship_Charges_Budget_Cost__c = 1000,
                Status__c = 'Draft',
                Hospital_Other__c = 'Test',
                Main_Surgeon_Other__c = 'Surgeon',
                Pending_Approval_Step__c = 'L1'
            );
            insert e;
            Approval.ProcessSubmitRequest req = new Approval.ProcessSubmitRequest();
            req.setObjectId(e.Id);
            req.setComments('test');
            try { Approval.process(req); } catch (Exception ignored) {}
        }

        EventApprovalStepNotifier.Request er = new EventApprovalStepNotifier.Request();
        er.eventId = e.Id;
        Test.startTest();
        EventApprovalStepNotifier.notifyCurrentApprover(new List<EventApprovalStepNotifier.Request>{ er });
        EventApprovalStepNotifier.notifyCurrentApprover(new List<EventApprovalStepNotifier.Request>{ er });
        System.enqueueJob(new EventApprovalStepNotifier.NotifyJob(new Set<Id>{ e.Id }));
        Test.stopTest();
    }
}