@isTest
private class EventsCalendarControllerTest {

    @isTest
    static void returnsEventsInRange() {
        Event__c e1 = new Event__c(
            Event_Name__c = 'CME Mumbai',
            Type__c = 'Conference',
            Start_Date__c = Date.today().addDays(2),
            End_Date__c = Date.today().addDays(2),
            Status__c = 'Draft',
            Submission_Delay_Reason__c = 'Test fixture - late event'
        );
        Event__c e2 = new Event__c(
            Event_Name__c = 'Workshop Delhi',
            Type__c = 'Workshop',
            Start_Date__c = Date.today().addDays(10),
            End_Date__c = Date.today().addDays(11),
            Status__c = 'Draft',
            Submission_Delay_Reason__c = 'Test fixture - late event'
        );
        insert new List<Event__c>{ e1, e2 };

        Test.startTest();
        List<EventsCalendarController.CalEvent> events =
            EventsCalendarController.getEventsInRange(Date.today(), Date.today().addDays(30));
        Test.stopTest();

        System.assertEquals(2, events.size(), 'expected 2 events in range');
    }

    @isTest
    static void returnsEmptyForNullRange() {
        List<EventsCalendarController.CalEvent> events =
            EventsCalendarController.getEventsInRange(null, null);
        System.assertEquals(0, events.size(), 'null range yields no events');
    }

    @isTest
    static void excludesEventsOutsideRange() {
        Event__c future = new Event__c(
            Event_Name__c = 'Far Future',
            Type__c = 'Conference',
            Start_Date__c = Date.today().addDays(120),
            End_Date__c = Date.today().addDays(121),
            Status__c = 'Draft'
        );
        insert future;

        List<EventsCalendarController.CalEvent> events =
            EventsCalendarController.getEventsInRange(Date.today(), Date.today().addDays(30));
        System.assertEquals(0, events.size(), 'event 4 months out should not appear');
    }
}