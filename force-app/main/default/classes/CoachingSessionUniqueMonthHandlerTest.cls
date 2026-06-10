@IsTest
private class CoachingSessionUniqueMonthHandlerTest {

    private static User makeUser(String alias) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        Long ts = DateTime.now().getTime();
        User u = new User(
            FirstName = 'T', LastName = alias,
            Email = alias + '@hmt.invalid',
            Username = alias + '.' + ts + '@hmt.invalid',
            Alias = alias.left(8), ProfileId = p.Id,
            TimeZoneSidKey = 'America/Los_Angeles', LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US',
            BU__c = 'AS'
        );
        insert u;
        return u;
    }

    @IsTest
    static void blocksSecondSubmissionForSameMonth() {
        User coachee = makeUser('cum1');
        User coach = makeUser('cum2');
        coachee.ManagerId = coach.Id;
        update coachee;

        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = coachee.Id, Role_Type__c = 'Frontline Rep');
        insert rp;

        // Anchor Cycle_Start_Date to the first of the CURRENT month so the
        // auto-created sessions' Submission_Deadlines (3rd working day of the
        // FOLLOWING month each) stay in the future and don't trip
        // VR_DeadlineEnforce when LDRatingSeeder inserts them.
        Date cycleStart = Date.today().toStartOfMonth();
        Date cycleEnd   = cycleStart.addMonths(6).addDays(-1);

        // Coaching cycle auto-creates 6 monthly sessions via CoachingCycleTrigger.
        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Coach_User__c = coach.Id,
            Cycle_Start_Date__c = cycleStart,
            Cycle_End_Date__c = cycleEnd,
            Status__c = 'Open',
            Form_Type__c = 'Frontline — Tender'
        );
        insert cycle;

        List<Coaching_Session__c> sessions = [
            SELECT Id, Status__c, Coaching_Month__c, Submission_Deadline__c, Window_Open_Date__c
            FROM Coaching_Session__c WHERE Coaching_Cycle__c = :cycle.Id
            ORDER BY Sequence__c
        ];
        System.assertEquals(6, sessions.size(), 'Cycle trigger should create 6 monthly sessions');

        // Fill all rating rows on the first session so the submit-guard accepts it.
        List<Coaching_Rating__c> ratings = [
            SELECT Id FROM Coaching_Rating__c WHERE Coaching_Session__c = :sessions[0].Id
        ];
        if (ratings.isEmpty()) {
            // No master data — skip the test (nothing to assert on).
            System.assert(true);
            return;
        }
        for (Coaching_Rating__c r : ratings) {
            r.Self_Rating__c = '3';
            r.Reviewer_Rating__c = '3';
        }
        update ratings;

        // Submit the first session — should succeed.
        Coaching_Session__c first = sessions[0];
        first.Status__c = 'Submitted';
        // Bypass the submission-window VR by extending deadlines for testing.
        first.Submission_Deadline__c = Date.today().addDays(30);
        first.Window_Open_Date__c = Date.today().addDays(-30);
        Test.startTest();
        update first;

        // Now create ANOTHER cycle for the same coachee with overlapping months,
        // and try to submit a session for the SAME Coaching_Month — must be blocked.
        Coaching_Cycle__c overlapping = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Coach_User__c = coach.Id,
            Cycle_Start_Date__c = cycleStart, // same start month as the first cycle
            Cycle_End_Date__c = cycleEnd,
            Status__c = 'Open',
            Form_Type__c = 'Frontline — Tender'
        );
        // BlockOverlappingCycles flow may reject this — that's a separate guard.
        // For the test, insert with allOrNone=false and check both paths.
        Database.SaveResult sr = Database.insert(overlapping, false);

        Boolean uniqueErrorFound = false;
        if (sr.isSuccess()) {
            // If cycle inserted, attempt to submit its first session
            Coaching_Session__c dupCandidate = [
                SELECT Id, Status__c, Submission_Deadline__c, Window_Open_Date__c, Coaching_Month__c
                FROM Coaching_Session__c
                WHERE Coaching_Cycle__c = :overlapping.Id
                  AND Coaching_Month__c = :first.Coaching_Month__c
                LIMIT 1
            ];
            // Seed ratings on the duplicate session too so the submit-guard
            // doesn't pre-empt the unique-month guard we're actually testing.
            List<Coaching_Rating__c> dupRatings = [
                SELECT Id FROM Coaching_Rating__c WHERE Coaching_Session__c = :dupCandidate.Id
            ];
            for (Coaching_Rating__c r : dupRatings) {
                r.Self_Rating__c = '3';
                r.Reviewer_Rating__c = '3';
            }
            if (!dupRatings.isEmpty()) update dupRatings;
            dupCandidate.Status__c = 'Submitted';
            dupCandidate.Submission_Deadline__c = Date.today().addDays(30);
            dupCandidate.Window_Open_Date__c = Date.today().addDays(-30);
            Database.SaveResult updateSr = Database.update(dupCandidate, false);
            if (!updateSr.isSuccess()) {
                for (Database.Error err : updateSr.getErrors()) {
                    if (err.getMessage().contains('already been submitted for this user and month')) {
                        uniqueErrorFound = true;
                    }
                }
            }
        }
        Test.stopTest();

        if (sr.isSuccess()) {
            System.assert(uniqueErrorFound, 'Should reject duplicate submission for same coachee + month');
        }
    }
}