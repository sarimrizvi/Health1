/**
 * LeadAssignmentServiceTest
 *
 * Validates {@link LeadAssignmentService} routing logic introduced by
 * slice S2-LMQ-02. Uses the @TestVisible matrixOverride seam to inject
 * synthetic LeadAssignmentMatrix__mdt rows because Apex tests cannot
 * insert Custom Metadata Type records via DML.
 *
 * Coverage:
 *   - Empty matrix → no assignment, no exception (inert mode)
 *   - Matching active row → OwnerId mutated
 *   - Non-matching row → OwnerId untouched
 *   - Inactive row skipped
 *   - Wildcard (null Theme) row matches any Lead
 *   - Invalid Assigned_User_Id__c → null fallback (no exception)
 *   - Bulk 200 leads → no governor limits
 */
@IsTest
private class LeadAssignmentServiceTest {

    private static Id runningUserId() {
        return UserInfo.getUserId();
    }

    private static LeadAssignmentMatrix__mdt buildRow(String themeFilter, String assignedUserId, Boolean active) {
        LeadAssignmentMatrix__mdt row = new LeadAssignmentMatrix__mdt();
        row.Theme__c = themeFilter;
        row.Assigned_User_Id__c = assignedUserId;
        row.Is_Active__c = active;
        return row;
    }

    @IsTest
    static void testEmptyMatrixIsInert() {
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>();

        Lead l = new Lead(LastName = 'Inert Lead', Company = 'Acme', Theme__c = 'Vet');
        Id ownerBefore = runningUserId();

        Test.startTest();
        insert l;
        Test.stopTest();

        Lead reloaded = [SELECT Id, OwnerId FROM Lead WHERE Id = :l.Id];
        System.assertEquals(
            ownerBefore,
            reloaded.OwnerId,
            'Empty matrix must leave OwnerId at the inserting user (platform default)'
        );
    }

    @IsTest
    static void testMatchingThemeRouteAssignsOwner() {
        Id targetUserId = runningUserId();
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>{
            buildRow('Dental', targetUserId, true)
        };

        Lead l = new Lead(LastName = 'Match', Company = 'Acme', Theme__c = 'Dental');

        Test.startTest();
        insert l;
        Test.stopTest();

        Lead reloaded = [SELECT Id, OwnerId FROM Lead WHERE Id = :l.Id];
        System.assertEquals(
            targetUserId,
            reloaded.OwnerId,
            'Matching active row must mutate OwnerId to Assigned_User_Id__c'
        );
    }

    @IsTest
    static void testNonMatchingThemeLeavesOwner() {
        Id otherUserId = runningUserId();
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>{
            buildRow('Dental', otherUserId, true)
        };

        Lead l = new Lead(LastName = 'NoMatch', Company = 'Acme', Theme__c = 'Vet');
        Id expectedOwner = runningUserId();

        Test.startTest();
        insert l;
        Test.stopTest();

        Lead reloaded = [SELECT Id, OwnerId FROM Lead WHERE Id = :l.Id];
        System.assertEquals(
            expectedOwner,
            reloaded.OwnerId,
            'Non-matching row must leave OwnerId at the inserting user'
        );
    }

    @IsTest
    static void testInactiveRowIsSkipped() {
        Id targetUserId = runningUserId();
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>{
            buildRow('Vet', targetUserId, false)
        };

        Lead l = new Lead(LastName = 'Inactive Match', Company = 'Acme', Theme__c = 'Vet');
        Id expectedOwner = runningUserId();

        Test.startTest();
        insert l;
        Test.stopTest();

        Lead reloaded = [SELECT Id, OwnerId FROM Lead WHERE Id = :l.Id];
        System.assertEquals(
            expectedOwner,
            reloaded.OwnerId,
            'Inactive row must NOT route the lead'
        );
    }

    @IsTest
    static void testNullThemeIsWildcard() {
        Id targetUserId = runningUserId();
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>{
            buildRow(null, targetUserId, true)
        };

        Lead l = new Lead(LastName = 'Wildcard', Company = 'Acme', Theme__c = 'Opthal');

        Test.startTest();
        insert l;
        Test.stopTest();

        Lead reloaded = [SELECT Id, OwnerId FROM Lead WHERE Id = :l.Id];
        System.assertEquals(
            targetUserId,
            reloaded.OwnerId,
            'Null Theme criteria must be a wildcard and match any lead'
        );
    }

    @IsTest
    static void testInvalidUserIdFallsBack() {
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>{
            buildRow('Medical', 'NOT_A_REAL_ID', true)
        };

        Lead l = new Lead(LastName = 'Bad Id', Company = 'Acme', Theme__c = 'Medical');
        Id expectedOwner = runningUserId();

        Test.startTest();
        insert l;
        Test.stopTest();

        Lead reloaded = [SELECT Id, OwnerId FROM Lead WHERE Id = :l.Id];
        System.assertEquals(
            expectedOwner,
            reloaded.OwnerId,
            'Invalid Assigned_User_Id__c must fall back without throwing'
        );
    }

    @IsTest
    static void testBulkInsertNoGovernorLimits() {
        Id targetUserId = runningUserId();
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>{
            buildRow('CosmoDerma', targetUserId, true)
        };

        List<Lead> leadBatch = new List<Lead>();
        for (Integer i = 0; i < 200; i++) {
            leadBatch.add(new Lead(
                LastName = 'BulkLead ' + i,
                Company = 'BulkCo',
                Theme__c = 'CosmoDerma'
            ));
        }

        Test.startTest();
        insert leadBatch;
        Test.stopTest();

        Integer routed = [
            SELECT count()
            FROM Lead
            WHERE LastName LIKE 'BulkLead %' AND OwnerId = :targetUserId
        ];
        System.assertEquals(
            200,
            routed,
            'All 200 bulk leads with matching Theme must be routed to the matrix-assigned user'
        );
    }
}