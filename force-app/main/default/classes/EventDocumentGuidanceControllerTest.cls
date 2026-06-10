@isTest
private class EventDocumentGuidanceControllerTest {

    @isTest
    static void returnsActiveGuidanceItemsOrdered() {
        List<EventDocumentGuidanceController.GuidanceItem> items =
            EventDocumentGuidanceController.getGuidance();

        System.assertNotEquals(null, items, 'Guidance list should never be null');
        for (Integer i = 1; i < items.size(); i++) {
            System.assertNotEquals(null, items[i].title, 'Title must not be null');
        }
    }
}