@isTest
private class EventDocumentsCenterControllerTest {

    private static Event__c makeEvent() {
        Event__c e = new Event__c(
            Event_Name__c = 'Center Test',
            Type__c = 'Conference',
            Start_Date__c = Date.today().addDays(30),
            End_Date__c = Date.today().addDays(30),
            Budget_Cost__c = 5000,
            Sponsorship_Charges_Budget_Cost__c = 1000,
            Approximate_Attendees__c = 50,
            Hospital_Other__c = 'Test',
            Main_Surgeon_Other__c = 'Test',
            Status__c = 'Draft'
        );
        insert e;
        return e;
    }

    private static Id makeFile(Id eventId) {
        ContentVersion cv = new ContentVersion(
            Title = 'TestDoc',
            PathOnClient = 'test.pdf',
            VersionData = Blob.valueOf('hello world'),
            IsMajorVersion = true
        );
        insert cv;
        Id cdId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id].ContentDocumentId;
        insert new ContentDocumentLink(
            LinkedEntityId = eventId, ContentDocumentId = cdId, ShareType = 'V'
        );
        return cdId;
    }

    @isTest
    static void getCenterData_returns_guidance_files_and_docTypes() {
        Event__c e = makeEvent();
        Id cdId = makeFile(e.Id);

        Test.startTest();
        EventDocumentsCenterController.CenterData d = EventDocumentsCenterController.getCenterData(e.Id);
        Test.stopTest();

        System.assertNotEquals(null, d);
        System.assert(d.guidance.size() > 0, 'Expected guidance from CMDT');
        System.assertEquals(1, d.files.size());
        System.assertEquals('TestDoc', d.files[0].title);
        System.assert(d.docTypes.size() > 0, 'Expected doc type picklist options');
    }

    @isTest
    static void getCenterData_null_event_returns_guidance_only() {
        EventDocumentsCenterController.CenterData d = EventDocumentsCenterController.getCenterData(null);
        System.assertNotEquals(null, d);
        System.assert(d.guidance.size() > 0);
        System.assertEquals(0, d.files.size());
        System.assert(d.docTypes.size() > 0);
    }

    @isTest
    static void tagUploadedFiles_creates_event_document_and_links_file() {
        Event__c e = makeEvent();
        Id cdId = makeFile(e.Id);

        Test.startTest();
        EventDocumentsCenterController.tagUploadedFiles(e.Id, new List<Id>{ cdId }, 'PAN Card');
        Test.stopTest();

        Event_Document__c ed = [SELECT Id, Document_Type__c FROM Event_Document__c WHERE Event__c = :e.Id LIMIT 1];
        System.assertEquals('PAN Card', ed.Document_Type__c);
        Integer linksToEd = [SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :ed.Id AND ContentDocumentId = :cdId];
        System.assertEquals(1, linksToEd, 'File should be linked to the new Event_Document');

        EventDocumentsCenterController.CenterData d = EventDocumentsCenterController.getCenterData(e.Id);
        System.assertEquals(1, d.files.size());
        System.assertEquals('PAN Card', d.files[0].docType, 'File should now reflect the doc type tag');
    }

    @isTest
    static void tagUploadedFiles_noop_on_invalid_inputs() {
        Event__c e = makeEvent();
        Test.startTest();
        EventDocumentsCenterController.tagUploadedFiles(null, null, null);
        EventDocumentsCenterController.tagUploadedFiles(e.Id, new List<Id>(), 'PAN Card');
        EventDocumentsCenterController.tagUploadedFiles(e.Id, new List<Id>{e.Id}, '');
        Test.stopTest();
        Integer cnt = [SELECT COUNT() FROM Event_Document__c WHERE Event__c = :e.Id];
        System.assertEquals(0, cnt, 'Invalid inputs should not create Event_Document records');
    }
}