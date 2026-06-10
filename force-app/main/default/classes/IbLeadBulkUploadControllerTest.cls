/**
 * IbLeadBulkUploadControllerTest
 *
 * Validates the bulk-insert path used by the ibLeadBulkUpload LWC.
 * Slice S2-LMQ-03.4 — `insertLeads` now takes a JSON `String jsonRows`
 * parameter, so every test serialises its `List<IbLeadBulkUploadDTO>`
 * fixture with `JSON.serialize(...)` before invoking the controller.
 * That exercises the same `JSON.deserialize` code path the real LWC
 * call uses at runtime, unlike the pre-S2-LMQ-03.4 tests which passed
 * pre-built DTOs directly and silently skipped the deserialisation
 * layer entirely.
 *
 * Coverage:
 *   - Happy path: 3 valid rows insert with success=true and ids set
 *   - Empty input: returns empty result list (empty JSON array)
 *   - Null input: returns empty result list (null string)
 *   - Blank input: returns empty result list (empty string)
 *   - Bad row in mixed batch: success=false with message; other rows succeed
 *   - Bulk 200: all 200 insert; LeadAssignmentService runs (still inert
 *     because no matrix rows)
 *   - LeadSource tagging: every inserted lead has Other_Lead_Source__c='IB Bulk Upload'
 *   - Malformed JSON: surfaces as AuraHandledException
 */
@IsTest
private class IbLeadBulkUploadControllerTest {

    private static IbLeadBulkUploadDTO buildDto(
            Integer idx, String last, String company, String theme) {
        IbLeadBulkUploadDTO dto = new IbLeadBulkUploadDTO();
        dto.rowIndex  = idx;
        dto.firstName = 'F' + idx;
        dto.lastName  = last;
        dto.company   = company;
        dto.email     = 'row' + idx + '@example.com';
        dto.phone     = '+1 555 010 ' + idx;
        dto.country   = 'India';
        dto.theme     = theme;
        return dto;
    }

    private static String serialiseRows(List<IbLeadBulkUploadDTO> rows) {
        return JSON.serialize(rows);
    }

    @IsTest
    static void testHappyPathInsertsThreeRows() {
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>();

        List<IbLeadBulkUploadDTO> rows =
            new List<IbLeadBulkUploadDTO>{
                buildDto(1, 'Alpha', 'Acme', 'Vet'),
                buildDto(2, 'Beta',  'Acme', 'Dental'),
                buildDto(3, 'Gamma', 'Acme', 'Medical')
            };

        Test.startTest();
        List<IbLeadBulkUploadResultDTO> results =
            IbLeadBulkUploadController.insertLeads(serialiseRows(rows));
        Test.stopTest();

        System.assertEquals(3, results.size(), 'Result list size must equal input size');
        for (IbLeadBulkUploadResultDTO r : results) {
            System.assertEquals(true, r.success, 'Row ' + r.rowIndex + ' should have inserted: ' + r.message);
            System.assertNotEquals('', r.leadId, 'Row ' + r.rowIndex + ' should have a Lead Id');
        }
        Integer persisted = [SELECT count() FROM Lead WHERE Company = 'Acme' AND LastName IN ('Alpha','Beta','Gamma')];
        System.assertEquals(3, persisted, '3 leads should be persisted in the database');
    }

    @IsTest
    static void testEmptyAndNullInput() {
        Test.startTest();
        List<IbLeadBulkUploadResultDTO> emptyArrayResult =
            IbLeadBulkUploadController.insertLeads('[]');
        List<IbLeadBulkUploadResultDTO> nullResult =
            IbLeadBulkUploadController.insertLeads(null);
        List<IbLeadBulkUploadResultDTO> blankResult =
            IbLeadBulkUploadController.insertLeads('');
        Test.stopTest();

        System.assertEquals(0, emptyArrayResult.size(), 'Empty JSON array must return an empty list');
        System.assertEquals(0, nullResult.size(),       'Null string must return an empty list');
        System.assertEquals(0, blankResult.size(),      'Blank string must return an empty list');
    }

    @IsTest
    static void testBadRowInMixedBatchReportsErrorWithoutAbortingBatch() {
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>();

        // Row 2 has null LastName — LastName is the required field that
        // Salesforce will reject on Lead insert. Lead.Company is nillable
        // on this org (Healthium permits company-less individual leads), so
        // we cannot use null Company to drive a deterministic failure.
        IbLeadBulkUploadDTO bad = buildDto(2, null, 'Acme', 'Vet');

        List<IbLeadBulkUploadDTO> rows =
            new List<IbLeadBulkUploadDTO>{
                buildDto(1, 'Good',  'Acme', 'Vet'),
                bad,
                buildDto(3, 'Good3', 'Acme', 'Dental')
            };

        Test.startTest();
        List<IbLeadBulkUploadResultDTO> results =
            IbLeadBulkUploadController.insertLeads(serialiseRows(rows));
        Test.stopTest();

        System.assertEquals(3, results.size(), 'All input rows must produce a result');
        System.assertEquals(true,  results[0].success, 'Row 1 should succeed');
        System.assertEquals(false, results[1].success, 'Row 2 should fail because LastName is required');
        System.assertNotEquals('', results[1].message, 'Failure row must carry an error message');
        System.assertEquals(true,  results[2].success, 'Row 3 should succeed independently');
    }

    @IsTest
    static void testBulkInsert200() {
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>();

        List<IbLeadBulkUploadDTO> rows =
            new List<IbLeadBulkUploadDTO>();
        for (Integer i = 0; i < 200; i++) {
            rows.add(buildDto(i, 'BulkLast ' + i, 'BulkCo', 'CosmoDerma'));
        }

        Test.startTest();
        List<IbLeadBulkUploadResultDTO> results =
            IbLeadBulkUploadController.insertLeads(serialiseRows(rows));
        Test.stopTest();

        System.assertEquals(200, results.size(), 'Must return 200 results');
        Integer good = 0;
        for (IbLeadBulkUploadResultDTO r : results) {
            if (r.success) good++;
        }
        System.assertEquals(200, good, 'All 200 must insert successfully');
    }

    @IsTest
    static void testLeadSourceTaggedAsIbBulkUpload() {
        LeadAssignmentService.matrixOverride = new List<LeadAssignmentMatrix__mdt>();

        List<IbLeadBulkUploadDTO> rows =
            new List<IbLeadBulkUploadDTO>{
                buildDto(1, 'TagTest', 'TagCo', 'Vet')
            };

        Test.startTest();
        List<IbLeadBulkUploadResultDTO> results =
            IbLeadBulkUploadController.insertLeads(serialiseRows(rows));
        Test.stopTest();

        System.assertEquals(1, results.size(), 'One result expected');
        System.assertEquals(true, results[0].success, 'Insert should succeed');

        Lead persisted = [SELECT LeadSource, Other_Lead_Source__c FROM Lead WHERE Id = :results[0].leadId];
        System.assertEquals('Others', persisted.LeadSource, 'LeadSource must be Others');
        System.assertEquals('IB Bulk Upload', persisted.Other_Lead_Source__c, 'Other_Lead_Source__c must be tagged');
    }

    @IsTest
    static void testMalformedJsonSurfacesAuraHandledException() {
        Test.startTest();
        Boolean threw = false;
        try {
            IbLeadBulkUploadController.insertLeads('{not valid json');
        } catch (AuraHandledException e) {
            threw = true;
        }
        Test.stopTest();

        System.assertEquals(true, threw, 'Malformed JSON must surface as AuraHandledException');
    }
}