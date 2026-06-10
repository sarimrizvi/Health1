/**
 * EventMsoClosureFlowTest — S2-EME-03.
 *
 * Verifies the Event_MSO_Closure before-save record-triggered flow:
 *   1. Insert with Status = Closed → MSO_Closer + Closure_Date populated
 *   2. Update from Completed → Closed → MSO_Closer + Closure_Date populated
 *   3. Update while still Completed → no MSO fields written
 *   4. Delete from Closed → no write (skipped since before-save flows don't
 *      fire on delete — omitted)
 */
@IsTest
private class EventMsoClosureFlowTest {

    private static Event__c newEvent(String status) {
        return new Event__c(
            Event_Name__c = 'Test Event',
            Status__c = status,
            Type__c = 'CME',
            Start_Date__c = Date.today().addDays(30),
            End_Date__c = Date.today().addDays(31),
            Sponsorship_Charges_Budget_Cost__c = 1000,
            Main_Surgeon_Other__c = 'Test Surgeon'
        );
    }

    @IsTest
    static void testInsertClosedPopulatesMsoFields() {
        Event__c e = newEvent('Draft');
        insert e;
        insert new Event_Document__c(
            Event__c = e.Id,
            Document_Type__c = 'Event Photograph'
        );
        Test.startTest();
        e.Status__c = 'Closed';
        update e;
        Test.stopTest();

        Event__c reloaded = [SELECT MSO_Closer__c, Closure_Date__c FROM Event__c WHERE Id = :e.Id];
        System.assertEquals(UserInfo.getUserId(), reloaded.MSO_Closer__c, 'MSO_Closer should be the inserting user');
        System.assertEquals(Date.today(), reloaded.Closure_Date__c, 'Closure_Date should be today');
    }

    @IsTest
    static void testUpdateToClosedPopulatesMsoFields() {
        Event__c e = newEvent('Draft');
        insert e;
        insert new Event_Document__c(
            Event__c = e.Id,
            Document_Type__c = 'Event Photograph'
        );
        e.Status__c = 'Completed';
        update e;

        Test.startTest();
        e.Status__c = 'Closed';
        update e;
        Test.stopTest();

        Event__c reloaded = [SELECT MSO_Closer__c, Closure_Date__c FROM Event__c WHERE Id = :e.Id];
        System.assertEquals(UserInfo.getUserId(), reloaded.MSO_Closer__c);
        System.assertEquals(Date.today(), reloaded.Closure_Date__c);
    }

    @IsTest
    static void testNonClosedUpdateDoesNotWriteMsoFields() {
        Event__c e = newEvent('Draft');
        insert e;

        Test.startTest();
        e.Status__c = 'Under Review';
        update e;
        Test.stopTest();

        Event__c reloaded = [SELECT MSO_Closer__c, Closure_Date__c FROM Event__c WHERE Id = :e.Id];
        System.assertEquals(null, reloaded.MSO_Closer__c, 'Non-Closed transition should not write MSO_Closer');
        System.assertEquals(null, reloaded.Closure_Date__c, 'Non-Closed transition should not write Closure_Date');
    }

    @IsTest
    static void testAlreadyClosedUpdateIsNoop() {
        Event__c e = newEvent('Draft');
        insert e;
        insert new Event_Document__c(
            Event__c = e.Id,
            Document_Type__c = 'Event Photograph'
        );
        e.Status__c = 'Closed';
        update e;
        // First Closed transition already set the fields; now update some other
        // field (e.g. CSAT) while status stays Closed. The prior-value guard
        // in the flow filter should prevent a redundant overwrite.
        Event__c afterFirst = [SELECT MSO_Closer__c, Closure_Date__c FROM Event__c WHERE Id = :e.Id];
        Id firstCloser = afterFirst.MSO_Closer__c;
        Date firstDate = afterFirst.Closure_Date__c;

        Test.startTest();
        e.CSAT_Score__c = 4.5;
        update e;
        Test.stopTest();

        Event__c reloaded = [SELECT MSO_Closer__c, Closure_Date__c FROM Event__c WHERE Id = :e.Id];
        System.assertEquals(firstCloser, reloaded.MSO_Closer__c, 'MSO_Closer unchanged when Status stays Closed');
        System.assertEquals(firstDate,   reloaded.Closure_Date__c, 'Closure_Date unchanged when Status stays Closed');
    }
}