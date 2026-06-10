/**
 * LeadSelectorTest
 *
 * Verifies {@link LeadSelector#selectByIds} returns the routable Lead
 * field set for the supplied Ids and handles null/empty input gracefully.
 * Slice S2-LMQ-02.
 */
@IsTest
private class LeadSelectorTest {

    @IsTest
    static void testSelectByIdsReturnsRoutableFields() {
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>();

        Lead a = new Lead(LastName = 'Sel A', Company = 'Acme', Theme__c = 'Vet', Country = 'India');
        Lead b = new Lead(LastName = 'Sel B', Company = 'Acme', Theme__c = 'Dental', Country = 'UK');
        insert new List<Lead>{ a, b };

        Test.startTest();
        List<Lead> rows = LeadSelector.selectByIds(new Set<Id>{ a.Id, b.Id });
        Test.stopTest();

        System.assertEquals(2, rows.size(), 'Selector must return both leads');
        Map<Id, Lead> byId = new Map<Id, Lead>(rows);
        System.assertEquals('Vet', byId.get(a.Id).Theme__c, 'Theme__c must be in the field set');
        System.assertEquals('UK', byId.get(b.Id).Country, 'Country must be in the field set');
    }

    @IsTest
    static void testSelectByIdsNullReturnsEmpty() {
        Test.startTest();
        List<Lead> none = LeadSelector.selectByIds(null);
        List<Lead> empty = LeadSelector.selectByIds(new Set<Id>());
        Test.stopTest();

        System.assertEquals(0, none.size(), 'Null input must return an empty list');
        System.assertEquals(0, empty.size(), 'Empty Set input must return an empty list');
    }
}