/**
 * SecondarySalesApprovalControllerTest
 *
 * Covers both controller methods: getPendingForManager (hierarchy filter
 * + status filter) and updateApproval (both actions + error paths).
 *
 * Introduced by slice S2-SSC-03.
 */
@IsTest
private class SecondarySalesApprovalControllerTest {

    private static Id rtId() {
        return Schema.SObjectType.Secondary_Sales__c
            .getRecordTypeInfosByDeveloperName()
            .get('Domestic_AS_Secondary_Sale')
            .getRecordTypeId();
    }

    private static Secondary_Sales__c newSale(Id ownerId, String status) {
        return new Secondary_Sales__c(
            RecordTypeId       = rtId(),
            Sale_Date__c       = Date.today(),
            Quantity__c        = 2,
            Unit_Price__c      = 50,
            Approval_Status__c = status,
            OwnerId            = ownerId
        );
    }

    // -------------------------------------------------------------------
    // getPendingForManager
    // -------------------------------------------------------------------

    private static Id sysAdminProfileId() {
        return [SELECT Id FROM Profile WHERE Name = 'System Administrator' LIMIT 1].Id;
    }

    @IsTest
    static void getPending_returnsOnlyDirectReportPendingRows() {
        // Manager runs on System Administrator so the sharing model doesn't
        // block read — in prod, OWD/hierarchy sharing rules do this work;
        // in this test, role hierarchy isn't seeded, so we give the manager
        // admin access to prove the filter logic in isolation.
        User manager = TestDataFactory.createUser(
            new Map<String, Object>{ 'ProfileId' => sysAdminProfileId() }
        );
        User rep     = TestDataFactory.createUser(
            new Map<String, Object>{ 'ManagerId' => manager.Id }
        );
        User otherRep = TestDataFactory.createUser();  // not a report

        // Assigning OwnerId to a user requires the target user to have
        // read access. Insert each record as the intended owner via runAs
        // so the ownership transfer is implicit (no TRANSFER_REQUIRES_READ).
        System.runAs(rep) {
            insert new List<Secondary_Sales__c>{
                newSale(rep.Id, 'Pending'),
                newSale(rep.Id, 'Approved')
            };
        }
        System.runAs(otherRep) {
            insert newSale(otherRep.Id, 'Pending');
        }

        Test.startTest();
        List<SecondarySalesApprovalController.PendingRow> rows;
        System.runAs(manager) {
            rows = SecondarySalesApprovalController.getPendingForManager();
        }
        Test.stopTest();

        System.assertEquals(1, rows.size(),
            'Must return only the 1 Pending row from the direct report; filter out Approved + other-manager rows');
        System.assertNotEquals(null, rows[0].ownerName,
            'Owner.Name must be populated when Owner exists — exercises the non-null branch');
    }

    @IsTest
    static void getPending_noReports_returnsEmpty() {
        User lonelyManager = TestDataFactory.createUser();

        Test.startTest();
        List<SecondarySalesApprovalController.PendingRow> rows;
        System.runAs(lonelyManager) {
            rows = SecondarySalesApprovalController.getPendingForManager();
        }
        Test.stopTest();

        System.assertEquals(0, rows.size(), 'Manager with no direct reports sees zero rows');
    }

    // -------------------------------------------------------------------
    // updateApproval — happy paths
    // -------------------------------------------------------------------

    @IsTest
    static void updateApproval_approve_flipsStatusAndStampsAuditFields() {
        Secondary_Sales__c sale = newSale(UserInfo.getUserId(), 'Pending');
        insert sale;

        String body = JSON.serialize(new Map<String, Object>{
            'ids'    => new List<Id>{ sale.Id },
            'action' => 'Approve'
        });

        Test.startTest();
        SecondarySalesApprovalController.updateApproval(body);
        Test.stopTest();

        Secondary_Sales__c reloaded = [
            SELECT Approval_Status__c, Approved_By__c, Approved_Date__c
            FROM Secondary_Sales__c WHERE Id = :sale.Id
        ];
        System.assertEquals('Approved', reloaded.Approval_Status__c);
        System.assertEquals(UserInfo.getUserId(), reloaded.Approved_By__c);
        System.assertEquals(Date.today(), reloaded.Approved_Date__c);
    }

    @IsTest
    static void updateApproval_reject_flipsStatus() {
        Secondary_Sales__c sale = newSale(UserInfo.getUserId(), 'Pending');
        insert sale;

        String body = JSON.serialize(new Map<String, Object>{
            'ids'    => new List<Id>{ sale.Id },
            'action' => 'Reject',
            'reason' => 'Test rejection'
        });

        Test.startTest();
        SecondarySalesApprovalController.updateApproval(body);
        Test.stopTest();

        Secondary_Sales__c reloaded = [
            SELECT Approval_Status__c FROM Secondary_Sales__c WHERE Id = :sale.Id
        ];
        System.assertEquals('Rejected', reloaded.Approval_Status__c);
    }

    // -------------------------------------------------------------------
    // updateApproval — failure paths
    // -------------------------------------------------------------------

    @IsTest
    static void updateApproval_blankBody_throws() {
        Test.startTest();
        try {
            SecondarySalesApprovalController.updateApproval('');
            System.assert(false, 'Blank body must throw');
        } catch (AuraHandledException e) {
            // expected
        }
        Test.stopTest();
    }

    @IsTest
    static void updateApproval_malformedJson_throws() {
        Test.startTest();
        try {
            SecondarySalesApprovalController.updateApproval('{this is not json');
            System.assert(false, 'Malformed JSON must throw');
        } catch (AuraHandledException e) {
            // expected
        }
        Test.stopTest();
    }

    @IsTest
    static void updateApproval_emptyIds_throws() {
        String body = JSON.serialize(new Map<String, Object>{
            'ids' => new List<Id>(), 'action' => 'Approve'
        });
        Test.startTest();
        try {
            SecondarySalesApprovalController.updateApproval(body);
            System.assert(false, 'Empty ids list must throw');
        } catch (AuraHandledException e) {
            // expected
        }
        Test.stopTest();
    }

    @IsTest
    static void updateApproval_badAction_throws() {
        Secondary_Sales__c sale = newSale(UserInfo.getUserId(), 'Pending');
        insert sale;
        String body = JSON.serialize(new Map<String, Object>{
            'ids' => new List<Id>{ sale.Id }, 'action' => 'Maybe'
        });
        Test.startTest();
        try {
            SecondarySalesApprovalController.updateApproval(body);
            System.assert(false, 'Unknown action must throw');
        } catch (AuraHandledException e) {
            // expected
        }
        Test.stopTest();
    }
}