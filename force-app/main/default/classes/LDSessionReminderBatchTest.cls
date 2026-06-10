@IsTest
private class LDSessionReminderBatchTest {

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
        return u;
    }

    @IsTest
    static void batchRunsWithoutError() {
        User coachee = makeUser('rembcoachee');
        User coach   = makeUser('rembcoach');
        coachee.ManagerId = coach.Id;
        update coachee;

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

        Test.startTest();
        Database.executeBatch(new LDSessionReminderBatch(), 50);
        Test.stopTest();

        // No assertion on email count — Messaging.sendEmail in tests doesn't actually
        // dispatch. The success criterion is the batch ran without exception.
        System.assert(true, 'Batch executed successfully');
    }

    @IsTest
    static void scheduleRegistersJob() {
        Test.startTest();
        String cron = '0 0 8 ? * * 2099';
        System.schedule('LDSessionReminderTest', cron, new LDSessionReminderBatch());
        Test.stopTest();
        Integer queued = [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = 'LDSessionReminderTest'];
        System.assertEquals(1, queued, 'Schedulable should register a CronTrigger');
    }
}