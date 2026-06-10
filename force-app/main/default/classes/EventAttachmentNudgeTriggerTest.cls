@isTest
private class EventAttachmentNudgeTriggerTest {

    private static Event__c makeDraftEvent() {
        Event__c e = new Event__c(
            Event_Name__c = 'Nudge Test',
            Type__c = 'Conference',
            Start_Date__c = Date.today().addDays(30),
            End_Date__c = Date.today().addDays(30),
            Budget_Cost__c = 5000,
            Sponsorship_Charges_Budget_Cost__c = 1000,
            Approximate_Attendees__c = 50,
            Hospital_Other__c = 'X',
            Main_Surgeon_Other__c = 'Y',
            Status__c = 'Draft'
        );
        insert e;
        return e;
    }

    private static Id attachFile(Id eventId) {
        ContentVersion cv = new ContentVersion(
            Title = 'doc.pdf', PathOnClient = 'doc.pdf',
            VersionData = Blob.valueOf('x'), IsMajorVersion = true
        );
        insert cv;
        Id cdId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id].ContentDocumentId;
        insert new ContentDocumentLink(LinkedEntityId = eventId, ContentDocumentId = cdId, ShareType = 'V');
        return cdId;
    }

    @isTest
    static void blocks_submission_when_no_attachments_and_flag_off() {
        Event__c e = makeDraftEvent();
        EventSubmitController.skipAttachmentNudge = false;

        Test.startTest();
        e.Status__c = 'Under Review';
        Database.SaveResult sr = Database.update(e, false);
        Test.stopTest();

        System.assertEquals(false, sr.isSuccess(), 'Expected save to fail with no attachments');
        System.assert(sr.getErrors()[0].getMessage().toLowerCase().contains('attachment'),
            'Error should mention attachment, got: ' + sr.getErrors()[0].getMessage());
    }

    @isTest
    static void allows_submission_when_attachments_present() {
        Event__c e = makeDraftEvent();
        attachFile(e.Id);
        EventSubmitController.skipAttachmentNudge = false;

        Test.startTest();
        e.Status__c = 'Under Review';
        update e;
        Test.stopTest();

        Event__c after_e = [SELECT Status__c FROM Event__c WHERE Id = :e.Id];
        System.assertEquals('Under Review', after_e.Status__c);
    }

    @isTest
    static void allows_submission_when_skip_flag_on() {
        Event__c e = makeDraftEvent();
        EventSubmitController.skipAttachmentNudge = true;

        Test.startTest();
        e.Status__c = 'Under Review';
        update e;
        Test.stopTest();

        Event__c after_e = [SELECT Status__c FROM Event__c WHERE Id = :e.Id];
        System.assertEquals('Under Review', after_e.Status__c);
    }

    @isTest
    static void noop_on_non_status_change_to_under_review() {
        Event__c e = makeDraftEvent();
        EventSubmitController.skipAttachmentNudge = false;

        Test.startTest();
        e.Event_Name__c = 'Renamed';  // unrelated edit, status stays Draft
        update e;
        Test.stopTest();

        Event__c after_e = [SELECT Status__c, Event_Name__c FROM Event__c WHERE Id = :e.Id];
        System.assertEquals('Draft', after_e.Status__c);
        System.assertEquals('Renamed', after_e.Event_Name__c);
    }
}