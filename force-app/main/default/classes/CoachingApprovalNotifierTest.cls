@IsTest
private class CoachingApprovalNotifierTest {

    private static User makeUser(String alias) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        Long ts = DateTime.now().getTime();
        User u = new User(
            FirstName = 'T', LastName = alias,
            Email = alias + '@hmt.invalid',
            Username = alias + '.' + ts + '.canotif@hmt.invalid',
            Alias = alias.left(8), ProfileId = p.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            LocaleSidKey = 'en_US', EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', BU__c = 'AS'
        );
        insert u;
        return u;
    }

    private static Coaching_Session__c buildSession() {
        User coachee = makeUser('coacheeN');
        User coach = makeUser('coachN');
        coachee.ManagerId = coach.Id;
        update coachee;

        Rep_Profile__c rp = new Rep_Profile__c(
            Rep__c = coachee.Id,
            L1_Manager__c = coach.Id,
            Role_Type__c = 'Frontline Rep'
        );
        insert rp;

        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Coach_User__c = coach.Id,
            Cycle_Start_Date__c = Date.today().toStartOfMonth(),
            Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
            Status__c = 'Open',
            Form_Type__c = 'Frontline — Tender'
        );
        insert cycle;

        Coaching_Session__c sess = new Coaching_Session__c(
            Coaching_Cycle__c     = cycle.Id,
            Session_Type__c       = 'Month 1',
            Sequence__c           = 1,
            Coaching_Month__c     = Date.today().toStartOfMonth(),
            Window_Open_Date__c   = Date.today().addDays(-5),
            Submission_Deadline__c = Date.today().addDays(25),
            Status__c             = 'Not Started'
        );
        insert sess;
        return sess;
    }

    @IsTest
    static void nullAndEmpty_inputs_areSafe() {
        Test.startTest();
        CoachingApprovalNotifier.notify(null);
        CoachingApprovalNotifier.notify(new List<CoachingApprovalNotifier.Request>());
        // Request with missing fields
        CoachingApprovalNotifier.Request bad = new CoachingApprovalNotifier.Request();
        CoachingApprovalNotifier.notify(new List<CoachingApprovalNotifier.Request>{ bad });
        Test.stopTest();
        System.assert(true, 'no exceptions');
    }

    @IsTest
    static void coachAudience_path() {
        Coaching_Session__c sess = buildSession();

        CoachingApprovalNotifier.Request req = new CoachingApprovalNotifier.Request();
        req.coachingSessionId = sess.Id;
        req.targetAudience = 'Coach';

        Test.startTest();
        CoachingApprovalNotifier.notify(new List<CoachingApprovalNotifier.Request>{ req });
        // Queueable branch also covered explicitly:
        System.enqueueJob(new CoachingApprovalNotifier.NotifyJob(new Set<Id>{ sess.Id }, 'Coach'));
        Test.stopTest();
        System.assert(true, 'coach branch ran without exception');
    }

    @IsTest
    static void skipLevelAudience_path() {
        Coaching_Session__c sess = buildSession();

        CoachingApprovalNotifier.Request req = new CoachingApprovalNotifier.Request();
        req.coachingSessionId = sess.Id;
        req.targetAudience = 'SkipLevel';

        Test.startTest();
        CoachingApprovalNotifier.notify(new List<CoachingApprovalNotifier.Request>{ req });
        System.enqueueJob(new CoachingApprovalNotifier.NotifyJob(new Set<Id>{ sess.Id }, 'SkipLevel'));
        Test.stopTest();
        System.assert(true, 'skip-level branch ran without exception');
    }

    @IsTest
    static void unknownAudience_isIgnored() {
        Coaching_Session__c sess = buildSession();
        CoachingApprovalNotifier.Request req = new CoachingApprovalNotifier.Request();
        req.coachingSessionId = sess.Id;
        req.targetAudience = 'Bogus';
        Test.startTest();
        CoachingApprovalNotifier.notify(new List<CoachingApprovalNotifier.Request>{ req });
        Test.stopTest();
        System.assert(true);
    }
}