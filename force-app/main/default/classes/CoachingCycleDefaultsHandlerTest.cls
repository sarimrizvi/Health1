@IsTest
private class CoachingCycleDefaultsHandlerTest {

    private static User makeUser(String alias, String bu) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        Long ts = DateTime.now().getTime();
        User u = new User(
            FirstName = 'Test', LastName = alias,
            Email = alias + '@hmt.invalid',
            Username = alias + '.' + ts + '@hmt.invalid',
            Alias = alias.left(8), ProfileId = p.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            LocaleSidKey = 'en_US', EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', BU__c = bu
        );
        insert u;
        return u;
    }

    @IsTest
    static void autoPopulatesRepProfileAndBU() {
        User coachee = makeUser('coachee', 'AS');
        User coach = makeUser('coach', 'AS');
        coachee.ManagerId = coach.Id;
        update coachee;

        Rep_Profile__c rp = new Rep_Profile__c(
            Rep__c = coachee.Id,
            L1_Manager__c = coach.Id,
            Role_Type__c = 'Frontline Rep'
        );
        insert rp;

        Test.startTest();
        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Cycle_Start_Date__c = Date.today().toStartOfMonth(),
            Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
            Status__c = 'Open',
            Form_Type__c = 'Frontline — Tender'
        );
        insert cycle;
        Test.stopTest();

        Coaching_Cycle__c reloaded = [
            SELECT Rep_Profile__c, BU__c, Coach_User__c FROM Coaching_Cycle__c WHERE Id = :cycle.Id
        ];
        System.assertEquals(rp.Id, reloaded.Rep_Profile__c, 'Rep_Profile auto-set');
        System.assertEquals('Advanced Surgery', reloaded.BU__c, 'BU mapped AS → Advanced Surgery');
        System.assertEquals(coach.Id, reloaded.Coach_User__c, 'Coach auto-filled from coachee.ManagerId');
    }

    @IsTest
    static void derivesFormTypeForFrontlineRepWithBlankTeam() {
        // POC QA — Frontline Rep without an explicit Tender Team_Type
        // must auto-resolve to 'Frontline — Trade/KA/Endo/Sironix' so the
        // LDRatingSeeder can populate rating rows for the cycle. Verifies
        // the same safe default that protects fresh IB/AS users with no
        // Team_Type set yet (Country VR blocks IB users in test data; AS is
        // representative since the derivation is BU-agnostic).
        User coachee = makeUser('frep1', 'AS');
        User coach = makeUser('frep2', 'AS');
        coachee.ManagerId = coach.Id;
        update coachee;

        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = coachee.Id, Role_Type__c = 'Frontline Rep');
        insert rp;

        Test.startTest();
        // Form_Type intentionally blank — handler must derive it.
        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Cycle_Start_Date__c = Date.today().toStartOfMonth(),
            Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
            Status__c = 'Open'
        );
        insert cycle;
        Test.stopTest();

        Coaching_Cycle__c reloaded = [
            SELECT Form_Type__c FROM Coaching_Cycle__c WHERE Id = :cycle.Id
        ];
        System.assertEquals('Frontline — Trade/KA/Endo/Sironix', reloaded.Form_Type__c,
            'Frontline Rep on a non-Tender team must default to Frontline — Trade/KA/Endo/Sironix');
    }

    @IsTest
    static void derivesFormTypeForTenderTeam() {
        User coachee = makeUser('trep1', 'AS');
        User coach = makeUser('trep2', 'AS');
        coachee.Team_Type__c = 'Dom-Tender Team';
        coachee.ManagerId = coach.Id;
        update coachee;

        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = coachee.Id, Role_Type__c = 'Frontline Rep');
        insert rp;

        Test.startTest();
        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Cycle_Start_Date__c = Date.today().toStartOfMonth(),
            Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
            Status__c = 'Open'
        );
        insert cycle;
        Test.stopTest();

        Coaching_Cycle__c reloaded = [SELECT Form_Type__c FROM Coaching_Cycle__c WHERE Id = :cycle.Id];
        System.assertEquals('Frontline — Tender', reloaded.Form_Type__c,
            'Frontline Rep on Dom-Tender Team must derive Frontline — Tender form');
    }

    @IsTest
    static void derivesSalesLeaderFormForFLM() {
        User coachee = makeUser('flm1', 'AS');
        User coach = makeUser('flm2', 'AS');
        coachee.ManagerId = coach.Id;
        update coachee;

        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = coachee.Id, Role_Type__c = 'FLM (First Line Manager)');
        insert rp;

        Test.startTest();
        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Cycle_Start_Date__c = Date.today().toStartOfMonth(),
            Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
            Status__c = 'Open'
        );
        insert cycle;
        Test.stopTest();

        Coaching_Cycle__c reloaded = [SELECT Form_Type__c FROM Coaching_Cycle__c WHERE Id = :cycle.Id];
        System.assertEquals('Sales Leader — FLM/SLM', reloaded.Form_Type__c,
            'FLM Role_Type must derive Sales Leader — FLM/SLM form');
    }

    @IsTest
    static void halfYearPickFillsCycleDates() {
        User coachee = makeUser('hyUser', 'AS');
        User coach = makeUser('hyMgr', 'AS');
        coachee.ManagerId = coach.Id;
        update coachee;
        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = coachee.Id, Role_Type__c = 'Frontline Rep');
        insert rp;

        Test.startTest();
        // Use Oct-Mar so the cycle's first month deadline is always in the future,
        // regardless of when the test runs (avoids "past deadline" VR on auto-created sessions).
        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Half_Year__c = 'October – March',
            Status__c = 'Open',
            Form_Type__c = 'Frontline — Tender'
        );
        insert cycle;
        Test.stopTest();

        Coaching_Cycle__c reloaded = [
            SELECT Cycle_Start_Date__c, Cycle_End_Date__c, Half_Year__c
            FROM Coaching_Cycle__c WHERE Id = :cycle.Id
        ];
        Date start = reloaded.Cycle_Start_Date__c;
        Date endD  = reloaded.Cycle_End_Date__c;
        System.assertNotEquals(null, start, 'Start date must auto-fill from Half_Year');
        System.assertNotEquals(null, endD,  'End date must auto-fill from Half_Year');
        System.assertEquals(10, start.month(), 'Oct – Mar starts in October');
        System.assertEquals(1, start.day(),    'Starts on day 1');
        System.assertEquals(3, endD.month(),   'Ends in March');
        System.assertEquals(31, endD.day(),    'Ends on Mar 31');
    }

    @IsTest
    static void autoPopulatesTeamFromTeamType() {
        User coachee = makeUser('teamUser', 'AS');
        User coach = makeUser('teamMgr', 'AS');
        coachee.Team_Type__c = 'Dom-Tender Team';
        coachee.ManagerId = coach.Id;
        update coachee;

        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = coachee.Id, Role_Type__c = 'Frontline Rep');
        insert rp;

        Test.startTest();
        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Cycle_Start_Date__c = Date.today().toStartOfMonth(),
            Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
            Status__c = 'Open'
        );
        insert cycle;
        Test.stopTest();

        Coaching_Cycle__c reloaded = [SELECT Team__c FROM Coaching_Cycle__c WHERE Id = :cycle.Id];
        System.assertEquals('Tender', reloaded.Team__c,
            'Dom-Tender Team on User must map to Coaching_Cycle.Team__c = Tender');
    }

    @IsTest
    static void autoPopulatesTeamFromDivisionWhenTeamTypeBlank() {
        // QA 2026-05-21: Team__c was not populating because ~99% of real users
        // have Team_Type__c = NULL. Fall back to User.Division__c which is the
        // populated restricted picklist. Trade is AS-allowed in the Team__c
        // dependent picklist (BU=Advanced Surgery).
        User coachee = makeUser('divUser', 'AS');
        User coach = makeUser('divMgr', 'AS');
        coachee.Division__c = 'Trade';
        coachee.ManagerId = coach.Id;
        update coachee;

        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = coachee.Id, Role_Type__c = 'Frontline Rep');
        insert rp;

        Test.startTest();
        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Cycle_Start_Date__c = Date.today().toStartOfMonth(),
            Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
            Status__c = 'Open'
        );
        insert cycle;
        Test.stopTest();

        Coaching_Cycle__c reloaded = [SELECT Team__c, BU__c FROM Coaching_Cycle__c WHERE Id = :cycle.Id];
        System.assertEquals('Advanced Surgery', reloaded.BU__c, 'BU mapped from User.BU');
        System.assertEquals('Trade', reloaded.Team__c,
            'When Team_Type is blank, Team__c must derive from User.Division__c');
    }

    @IsTest
    static void teamTypeWinsOverDivisionWhenBothSet() {
        // If both Team_Type and Division are set, Team_Type__c (the explicit
        // L&D field) wins. Use AS so Tender is a valid Team__c value.
        User coachee = makeUser('bothUser', 'AS');
        User coach = makeUser('bothMgr', 'AS');
        coachee.Team_Type__c = 'Dom-Tender Team'; // → Tender
        coachee.Division__c = 'Trade';            // → Trade (would lose)
        coachee.ManagerId = coach.Id;
        update coachee;

        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = coachee.Id, Role_Type__c = 'Frontline Rep');
        insert rp;

        Test.startTest();
        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Cycle_Start_Date__c = Date.today().toStartOfMonth(),
            Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
            Status__c = 'Open'
        );
        insert cycle;
        Test.stopTest();

        Coaching_Cycle__c reloaded = [SELECT Team__c FROM Coaching_Cycle__c WHERE Id = :cycle.Id];
        System.assertEquals('Tender', reloaded.Team__c,
            'Team_Type__c must win over Division__c when both are populated');
    }

    @IsTest
    static void autoPopulatesSubBUFromDivision() {
        User coachee = makeUser('subBuUser', 'AS');
        User coach = makeUser('subBuMgr', 'AS');
        coachee.Division__c = 'Endo';
        coachee.ManagerId = coach.Id;
        update coachee;

        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = coachee.Id, Role_Type__c = 'Frontline Rep');
        insert rp;

        Test.startTest();
        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Cycle_Start_Date__c = Date.today().toStartOfMonth(),
            Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
            Status__c = 'Open'
        );
        insert cycle;
        Test.stopTest();

        Coaching_Cycle__c reloaded = [SELECT Sub_BU__c FROM Coaching_Cycle__c WHERE Id = :cycle.Id];
        System.assertEquals('Endo', reloaded.Sub_BU__c,
            'User.Division__c=Endo must auto-populate Coaching_Cycle.Sub_BU__c=Endo');
    }

    @IsTest
    static void respectsManuallySetValues() {
        User coachee = makeUser('coachee2', 'AS');
        User coach = makeUser('coach2', 'AS');
        coachee.ManagerId = coach.Id;
        update coachee;

        Rep_Profile__c rp1 = new Rep_Profile__c(Rep__c = coachee.Id, Role_Type__c = 'Frontline Rep');
        insert rp1;

        Test.startTest();
        // BU is explicitly set; handler must not overwrite.
        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Coach_User__c = coach.Id,
            Rep_Profile__c = rp1.Id,
            BU__c = 'Sironix',
            Cycle_Start_Date__c = Date.today().toStartOfMonth(),
            Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
            Status__c = 'Open',
            Form_Type__c = 'Frontline — Tender'
        );
        insert cycle;
        Test.stopTest();

        Coaching_Cycle__c reloaded = [
            SELECT Rep_Profile__c, BU__c FROM Coaching_Cycle__c WHERE Id = :cycle.Id
        ];
        System.assertEquals(rp1.Id, reloaded.Rep_Profile__c, 'Rep_Profile preserved');
        System.assertEquals('Sironix', reloaded.BU__c, 'Manual BU not overwritten');
    }
}