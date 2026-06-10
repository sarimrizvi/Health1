@isTest
private class RepProfileShareHandlerTest {

    @isTest
    static void grantsReadShareToRepUser() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User repUser = new User(
            Alias = 'reps',
            Email = 'rep@example.com',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Rep',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = p.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            UserName = 'rep.share.' + DateTime.now().getTime() + '@example.com'
        );
        insert repUser;

        Test.startTest();
        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = repUser.Id);
        insert rp;
        Test.stopTest();

        List<Rep_Profile__Share> shares = [
            SELECT Id, UserOrGroupId, AccessLevel, ParentId
            FROM Rep_Profile__Share
            WHERE ParentId = :rp.Id AND UserOrGroupId = :repUser.Id
        ];
        System.assert(shares.size() >= 1, 'Rep should have at least one share row on their profile');
        System.assertEquals('Read', shares[0].AccessLevel);
    }

    @isTest
    static void noShareWhenRepIsNull() {
        Test.startTest();
        Rep_Profile__c rp = new Rep_Profile__c();
        insert rp;
        Test.stopTest();

        Integer count = [SELECT COUNT() FROM Rep_Profile__Share WHERE ParentId = :rp.Id AND RowCause = 'Manual'];
        System.assertEquals(0, count, 'No manual share should be created when Rep__c is null');
    }

    @isTest
    static void grantsReadShareToL1Manager() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        Long ts = DateTime.now().getTime();
        User mgrUser = new User(
            Alias = 'mgr1', Email = 'mgr@example.com', EmailEncodingKey = 'UTF-8',
            LastName = 'Mgr', LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US',
            ProfileId = p.Id, TimeZoneSidKey = 'America/Los_Angeles',
            UserName = 'mgr.share.' + ts + '@example.com'
        );
        User repUser = new User(
            Alias = 'rep2', Email = 'rep2@example.com', EmailEncodingKey = 'UTF-8',
            LastName = 'Rep2', LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US',
            ProfileId = p.Id, TimeZoneSidKey = 'America/Los_Angeles',
            UserName = 'rep2.share.' + ts + '@example.com'
        );
        insert new List<User>{ mgrUser, repUser };

        Test.startTest();
        Rep_Profile__c rp = new Rep_Profile__c(Rep__c = repUser.Id, L1_Manager__c = mgrUser.Id);
        insert rp;
        Test.stopTest();

        Map<Id, Rep_Profile__Share> sharesByUser = new Map<Id, Rep_Profile__Share>();
        for (Rep_Profile__Share s : [
            SELECT Id, UserOrGroupId, AccessLevel
            FROM Rep_Profile__Share
            WHERE ParentId = :rp.Id AND RowCause = 'Manual'
        ]) {
            sharesByUser.put(s.UserOrGroupId, s);
        }
        System.assert(sharesByUser.containsKey(repUser.Id), 'Rep should be granted Read share');
        System.assert(sharesByUser.containsKey(mgrUser.Id), 'L1 Manager should be granted Read share');
        System.assertEquals('Read', sharesByUser.get(mgrUser.Id).AccessLevel);
    }
}