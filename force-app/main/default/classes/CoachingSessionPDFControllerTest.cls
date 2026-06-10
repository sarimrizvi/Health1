@isTest
private class CoachingSessionPDFControllerTest {

    @isTest
    static void buildsRatingsAndActionPlansForSession() {
        Competency_Master__c comp = new Competency_Master__c(
            Name='PDF Test Comp',
            Form_Type__c='Frontline — Tender',
            Display_Order__c=1,
            Is_Active__c=true
        );
        insert comp;

        Sub_Competency_Master__c sub = new Sub_Competency_Master__c(
            Competency__c=comp.Id, Display_Order__c=1, Is_Active__c=true,
            Description__c='Test sub-comp'
        );
        insert sub;

        // VRs now require coachee != coach AND coach == coachee.ManagerId.
        // Build a separate coach user and wire it via User.ManagerId.
        Profile pp = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        Long ts = DateTime.now().getTime();
        User coach = new User(
            FirstName='T', LastName='pdfcoach',
            Email='pdfcoach@hmt.invalid',
            Username='pdfcoach.' + ts + '@hmt.invalid',
            Alias='pdfcoach', ProfileId=pp.Id,
            TimeZoneSidKey='America/Los_Angeles', LocaleSidKey='en_US',
            EmailEncodingKey='UTF-8', LanguageLocaleKey='en_US', BU__c='AS'
        );
        insert coach;
        // Set running user's ManagerId so the Coach VR accepts.
        User me = new User(Id = UserInfo.getUserId(), ManagerId = coach.Id);
        System.runAs(new User(Id = UserInfo.getUserId())) {
            update me;
        }

        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = UserInfo.getUserId());
        insert rp;
        Coaching_Cycle__c cycle = new Coaching_Cycle__c(
            Rep_Profile__c=rp.Id,
            Coachee_User__c=UserInfo.getUserId(),
            Coach_User__c=coach.Id,
            Cycle_Start_Date__c=Date.today().toStartOfMonth(),
            Cycle_End_Date__c=Date.today().toStartOfMonth().addMonths(6).addDays(-1),
            Status__c='Open',
            Form_Type__c='Frontline — Tender'
        );
        insert cycle;

        // Cycle trigger auto-creates 6 monthly sessions; pick the first.
        Coaching_Session__c session = [
            SELECT Id FROM Coaching_Session__c
            WHERE Coaching_Cycle__c = :cycle.Id ORDER BY Sequence__c ASC LIMIT 1
        ];

        Coaching_Rating__c rating = new Coaching_Rating__c(
            Coaching_Session__c=session.Id,
            Sub_Competency__c=sub.Id,
            Self_Rating__c='3',
            Reviewer_Rating__c='4',
            Observations__c='strong'
        );
        insert rating;

        Coaching_Action_Plan__c ap = new Coaching_Action_Plan__c(
            Coaching_Session__c=session.Id,
            Competency__c=comp.Id,
            Status__c='Not Started',
            Action_Plan__c='Practice DMU mapping'
        );
        insert ap;

        Test.startTest();
        ApexPages.StandardController std = new ApexPages.StandardController(session);
        CoachingSessionPDFController ctl = new CoachingSessionPDFController(std);
        Test.stopTest();

        System.assert(ctl.ratings.size() >= 1, 'Should have at least one rating row');
        System.assert(ctl.actionPlans.size() >= 1, 'Should have at least one action plan row');
        Boolean foundObservation = false;
        for (CoachingSessionPDFController.RatingRow row : ctl.ratings) {
            if (row.observations == 'strong') { foundObservation = true; break; }
        }
        System.assert(foundObservation, 'At least one rating row should carry the test observation');
    }

    @isTest
    static void emptySessionReturnsEmptyLists() {
        Test.startTest();
        ApexPages.StandardController std = new ApexPages.StandardController(new Coaching_Session__c());
        CoachingSessionPDFController ctl = new CoachingSessionPDFController(std);
        Test.stopTest();
        System.assertEquals(0, ctl.ratings.size());
        System.assertEquals(0, ctl.actionPlans.size());
    }
}