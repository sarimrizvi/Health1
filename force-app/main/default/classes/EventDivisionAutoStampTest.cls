@isTest
private class EventDivisionAutoStampTest {

    @isTest
    static void asUser_sees_field_readonly_AND_division_stamped_to_AdvancedSurgery() {
        User asUser = [
            SELECT Id, Username, BU__c, Profile.Name
            FROM User
            WHERE BU__c = 'AS' AND IsActive = true
                AND Profile.Name = 'Standard User'
                AND Username LIKE '%hmt.com.poc.invalid.devorg%'
            LIMIT 1
        ];
        System.debug('TEST_USER: ' + asUser.Username + ' BU=' + asUser.BU__c);

        Test.startTest();
        System.runAs(asUser) {
            Schema.DescribeFieldResult d = Event__c.Applicable_Vertical__c.getDescribe();
            System.assertEquals(true,  d.isAccessible(), 'AS user should READ Applicable_Vertical');
            System.assertEquals(false, d.isUpdateable(), 'AS user should NOT have Edit on Applicable_Vertical (FLS revoked)');
            System.assertEquals(false, d.isCreateable(), 'AS user should NOT have Create on Applicable_Vertical (FLS revoked)');

            Event__c e = new Event__c(
                Event_Name__c = 'AS-User Division Test',
                Type__c = 'Conference',
                Start_Date__c = Date.today().addDays(30),
                End_Date__c = Date.today().addDays(30),
                Approximate_Attendees__c = 5,
                Hospital_Other__c = 'X',
                Main_Surgeon_Other__c = 'Y',
                Status__c = 'Draft'
            );
            insert e;

            Event__c after_e = [SELECT Applicable_Vertical__c, RecordType.DeveloperName FROM Event__c WHERE Id = :e.Id];
            System.assertEquals('Advanced Surgery', after_e.Applicable_Vertical__c,
                'Flow must auto-stamp Division=Advanced Surgery for an AS user');
            System.debug('STAMPED: division=' + after_e.Applicable_Vertical__c + ' rt=' + after_e.RecordType.DeveloperName);
        }
        Test.stopTest();
    }
}