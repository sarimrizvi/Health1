@isTest
private class VisitCalendarSyncServiceTest {

    /**
     * Helper — count distinct Event owners on a visit.
     */
    private static Set<Id> ownersFor(Id visitId) {
        Set<Id> s = new Set<Id>();
        for (Event e : [SELECT OwnerId FROM Event WHERE WhatId = :visitId]) {
            s.add(e.OwnerId);
        }
        return s;
    }

    @isTest
    static void createsEventForVisitOwner() {
        Account a = new Account(Name='Test Hospital', Chain_Account_Parent__c=null);
        insert a;

        DateTime checkIn = DateTime.newInstance(Date.today().addDays(3), Time.newInstance(9,0,0,0));
        Visit__c v = new Visit__c(
            Account__c = a.Id,
            Planned_Visit_Date__c = Date.today().addDays(3),
            Check_In_Time__c = checkIn,
            Check_Out_Time__c = checkIn.addHours(2),
            Visit_Type__c = 'Pre-Bid Visit'
        );
        insert v;

        // Visit insert auto-seeds Self participant; sync already ran via flow/handler.
        VisitCalendarSyncService.Request r = new VisitCalendarSyncService.Request();
        r.visitId = v.Id;

        Test.startTest();
        VisitCalendarSyncService.sync(new List<VisitCalendarSyncService.Request>{ r });
        Test.stopTest();

        // Visit owner (running user) must own an Event; running user may have a
        // Manager set, in which case the auto-seed adds a 2nd participant.
        Set<Id> owners = ownersFor(v.Id);
        System.assert(owners.contains(UserInfo.getUserId()),
            'Visit owner must own an Event');
        Event ownerEvt = [
            SELECT Id, Subject, DurationInMinutes FROM Event
            WHERE WhatId = :v.Id AND OwnerId = :UserInfo.getUserId() LIMIT 1
        ];
        System.assert(ownerEvt.Subject.contains('Test Hospital'), 'Subject includes account name');
        System.assertEquals(120, ownerEvt.DurationInMinutes, 'Duration uses Duration_Hours formula (2h = 120min)');
    }

    @isTest
    static void fansOutToParticipants() {
        Account a = new Account(Name='Joint Visit Account', Chain_Account_Parent__c=null);
        insert a;

        Visit__c v = new Visit__c(
            Account__c = a.Id,
            Planned_Visit_Date__c = Date.today().addDays(5),
            Visit_Type__c = 'Post-Award Follow-up'
        );
        insert v;

        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User participant = new User(
            Alias = 'parti',
            Email = 'participant@example.com',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Participant',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = p.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            UserName = 'visitcalsync.participant.' + DateTime.now().getTime() + '@example.com'
        );
        insert participant;

        Visit_Participant__c vp = new Visit_Participant__c(
            Visit__c = v.Id,
            User__c = participant.Id,
            Role__c = 'Additional stakeholders'
        );
        insert vp;

        VisitCalendarSyncService.Request r = new VisitCalendarSyncService.Request();
        r.visitId = v.Id;

        Test.startTest();
        VisitCalendarSyncService.sync(new List<VisitCalendarSyncService.Request>{ r });
        Test.stopTest();

        Set<Id> ownerIds = ownersFor(v.Id);
        System.assert(ownerIds.contains(participant.Id), 'Participant must own a synced Event');
        System.assert(ownerIds.contains(UserInfo.getUserId()), 'Visit owner must also own an Event');
    }

    @isTest
    static void updatesInsteadOfDuplicating() {
        Account a = new Account(Name='Update Visit', Chain_Account_Parent__c=null);
        insert a;
        Visit__c v = new Visit__c(
            Account__c = a.Id,
            Planned_Visit_Date__c = Date.today().addDays(7),
            Visit_Type__c = 'Pre-Bid Visit'
        );
        insert v;

        VisitCalendarSyncService.Request r = new VisitCalendarSyncService.Request();
        r.visitId = v.Id;
        VisitCalendarSyncService.sync(new List<VisitCalendarSyncService.Request>{ r });

        Integer countBefore = [SELECT COUNT() FROM Event WHERE WhatId = :v.Id];

        v.Visit_Type__c = 'Post-Award Follow-up';
        update v;

        Test.startTest();
        VisitCalendarSyncService.sync(new List<VisitCalendarSyncService.Request>{ r });
        Test.stopTest();

        Integer countAfter = [SELECT COUNT() FROM Event WHERE WhatId = :v.Id];
        System.assertEquals(countBefore, countAfter, 'Re-sync must update existing Events, not duplicate them');
        for (Event e : [SELECT Subject FROM Event WHERE WhatId = :v.Id]) {
            System.assert(e.Subject.startsWith('Post-Award Follow-up'), 'Subject reflects updated visit type');
        }
    }
}