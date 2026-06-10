@IsTest
private class CoachingCycleShareHandlerTest {

    private static User makeUser(String alias) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        Long ts = DateTime.now().getTime();
        User u = new User(
            FirstName = 'T', LastName = alias,
            Email = alias + '@hmt.invalid',
            Username = alias + '.' + ts + '@hmt.invalid',
            Alias = alias.left(8), ProfileId = p.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            LocaleSidKey = 'en_US', EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US', BU__c = 'AS'
        );
        insert u;
        return u;
    }

    @IsTest
    static void grantsSharesToCoacheeCoachAndL1Manager() {
        User coachee = makeUser('coacheeS');
        User coach = makeUser('coachS');
        User l1mgr = makeUser('l1mgrS');
        // Coach VR requires coachee.User.ManagerId == coach.Id.
        coachee.ManagerId = coach.Id;
        update coachee;

        Rep_Profile__c rp = new Rep_Profile__c(
            Rep__c = coachee.Id,
            L1_Manager__c = l1mgr.Id,
            Role_Type__c = 'Frontline Rep'
        );
        insert rp;

        Test.startTest();
        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Coach_User__c = coach.Id,
            Cycle_Start_Date__c = Date.today().toStartOfMonth(),
            Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
            Status__c = 'Open',
            Form_Type__c = 'Frontline — Tender'
        );
        insert cycle;
        Test.stopTest();

        Set<Id> sharedWith = new Set<Id>();
        for (Coaching_Cycle__Share s : [
            SELECT UserOrGroupId FROM Coaching_Cycle__Share
            WHERE ParentId = :cycle.Id AND RowCause = 'Manual'
        ]) {
            sharedWith.add(s.UserOrGroupId);
        }
        System.assert(sharedWith.contains(coachee.Id), 'Coachee should have a Read share');
        System.assert(sharedWith.contains(coach.Id), 'Coach should have a Read share');
        System.assert(sharedWith.contains(l1mgr.Id), 'L1 Manager (from Rep_Profile) should have a Read share');
    }

    @IsTest
    static void grantsSharesToL2ManagerWhenAvailable() {
        User coachee = makeUser('coacheeL2');
        User coach   = makeUser('coachL2');
        User l1mgr   = makeUser('l1mgrL2');
        User l2mgr   = makeUser('l2mgrL2');
        coachee.ManagerId = coach.Id;
        update coachee;
        l1mgr.ManagerId = l2mgr.Id;
        update l1mgr;

        Rep_Profile__c rp = new Rep_Profile__c(
            Rep__c = coachee.Id,
            L1_Manager__c = l1mgr.Id,
            Role_Type__c = 'Frontline Rep'
        );
        insert rp;

        Test.startTest();
        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Coachee_User__c = coachee.Id,
            Coach_User__c = coach.Id,
            Cycle_Start_Date__c = Date.today().toStartOfMonth(),
            Cycle_End_Date__c = Date.today().toStartOfMonth().addMonths(6).addDays(-1),
            Status__c = 'Open',
            Form_Type__c = 'Frontline — Tender'
        );
        insert cycle;
        Test.stopTest();

        Set<Id> sharedWith = new Set<Id>();
        for (Coaching_Cycle__Share s : [
            SELECT UserOrGroupId FROM Coaching_Cycle__Share
            WHERE ParentId = :cycle.Id AND RowCause = 'Manual'
        ]) {
            sharedWith.add(s.UserOrGroupId);
        }
        System.assert(sharedWith.contains(l1mgr.Id), 'L1 should still get Read');
        System.assert(sharedWith.contains(l2mgr.Id), 'L2 Manager (manager of L1) should get Read');
    }
}