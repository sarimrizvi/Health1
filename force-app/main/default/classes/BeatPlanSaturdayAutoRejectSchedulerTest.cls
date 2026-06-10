@isTest
private class BeatPlanSaturdayAutoRejectSchedulerTest {

    @isTest
    static void rejects_submitted_weekly_plan_for_target_week() {
        // Pick a Monday safely in the future (10+ days out) so all VRs pass
        Date targetMonday = nextMonday(Date.today().addDays(10));
        User rep = makeRepUserWithManager();
        Beat_Plan__c bp = makeSubmittedWeeklyPlanFor(rep, targetMonday);

        System.assertEquals('Submitted', refresh(bp).Status__c, 'Pre: plan must be Submitted');

        Test.startTest();
        BeatPlanSaturdayAutoRejectScheduler.rejectStalePlansForWeek(targetMonday);
        Test.stopTest();

        Beat_Plan__c after = refresh(bp);
        System.assertEquals('Rejected', after.Status__c, 'Status should flip to Rejected');
        System.assert(after.Approval_Comments__c != null &&
            after.Approval_Comments__c.contains('Auto-rejected'),
            'Approval_Comments__c stamped');
    }

    @isTest
    static void leaves_other_plans_alone() {
        Date inScopeMonday  = nextMonday(Date.today().addDays(10));
        Date outScopeMonday = inScopeMonday.addDays(7);  // following week — out of scope
        User rep = makeRepUserWithManager();

        Beat_Plan__c outOfScope = makeSubmittedWeeklyPlanFor(rep, outScopeMonday);
        Beat_Plan__c approved = makeSubmittedWeeklyPlanFor(rep, inScopeMonday);
        approved.Status__c = 'Approved';
        update approved;

        Test.startTest();
        BeatPlanSaturdayAutoRejectScheduler.rejectStalePlansForWeek(inScopeMonday);
        Test.stopTest();

        System.assertEquals('Submitted', refresh(outOfScope).Status__c, 'Out-of-scope untouched');
        System.assertEquals('Approved', refresh(approved).Status__c, 'Already-approved untouched');
    }

    @isTest
    static void schedulable_execute_runs_without_error() {
        Test.startTest();
        new BeatPlanSaturdayAutoRejectScheduler().execute(null);
        Test.stopTest();
    }

    @isTest
    static void rejects_plan_with_pending_approval_workitem() {
        Date targetMonday = nextMonday(Date.today().addDays(10));
        User rep = makeRepUserWithManager();

        // Create plan as Draft, then submit through the approval framework so a
        // ProcessInstanceWorkitem actually exists for the scheduler to reject.
        Beat_Plan__c bp;
        System.runAs(rep) {
            bp = new Beat_Plan__c(
                Plan_Period__c = 'Weekly',
                Plan_Week_Start__c = targetMonday,
                Status__c = 'Draft'
            );
            insert bp;
            Approval.ProcessSubmitRequest sub = new Approval.ProcessSubmitRequest();
            sub.setObjectId(bp.Id);
            sub.setSubmitterId(rep.Id);
            try {
                Approval.process(sub);
            } catch (Exception e) {
                // Approval framework may need configured approvers; skip if unavailable in test
                return;
            }
        }
        Beat_Plan__c before = refresh(bp);
        if (before.Status__c != 'Submitted') return; // framework didn't transition; skip

        Test.startTest();
        BeatPlanSaturdayAutoRejectScheduler.rejectStalePlansForWeek(targetMonday);
        Test.stopTest();

        Beat_Plan__c after = refresh(bp);
        System.assertEquals('Rejected', after.Status__c, 'Framework-rejected via scheduler');
        System.assert(after.Approval_Comments__c != null &&
            after.Approval_Comments__c.contains('Auto-rejected'),
            'Approval_Comments stamped on framework path');
    }

    // ----- helpers -----

    private static Date nextMonday(Date fromDate) {
        Date d = fromDate;
        while (DateTime.newInstance(d, Time.newInstance(0,0,0,0)).format('EEEE') != 'Monday') {
            d = d.addDays(1);
        }
        return d;
    }

    private static User makeRepUserWithManager() {
        Profile p = [SELECT Id FROM Profile WHERE Name='Standard User' LIMIT 1];
        String stamp = String.valueOf(DateTime.now().getTime());
        User mgr = new User(
            FirstName='M', LastName='Mgr'+stamp, Alias='m'+stamp.right(5),
            Email='mgr'+stamp+'@example.invalid', Username='mgr'+stamp+'@hmt.invalid',
            EmailEncodingKey='UTF-8', LanguageLocaleKey='en_US',
            LocaleSidKey='en_IN', TimeZoneSidKey='Asia/Kolkata', ProfileId=p.Id
        );
        insert mgr;
        User rep = new User(
            FirstName='R', LastName='Rep'+stamp, Alias='r'+stamp.right(5),
            Email='rep'+stamp+'@example.invalid', Username='rep'+stamp+'@hmt.invalid',
            EmailEncodingKey='UTF-8', LanguageLocaleKey='en_US',
            LocaleSidKey='en_IN', TimeZoneSidKey='Asia/Kolkata', ProfileId=p.Id,
            ManagerId=mgr.Id
        );
        insert rep;
        return rep;
    }

    private static Beat_Plan__c makeSubmittedWeeklyPlanFor(User rep, Date weekStart) {
        Beat_Plan__c bp;
        System.runAs(rep) {
            bp = new Beat_Plan__c(
                Plan_Period__c = 'Weekly',
                Plan_Week_Start__c = weekStart,
                Status__c = 'Submitted'
            );
            insert bp;
        }
        return bp;
    }

    private static Beat_Plan__c refresh(Beat_Plan__c bp) {
        return [SELECT Id, Status__c, Approval_Comments__c FROM Beat_Plan__c WHERE Id=:bp.Id];
    }
}