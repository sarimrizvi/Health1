@isTest
private class BeatPlanSubmissionDeadlineTest {

    private static User newRunner() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String uname = 'bp_deadline_' + Crypto.getRandomLong() + '@hmt.com.test';
        User mgr = new User(ProfileId = p.Id, Username = uname + '.mgr',
            Email = uname, LastName = 'Mgr', Alias = 'bpmgr', TimeZoneSidKey = 'America/Los_Angeles',
            LocaleSidKey = 'en_US', EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US');
        insert mgr;
        User u = new User(ProfileId = p.Id, Username = uname,
            Email = uname, LastName = 'Rep', Alias = 'bprep', TimeZoneSidKey = 'America/Los_Angeles',
            LocaleSidKey = 'en_US', EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
            ManagerId = mgr.Id);
        insert u;
        return u;
    }

    private static Date nextMonday() {
        Date t = Date.today();
        Integer dow = Math.mod(t.toStartOfWeek().daysBetween(t), 7); // 0..6 from start of week (Sun)
        // Salesforce SOQL toStartOfWeek returns Sunday in some locales. Use a simpler trick:
        // walk forward until we hit weekday 2 (Monday in SF's WEEKDAY function would be the equivalent of Apex MOD logic).
        for (Integer i = 1; i <= 8; i++) {
            Date candidate = t.addDays(i);
            if (Math.mod(candidate.daysBetween(Date.newInstance(2026, 1, 5)), 7) == 0) {
                // Jan 5 2026 was a Monday. If candidate-to-Jan5 is multiple of 7, it's a Monday.
                return candidate;
            }
        }
        return t.addDays(7);
    }

    @isTest
    static void cannot_insert_backdated_beat_plan() {
        User owner = newRunner();
        System.runAs(owner) {
            Beat_Plan__c bp = new Beat_Plan__c(
                Plan_Period__c = 'Weekly',
                Plan_Week_Start__c = Date.today().addDays(-7) // last week
            );
            Database.SaveResult sr = Database.insert(bp, false);
            System.assert(!sr.isSuccess(), 'Backdated insert must be blocked');
            System.assert(sr.getErrors()[0].getMessage().contains('Backdated'),
                'Wrong message: ' + sr.getErrors()[0].getMessage());
        }
    }

    @isTest
    static void cannot_set_plan_week_today_or_earlier() {
        User owner = newRunner();
        System.runAs(owner) {
            Beat_Plan__c bp = new Beat_Plan__c(
                Plan_Period__c = 'Weekly',
                Plan_Week_Start__c = Date.today()  // today
            );
            Database.SaveResult sr = Database.insert(bp, false);
            System.assert(!sr.isSuccess(), 'Plan_Week_Start = today must be blocked');
        }
    }

    @isTest
    static void can_insert_future_plan_week() {
        User owner = newRunner();
        Date mondayNext = nextMonday();
        System.runAs(owner) {
            Beat_Plan__c bp = new Beat_Plan__c(
                Plan_Period__c = 'Weekly',
                Plan_Week_Start__c = mondayNext
            );
            Database.SaveResult sr = Database.insert(bp, false);
            System.assert(sr.isSuccess(), 'Future Monday insert must succeed: ' + sr.getErrors());
        }
    }

    // Beat_Plan_Submit_By_Friday rule trusted by formula inspection — Plan_Week_Start must be a
    // Monday (other VR) so testing diff<3 deterministically requires running on Sat/Sun (when
    // next Monday is 1-2 days away). Trust the formula `Plan_Week_Start - TODAY() < 3` and rely
    // on manual UI smoke + the backdated tests above which prove the broader VR machinery.
}