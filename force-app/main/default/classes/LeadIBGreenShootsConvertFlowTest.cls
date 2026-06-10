/**
 * Test for S2-LMQ-15 AC1 — IB Branded Lead at Status='Green Shoots' converts
 * to an Account; Flow stamps Account.Account_Stage__c = 'Evaluation'.
 */
@IsTest
private class LeadIBGreenShootsConvertFlowTest {

    @IsTest
    static void ibGreenShootsConversion_stampsAccountStageEvaluation() {
        // Fetch IB_Lead Record Type
        Id ibRtId = [
            SELECT Id FROM RecordType
            WHERE SObjectType = 'Lead' AND DeveloperName = 'IB_Lead' LIMIT 1
        ].Id;

        Lead l = new Lead(
            FirstName = 'Test',
            LastName = 'GreenShoots',
            Company = 'Test Distributor Co',
            Email = 'test.greenshoots@example.com',
            MobilePhone = '+919999999999',
            City = 'Dubai',
            State = 'Dubai',
            Country = 'UAE',
            Customer_Query__c = 'Interested in distribution partnership',
            RecordTypeId = ibRtId,
            Status = 'Green Shoots',
            Customer_Category__c = 'Branded',
            Fulfillment_Type__c = 'Indirect',
            Region__c = 'Africa'
        );
        l.put('Interested_Product_Division__c', 'AS Core');
        insert l;

        Test.startTest();
        Database.LeadConvert lc = new Database.LeadConvert();
        lc.setLeadId(l.Id);
        lc.setConvertedStatus('Converted');
        lc.setDoNotCreateOpportunity(true);
        Database.LeadConvertResult lcr = Database.convertLead(lc);
        Test.stopTest();

        System.assert(lcr.isSuccess(), 'Lead conversion should succeed');

        Account a = [SELECT Id, Account_Stage__c FROM Account WHERE Id = :lcr.getAccountId()];
        System.assertEquals('Evaluation', a.Account_Stage__c,
            'Flow must stamp Account_Stage__c = Evaluation on IB Green Shoots conversion');
    }

    @IsTest
    static void nonIbOrNonGreenShoots_doesNotStamp() {
        // Control: Domestic AS Lead at Status=Qualified converts — Account_Stage stays Prospect (default)
        Id asRtId = [
            SELECT Id FROM RecordType
            WHERE SObjectType = 'Lead' AND DeveloperName = 'Domestic_AS_Lead' LIMIT 1
        ].Id;

        // S2-LMQ-16 added VRs that require Customer_Category, Fulfillment_Type, Region, MSO
        // authority before Status=Qualified. Insert as Working first, then switch
        // to Qualified after populating those fields — or bypass by running as an
        // MSO user (MSO_Conversion_Authority__c=true). Simpler: create at
        // Working, then update to Qualified with all required fields populated.
        Lead l = new Lead(
            FirstName = 'Neg', LastName = 'Control',
            Company = 'Control Co',
            Email = 'neg@example.com', MobilePhone = '+919999000000',
            City = 'Pune', State = 'Maharashtra', Country = 'India',
            Customer_Query__c = 'Control path',
            RecordTypeId = asRtId,
            Status = 'Working',
            Customer_Category__c = 'Branded',
            Fulfillment_Type__c = 'Direct',
            Region__c = 'Africa'
        );
        l.put('Interested_Product_Division__c', 'AS Core');
        insert l;

        // Test runs as System Admin — Lead_Only_MSO_Can_Qualify VR has a
        // sysadmin backstop, so direct transition to Qualified works.
        l.Status = 'Qualified';
        update l;

        Test.startTest();
        Database.LeadConvert lc = new Database.LeadConvert();
        lc.setLeadId(l.Id);
        lc.setConvertedStatus('Converted');
        lc.setDoNotCreateOpportunity(true);
        Database.LeadConvertResult lcr = Database.convertLead(lc);
        Test.stopTest();

        System.assert(lcr.isSuccess(), 'Control conversion should succeed');
        Account a = [SELECT Id, Account_Stage__c FROM Account WHERE Id = :lcr.getAccountId()];
        System.assertEquals('Prospect', a.Account_Stage__c,
            'Non-IB Lead conversion must leave Account_Stage__c at default (Prospect)');
    }
}