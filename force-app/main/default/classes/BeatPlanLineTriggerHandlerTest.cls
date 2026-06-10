@IsTest
private class BeatPlanLineTriggerHandlerTest {

    @IsTest
    static void stamps_planned_times_on_link() {
        Account a = TestDataFactory.createAccount();
        Visit__c v = new Visit__c(Account__c = a.Id, Call_Type__c = 'Sales Call',
            Visit_Status__c = 'Planned', Planning_Status__c = 'Planned');
        insert v;

        SObject bp = Schema.getGlobalDescribe().get('Beat_Plan__c').newSObject();
        bp.put('Plan_Period__c', 'Weekly');
        bp.put('Plan_Week_Start__c', Date.today().toStartOfWeek().addDays(1));
        bp.put('Status__c', 'Draft');
        insert bp;

        Beat_Plan_Line__c bpl = new Beat_Plan_Line__c(
            Beat_Plan__c = (Id) bp.get('Id'),
            Account__c = a.Id,
            Planned_Visit_Date__c = Date.today().addDays(1),
            Start_Time__c = Time.newInstance(9, 0, 0, 0),
            End_Time__c = Time.newInstance(10, 30, 0, 0)
        );
        insert bpl;

        Test.startTest();
        bpl.Generated_Visit__c = v.Id;
        update bpl;
        Test.stopTest();

        Visit__c refreshed = [SELECT Planned_Start_Time__c, Planned_End_Time__c FROM Visit__c WHERE Id = :v.Id];
        System.assertEquals(Time.newInstance(9, 0, 0, 0), refreshed.Planned_Start_Time__c, 'Start time should be stamped');
        System.assertEquals(Time.newInstance(10, 30, 0, 0), refreshed.Planned_End_Time__c, 'End time should be stamped');
    }
}