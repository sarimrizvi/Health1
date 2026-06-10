@isTest
private class LDRatingSeederTest {

    @isTest
    static void seedsRatingsForMatchingForm() {
        // VR Coachee_Coach_Must_Differ requires Coach_User__c != Coachee_User__c
        // and a separate VR requires Coach_User__c == Coachee_User__c.ManagerId.
        // Create coach first, then point coachee.ManagerId at coach.
        User coach = TestDataFactory.createUser();
        User coachee = TestDataFactory.createUser(new Map<String, Object>{ 'ManagerId' => coach.Id });

        Competency_Master__c comp = new Competency_Master__c(
            Name='Test Comp',
            Form_Type__c='Frontline — Trade/KA/Endo/Sironix',
            Display_Order__c=1,
            Is_Active__c=true
        );
        insert comp;

        List<Sub_Competency_Master__c> subs = new List<Sub_Competency_Master__c>();
        for (Integer i = 1; i <= 3; i++) {
            subs.add(new Sub_Competency_Master__c(
                Competency__c=comp.Id,
                Display_Order__c=i,
                Is_Active__c=true,
                Description__c='Sub ' + i
            ));
        }
        insert subs;

        System.runAs(new User(Id = UserInfo.getUserId())) {
            Rep_Profile__c rp = new Rep_Profile__c(Rep__c = coachee.Id);
            insert rp;

            Coaching_Cycle__c cycle = new Coaching_Cycle__c(
                Rep_Profile__c=rp.Id,
                Coachee_User__c=coachee.Id,
                Coach_User__c=coach.Id,
                Cycle_Start_Date__c=Date.today(),
                Cycle_End_Date__c=Date.today().addDays(60),
                Status__c='Open',
                Form_Type__c='Frontline — Trade/KA/Endo/Sironix'
            );
            insert cycle;

            Test.startTest();
            Coaching_Session__c session = new Coaching_Session__c(
                Coaching_Cycle__c=cycle.Id,
                Session_Type__c='Month 1',
                Sequence__c=1,
                Window_Open_Date__c=Date.today(),
                Submission_Deadline__c=Date.today().addDays(30),
                Status__c='Not Started'
            );
            insert session;
            Test.stopTest();

            Integer ratingCount = [SELECT COUNT() FROM Coaching_Rating__c WHERE Coaching_Session__c = :session.Id];
            System.assertEquals(3, ratingCount, 'Three ratings should be seeded by the auto-flow');
        }
    }
}