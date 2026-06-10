@isTest
private class EventDocumentChecklistControllerTest {

    private static Event__c makeEvent() {
        Event__c e = new Event__c(
            Event_Name__c = 'Checklist Test Event',
            Type__c = 'Conference',
            Start_Date__c = Date.today().addDays(30),
            End_Date__c = Date.today().addDays(30),
            Hospital_Other__c = 'Test Hospital',
            Main_Surgeon_Other__c = 'Test Surgeon',
            Status__c = 'Draft'
        );
        insert e;
        return e;
    }

    @isTest
    static void getChecklist_returnsEmpty_whenNullId() {
        EventDocumentChecklistController.ChecklistResult res =
            EventDocumentChecklistController.getChecklist(null);
        System.assertNotEquals(null, res);
        System.assertNotEquals(null, res.helpText);
        System.assertEquals('No event context', res.status);
    }

    @isTest
    static void getChecklist_marksNotUploaded_whenNoDocs() {
        Event__c e = makeEvent();
        EventDocumentChecklistController.ChecklistResult res =
            EventDocumentChecklistController.getChecklist(e.Id);
        System.assertEquals(1, res.items.size(), 'one required type expected');
        System.assertEquals('Event Photograph', res.items[0].documentType);
        System.assertEquals(false, res.items[0].uploaded);
        System.assertEquals(0, res.items[0].count);
    }

    @isTest
    static void getChecklist_marksUploaded_whenChildExists() {
        Event__c e = makeEvent();
        insert new Event_Document__c(
            Event__c = e.Id,
            Document_Type__c = 'Event Photograph'
        );
        EventDocumentChecklistController.ChecklistResult res =
            EventDocumentChecklistController.getChecklist(e.Id);
        System.assertEquals(true, res.items[0].uploaded);
        System.assertEquals(1, res.items[0].count);
    }
}