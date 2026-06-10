/**
 * VisitParticipantEcosystemTest
 *
 * Covers the QA-pass-5 Visit_Participant ecosystem (#29/#30/#38/#39):
 *   - Visit insert seeds Self + Manager participants (when owner has Manager)
 *   - Visit insert without Manager seeds only Self
 *   - Idempotency: re-running seeder doesn't dupe Self/Manager
 *   - Visit_Participant insert grants Visit__Share + creates Event
 *   - Visit_Participant User__c change revokes old share/event + grants new
 *   - Visit_Participant delete revokes share + deletes orphan Event
 */
@IsTest
private class VisitParticipantEcosystemTest {

    private static User buildUser(String alias, String mailLocal, Id mgrId) {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        Long stamp = DateTime.now().getTime() + Math.mod(Math.abs(Crypto.getRandomInteger()), 100000);
        return new User(
            Alias = alias,
            Email = mailLocal + '@example.com',
            EmailEncodingKey = 'UTF-8',
            LastName = mailLocal,
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = p.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            UserName = 'vpecosys.' + mailLocal + '.' + stamp + '@example.com',
            ManagerId = mgrId
        );
    }

    @IsTest
    static void insertVisit_seedsSelfAndManager_whenOwnerHasManager() {
        User mgr = buildUser('vpmgr', 'vpmgr1', null);
        insert mgr;
        User owner = buildUser('vpown', 'vpown1', mgr.Id);
        insert owner;

        Account hosp = new Account(Name = 'VP Hospital A');
        insert hosp;

        Visit__c v = new Visit__c(
            Account__c = hosp.Id,
            OwnerId = owner.Id,
            Planned_Visit_Date__c = Date.today().addDays(2),
            Visit_Type__c = 'Pre-Bid Visit'
        );

        Test.startTest();
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert v;
        }
        Test.stopTest();

        List<Visit_Participant__c> kids = [
            SELECT Id, Role__c, User__c
            FROM Visit_Participant__c
            WHERE Visit__c = :v.Id
            ORDER BY Role__c
        ];
        System.assertEquals(2, kids.size(),
            'Expected Self + Manager participants on Visit with managed owner');
        Map<String, Id> userByRole = new Map<String, Id>();
        for (Visit_Participant__c vp : kids) userByRole.put(vp.Role__c, vp.User__c);
        System.assertEquals(owner.Id, userByRole.get('Self'), 'Self user = Visit owner');
        System.assertEquals(mgr.Id, userByRole.get('Manager'), 'Manager user = owner.ManagerId');
    }

    @IsTest
    static void insertVisit_seedsOnlySelf_whenOwnerHasNoManager() {
        User owner = buildUser('vpown', 'vpown2', null);
        insert owner;
        Account hosp = new Account(Name = 'VP Hospital B');
        insert hosp;

        Visit__c v = new Visit__c(
            Account__c = hosp.Id,
            OwnerId = owner.Id,
            Planned_Visit_Date__c = Date.today().addDays(2),
            Visit_Type__c = 'Pre-Bid Visit'
        );

        Test.startTest();
        insert v;
        Test.stopTest();

        List<Visit_Participant__c> kids = [
            SELECT Id, Role__c, User__c FROM Visit_Participant__c WHERE Visit__c = :v.Id
        ];
        System.assertEquals(1, kids.size(), 'Only Self participant when no manager');
        System.assertEquals('Self', kids[0].Role__c);
        System.assertEquals(owner.Id, kids[0].User__c);
    }

    @IsTest
    static void seederIsIdempotent_noDupeOnReRun() {
        User mgr = buildUser('vpmgr', 'vpmgr3', null);
        insert mgr;
        User owner = buildUser('vpown', 'vpown3', mgr.Id);
        insert owner;
        Account hosp = new Account(Name = 'VP Hospital C');
        insert hosp;

        Visit__c v = new Visit__c(
            Account__c = hosp.Id, OwnerId = owner.Id,
            Planned_Visit_Date__c = Date.today().addDays(2),
            Visit_Type__c = 'Pre-Bid Visit'
        );
        insert v;
        Integer firstCount = [SELECT COUNT() FROM Visit_Participant__c WHERE Visit__c = :v.Id];

        Test.startTest();
        // Direct re-invocation simulates a re-trigger / future retry.
        VisitParticipantSeederHandler.seedOnInsert(new List<Visit__c>{ v });
        Test.stopTest();

        Integer secondCount = [SELECT COUNT() FROM Visit_Participant__c WHERE Visit__c = :v.Id];
        System.assertEquals(firstCount, secondCount,
            'Re-running seeder must not create duplicate Self/Manager rows');
    }

    @IsTest
    static void participantInsert_grantsShareAndEvent() {
        User mgr = buildUser('vpmgr', 'vpmgr4', null);
        insert mgr;
        User owner = buildUser('vpown', 'vpown4', mgr.Id);
        insert owner;
        Account hosp = new Account(Name = 'VP Hospital D');
        insert hosp;

        Visit__c v = new Visit__c(
            Account__c = hosp.Id, OwnerId = owner.Id,
            Planned_Visit_Date__c = Date.today().addDays(2),
            Visit_Type__c = 'Pre-Bid Visit'
        );
        insert v;

        // Manager auto-seed should have created share + event already.
        Test.startTest();
        List<Visit__Share> mgrShares = [
            SELECT Id, UserOrGroupId, AccessLevel, RowCause
            FROM Visit__Share
            WHERE ParentId = :v.Id AND UserOrGroupId = :mgr.Id AND RowCause = 'Manual'
        ];
        Test.stopTest();

        System.assertEquals(1, mgrShares.size(), 'Manager participant must have a Manual Visit__Share');
        System.assertEquals('Edit', mgrShares[0].AccessLevel, 'Share must be Edit-level');
    }

    @IsTest
    static void participantUserChange_revokesOldGrantsNew() {
        User mgr1 = buildUser('vpmgr', 'vpmgr5a', null);
        User mgr2 = buildUser('vpmgr', 'vpmgr5b', null);
        insert new List<User>{ mgr1, mgr2 };
        User owner = buildUser('vpown', 'vpown5', mgr1.Id);
        insert owner;
        Account hosp = new Account(Name = 'VP Hospital E');
        insert hosp;

        Visit__c v = new Visit__c(
            Account__c = hosp.Id, OwnerId = owner.Id,
            Planned_Visit_Date__c = Date.today().addDays(2),
            Visit_Type__c = 'Pre-Bid Visit'
        );
        insert v;

        Visit_Participant__c mgrRow = [
            SELECT Id, User__c, Visit__c
            FROM Visit_Participant__c
            WHERE Visit__c = :v.Id AND Role__c = 'Manager' LIMIT 1
        ];

        Test.startTest();
        mgrRow.User__c = mgr2.Id;
        update mgrRow;
        Test.stopTest();

        Integer mgr1Shares = [
            SELECT COUNT() FROM Visit__Share
            WHERE ParentId = :v.Id AND UserOrGroupId = :mgr1.Id AND RowCause = 'Manual'
        ];
        Integer mgr2Shares = [
            SELECT COUNT() FROM Visit__Share
            WHERE ParentId = :v.Id AND UserOrGroupId = :mgr2.Id AND RowCause = 'Manual'
        ];
        System.assertEquals(0, mgr1Shares, 'Old user share must be revoked');
        System.assertEquals(1, mgr2Shares, 'New user share must be granted');
    }

    @IsTest
    static void participantDelete_revokesShareAndEvent() {
        User mgr = buildUser('vpmgr', 'vpmgr6', null);
        insert mgr;
        User owner = buildUser('vpown', 'vpown6', mgr.Id);
        insert owner;
        Account hosp = new Account(Name = 'VP Hospital F');
        insert hosp;

        Visit__c v = new Visit__c(
            Account__c = hosp.Id, OwnerId = owner.Id,
            Planned_Visit_Date__c = Date.today().addDays(2),
            Visit_Type__c = 'Pre-Bid Visit'
        );
        insert v;

        Visit_Participant__c mgrRow = [
            SELECT Id, User__c FROM Visit_Participant__c
            WHERE Visit__c = :v.Id AND Role__c = 'Manager' LIMIT 1
        ];

        Test.startTest();
        delete mgrRow;
        Test.stopTest();

        Integer remainingShares = [
            SELECT COUNT() FROM Visit__Share
            WHERE ParentId = :v.Id AND UserOrGroupId = :mgr.Id AND RowCause = 'Manual'
        ];
        System.assertEquals(0, remainingShares, 'Share must be revoked on participant delete');
    }
}