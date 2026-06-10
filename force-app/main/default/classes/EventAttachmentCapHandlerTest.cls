@isTest
private class EventAttachmentCapHandlerTest {

    private static Event__c makeEvent() {
        Event__c e = new Event__c(
            Event_Name__c = 'Cap Test Event',
            Type__c = 'CME',
            Status__c = 'Draft',
            Start_Date__c = Date.today().addDays(30),
            End_Date__c = Date.today().addDays(30)
        );
        insert e;
        return e;
    }

    private static ContentVersion insertContentVersion(String title) {
        ContentVersion cv = new ContentVersion(
            Title = title,
            PathOnClient = title + '.txt',
            VersionData = Blob.valueOf('payload')
        );
        insert cv;
        return [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id LIMIT 1];
    }

    private static ContentDocumentLink linkTo(Id eventId, Id contentDocumentId) {
        return new ContentDocumentLink(
            LinkedEntityId = eventId,
            ContentDocumentId = contentDocumentId,
            ShareType = 'V'
        );
    }

    @isTest
    static void allowsTenAttachments() {
        Event__c e = makeEvent();
        List<ContentDocumentLink> links = new List<ContentDocumentLink>();
        for (Integer i = 0; i < EventAttachmentCapHandler.MAX_ATTACHMENTS; i++) {
            links.add(linkTo(e.Id, insertContentVersion('f' + i).ContentDocumentId));
        }
        Test.startTest();
        Database.SaveResult[] results = Database.insert(links, false);
        Test.stopTest();
        for (Database.SaveResult r : results) {
            System.assert(r.isSuccess(), 'First 10 attachments must succeed');
        }
    }

    @isTest
    static void blocksEleventhAttachment() {
        Event__c e = makeEvent();
        List<ContentDocumentLink> firstTen = new List<ContentDocumentLink>();
        for (Integer i = 0; i < EventAttachmentCapHandler.MAX_ATTACHMENTS; i++) {
            firstTen.add(linkTo(e.Id, insertContentVersion('f' + i).ContentDocumentId));
        }
        insert firstTen;

        ContentDocumentLink eleventh = linkTo(e.Id, insertContentVersion('overflow').ContentDocumentId);
        Test.startTest();
        Database.SaveResult r = Database.insert(eleventh, false);
        Test.stopTest();

        System.assert(!r.isSuccess(), '11th attachment must be rejected');
        System.assert(
            r.getErrors()[0].getMessage().containsIgnoreCase('at most'),
            'Error message should call out the cap; got: ' + r.getErrors()[0].getMessage()
        );
    }

    @isTest
    static void ignoresNonEventLinks() {
        Lead l = new Lead(LastName = 'NonEvent', Company = 'Acme');
        insert l;
        List<ContentDocumentLink> links = new List<ContentDocumentLink>();
        for (Integer i = 0; i < 15; i++) {
            links.add(linkTo(l.Id, insertContentVersion('l' + i).ContentDocumentId));
        }
        Test.startTest();
        Database.SaveResult[] results = Database.insert(links, false);
        Test.stopTest();
        for (Database.SaveResult r : results) {
            System.assert(r.isSuccess(), 'Non-Event parents must not be capped');
        }
    }
}