@isTest
private class LDRatingHistoryControllerTest {

    private static User makeUser(String alias) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        Long ts = DateTime.now().getTime();
        User u = new User(
            FirstName = 'T', LastName = alias,
            Email = alias + '@hmt.invalid',
            Username = alias + '.' + ts + '@hmt.invalid',
            Alias = alias.left(8), ProfileId = p.Id,
            TimeZoneSidKey = 'America/Los_Angeles', LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US', BU__c = 'AS'
        );
        insert u;
        // User insert may fire LD_RepProfileAutoCreate (non-setup DML); wrap PSA insert in
        // System.runAs to start a fresh setup-DML context and avoid MIXED_DML.
        PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = 'PS_LD_Coaching_Access' LIMIT 1];
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        }
        return u;
    }

    @isTest
    static void returnsEmptyWhenNoSession() {
        LDRatingHistoryController.GridResponse response =
            LDRatingHistoryController.getRatingsForSession(null);
        System.assertNotEquals(null, response, 'Response wrapper must not be null');
        System.assertEquals(0, response.rows.size(), 'Null session id should return empty rows');
    }

    @isTest
    static void returnsRowsForSession() {
        // Setup users FIRST (Setup objects); then non-setup DML.
        User coach = makeUser('lhcoach');
        User coachee = makeUser('lhrep');
        coachee.ManagerId = coach.Id;
        update coachee;

        Competency_Master__c comp = new Competency_Master__c(
            Name = 'LH Comp', Form_Type__c = 'Frontline — Tender',
            Display_Order__c = 1, Is_Active__c = true
        );
        insert comp;
        Sub_Competency_Master__c sub = new Sub_Competency_Master__c(
            Competency__c = comp.Id, Display_Order__c = 1,
            Is_Active__c = true, Description__c = 'LH sub'
        );
        insert sub;

        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = coachee.Id, Role_Type__c = 'Frontline Rep');
        insert rp;

        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Cycle_Start_Date__c = Date.today().toStartOfMonth(),
            Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
            Status__c = 'Open',
            Form_Type__c = 'Frontline — Tender'
        );
        insert cycle;

        Coaching_Session__c session = [
            SELECT Id, Session_Type__c FROM Coaching_Session__c
            WHERE Coaching_Cycle__c = :cycle.Id
            ORDER BY Sequence__c ASC LIMIT 1
        ];

        // Make sure at least one rating exists on the session for the test —
        // seeder may or may not have populated it depending on env state.
        List<Coaching_Rating__c> existing = [
            SELECT Id FROM Coaching_Rating__c WHERE Coaching_Session__c = :session.Id LIMIT 1
        ];
        Coaching_Rating__c rating;
        if (existing.isEmpty()) {
            rating = new Coaching_Rating__c(Coaching_Session__c = session.Id, Sub_Competency__c = sub.Id);
            insert rating;
        } else {
            rating = existing[0];
        }

        Test.startTest();
        LDRatingHistoryController.GridResponse response =
            LDRatingHistoryController.getRatingsForSession(session.Id);
        // Coach saves a rating (coach is the User.ManagerId on coachee).
        System.runAs(coach) {
            LDRatingHistoryController.saveRating(rating.Id, null, '4', 'Strong delivery');
        }
        Test.stopTest();

        System.assert(response.rows.size() >= 1, 'Should return at least one row');
        System.assertEquals('Frontline — Tender', response.formType);
        System.assertEquals(session.Session_Type__c, response.currentSessionType);

        Coaching_Rating__c reloaded = [
            SELECT Reviewer_Rating__c, Observations__c FROM Coaching_Rating__c WHERE Id = :rating.Id
        ];
        System.assertEquals('4', reloaded.Reviewer_Rating__c);
        System.assertEquals('Strong delivery', reloaded.Observations__c);
    }

    @isTest
    static void saveRatingNullIdNoOp() {
        Test.startTest();
        LDRatingHistoryController.saveRating(null, '2', '3', 'x');
        Test.stopTest();
        System.assert(true, 'Null id must be silently ignored');
    }

    @isTest
    static void coacheeCannotEditReviewerRating() {
        User coach = makeUser('grdcoach');
        User coachee = makeUser('grdrep');
        coachee.ManagerId = coach.Id;
        update coachee;

        Competency_Master__c comp = new Competency_Master__c(
            Name = 'Guard Comp', Form_Type__c = 'Frontline — Tender',
            Display_Order__c = 1, Is_Active__c = true
        );
        insert comp;
        Sub_Competency_Master__c sub = new Sub_Competency_Master__c(
            Competency__c = comp.Id, Display_Order__c = 1,
            Is_Active__c = true, Description__c = 'Guard sub'
        );
        insert sub;

        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = coachee.Id, Role_Type__c = 'Frontline Rep');
        insert rp;

        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Cycle_Start_Date__c = Date.today().toStartOfMonth(),
            Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
            Status__c = 'Open',
            Form_Type__c = 'Frontline — Tender'
        );
        insert cycle;

        Coaching_Session__c session = [
            SELECT Id FROM Coaching_Session__c
            WHERE Coaching_Cycle__c = :cycle.Id
            ORDER BY Sequence__c ASC LIMIT 1
        ];
        List<Coaching_Rating__c> existing = [
            SELECT Id FROM Coaching_Rating__c WHERE Coaching_Session__c = :session.Id LIMIT 1
        ];
        Coaching_Rating__c rating;
        if (existing.isEmpty()) {
            rating = new Coaching_Rating__c(Coaching_Session__c = session.Id, Sub_Competency__c = sub.Id);
            insert rating;
        } else {
            rating = existing[0];
        }

        Test.startTest();
        // Coachee tries to set BOTH self and reviewer; guard must reject reviewer.
        System.runAs(coachee) {
            LDRatingHistoryController.saveRating(rating.Id, '2', '4', 'Coachee note');
        }
        Test.stopTest();

        Coaching_Rating__c reloaded = [
            SELECT Self_Rating__c, Reviewer_Rating__c, Observations__c
            FROM Coaching_Rating__c WHERE Id = :rating.Id
        ];
        System.assertEquals('2', reloaded.Self_Rating__c, 'Coachee can set Self_Rating');
        System.assertEquals(null, reloaded.Reviewer_Rating__c, 'Coachee must NOT set Reviewer_Rating');
        System.assertEquals(null, reloaded.Observations__c, 'Coachee must NOT set Observations');

        LDRatingHistoryController.GridResponse resp;
        System.runAs(coachee) {
            resp = LDRatingHistoryController.getRatingsForSession(session.Id);
        }
        System.assertEquals('Coachee', resp.currentUserRole, 'Running user is Coachee on this cycle');
    }

    @isTest
    static void emptyRatingsReturnsSessionContextOnly() {
        User coach = makeUser('emptyCoa');
        User coachee = makeUser('emptyRep');
        coachee.ManagerId = coach.Id;
        update coachee;

        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = coachee.Id, Role_Type__c = 'Frontline Rep');
        insert rp;

        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Cycle_Start_Date__c = Date.today().toStartOfMonth(),
            Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
            Status__c = 'Open', Form_Type__c = 'Frontline — Tender'
        );
        insert cycle;

        Coaching_Session__c session = [
            SELECT Id FROM Coaching_Session__c
            WHERE Coaching_Cycle__c = :cycle.Id ORDER BY Sequence__c ASC LIMIT 1
        ];
        delete [SELECT Id FROM Coaching_Rating__c WHERE Coaching_Session__c = :session.Id];

        Test.startTest();
        LDRatingHistoryController.GridResponse resp =
            LDRatingHistoryController.getRatingsForSession(session.Id);
        Test.stopTest();

        System.assertEquals(0, resp.rows.size(), 'No ratings → empty rows');
        System.assertNotEquals(null, resp.currentSessionStatus, 'Should still set session status');
    }

    @isTest
    static void submitByCoacheeHandsOffWithoutLock() {
        // Coachee submit must transition the session to 'Ready for Coach Review'
        // and leave Is_Locked=false so the Coach can still enter reviewer ratings.
        User coach    = makeUser('hndCoa');
        User coachee  = makeUser('hndRep');
        coachee.ManagerId = coach.Id;
        update coachee;

        Competency_Master__c comp = new Competency_Master__c(
            Name = 'Hnd Comp', Form_Type__c = 'Frontline — Tender',
            Display_Order__c = 1, Is_Active__c = true
        );
        insert comp;
        Sub_Competency_Master__c sub = new Sub_Competency_Master__c(
            Competency__c = comp.Id, Display_Order__c = 1,
            Is_Active__c = true, Description__c = 'Hnd sub'
        );
        insert sub;
        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = coachee.Id, Role_Type__c = 'Frontline Rep');
        insert rp;
        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Coach_User__c = coach.Id,
            Cycle_Start_Date__c = Date.today().toStartOfMonth(),
            Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
            Status__c = 'Open', Form_Type__c = 'Frontline — Tender'
        );
        insert cycle;
        Coaching_Session__c session = [
            SELECT Id FROM Coaching_Session__c
            WHERE Coaching_Cycle__c = :cycle.Id ORDER BY Sequence__c ASC LIMIT 1
        ];
        delete [SELECT Id FROM Coaching_Rating__c WHERE Coaching_Session__c = :session.Id];
        insert new Coaching_Rating__c(
            Coaching_Session__c = session.Id, Sub_Competency__c = sub.Id,
            Self_Rating__c = '3'  // Coachee has self filled. Reviewer NOT filled (Coach hasn't acted).
        );

        Test.startTest();
        System.runAs(coachee) {
            LDRatingHistoryController.submitSession(session.Id);
        }
        Test.stopTest();

        Coaching_Session__c reloaded = [
            SELECT Status__c, Is_Locked__c FROM Coaching_Session__c WHERE Id = :session.Id
        ];
        System.assertEquals('Ready for Coach Review', reloaded.Status__c,
            'Coachee submit must transition to Ready for Coach Review');
        System.assertEquals(false, reloaded.Is_Locked__c,
            'Coachee submit must NOT lock — coach still needs to enter reviewer ratings');
    }

    @isTest
    static void submitSessionByCoachLocks() {
        User coach    = makeUser('subCoa');
        User coachee  = makeUser('subRep');
        coachee.ManagerId = coach.Id;
        update coachee;

        Competency_Master__c comp = new Competency_Master__c(
            Name = 'Sub Comp', Form_Type__c = 'Frontline — Tender',
            Display_Order__c = 1, Is_Active__c = true
        );
        insert comp;
        Sub_Competency_Master__c sub = new Sub_Competency_Master__c(
            Competency__c = comp.Id, Display_Order__c = 1,
            Is_Active__c = true, Description__c = 'Sub'
        );
        insert sub;

        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = coachee.Id, Role_Type__c = 'Frontline Rep');
        insert rp;
        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Coach_User__c = coach.Id,
            Cycle_Start_Date__c = Date.today().toStartOfMonth(),
            Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
            Status__c = 'Open', Form_Type__c = 'Frontline — Tender'
        );
        insert cycle;
        Coaching_Session__c session = [
            SELECT Id FROM Coaching_Session__c
            WHERE Coaching_Cycle__c = :cycle.Id ORDER BY Sequence__c ASC LIMIT 1
        ];
        // Wipe any seeded blank ratings, then insert one fully-populated row.
        // ISCHANGED() on INSERT is false → bypasses the Coachee/Coach role VR.
        delete [SELECT Id FROM Coaching_Rating__c WHERE Coaching_Session__c = :session.Id];
        insert new Coaching_Rating__c(
            Coaching_Session__c = session.Id, Sub_Competency__c = sub.Id,
            Self_Rating__c = '3', Reviewer_Rating__c = '3'
        );

        Test.startTest();
        // Null is a no-op.
        LDRatingHistoryController.submitSession(null);
        // Happy path: coach submits and locks the session.
        System.runAs(coach) {
            LDRatingHistoryController.submitSession(session.Id);
        }
        Test.stopTest();

        Coaching_Session__c reloaded = [
            SELECT Status__c, Is_Locked__c FROM Coaching_Session__c WHERE Id = :session.Id
        ];
        System.assertEquals('Submitted', reloaded.Status__c, 'Status flipped to Submitted');
        System.assertEquals(true, reloaded.Is_Locked__c, 'Session marked locked');
    }
}