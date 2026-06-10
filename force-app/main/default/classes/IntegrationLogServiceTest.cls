/**
 * IntegrationLogServiceTest
 *
 * Unit tests for IntegrationLogService.
 * Covers: single write, null/empty safety, bulk insert (200 records), status default.
 * No SeeAllData; no live callouts.
 *
 * BRD ref: F-04 Integration Infrastructure
 */
@isTest
private class IntegrationLogServiceTest {

    // ─── Helper factory ───────────────────────────────────────────────────────

    /**
     * Build a minimal populated IntegrationLogEntry.
     *
     * @param correlationId  UUID to use (unique per test).
     * @param status         Status picklist value; null to test defaulting.
     * @return               Ready-to-use entry.
     */
    private static IntegrationLogService.IntegrationLogEntry buildEntry(
            String correlationId, String status) {

        IntegrationLogService.IntegrationLogEntry e =
                new IntegrationLogService.IntegrationLogEntry();
        e.direction     = 'Outbound';
        e.system_x      = 'SAP';
        e.correlationId = correlationId;
        e.status        = status;
        return e;
    }

    // ─── Test methods ─────────────────────────────────────────────────────────

    /**
     * testWriteLogSingle
     * Verifies that writeLog inserts one record and populates all mapped fields.
     */
    @isTest
    static void testWriteLogSingle() {
        String corrId = 'SINGLE-' + String.valueOf(Datetime.now().getTime());
        corrId = corrId.left(36);

        IntegrationLogService.IntegrationLogEntry entry = buildEntry(corrId, 'Success');
        entry.requestPayload  = '{"key":"value"}';
        entry.responsePayload = '{"result":"ok"}';

        Test.startTest();
        Integration_Log__c result = IntegrationLogService.writeLog(entry);
        Test.stopTest();

        System.assertNotEquals(null, result.Id,
                'Inserted record should have an Id');

        Integration_Log__c saved = [
            SELECT Direction__c, System__c, CorrelationId__c, Status__c,
                   RequestPayload__c, ResponsePayload__c, Timestamp__c
            FROM   Integration_Log__c
            WHERE  Id = :result.Id
        ];
        System.assertEquals('Outbound',          saved.Direction__c,      'Direction mismatch');
        System.assertEquals('SAP',               saved.System__c,         'System mismatch');
        System.assertEquals(corrId,              saved.CorrelationId__c,  'CorrelationId mismatch');
        System.assertEquals('Success',           saved.Status__c,         'Status mismatch');
        System.assertEquals('{"key":"value"}',   saved.RequestPayload__c, 'RequestPayload mismatch');
        System.assertEquals('{"result":"ok"}',   saved.ResponsePayload__c,'ResponsePayload mismatch');
        System.assertNotEquals(null,             saved.Timestamp__c,      'Timestamp must be set by service');
    }

    /**
     * testWriteLogNullSafety
     * Verifies that writeLogs(null) and writeLogs(empty list) return without throwing.
     */
    @isTest
    static void testWriteLogNullSafety() {
        Test.startTest();
        List<Integration_Log__c> fromNull  = IntegrationLogService.writeLogs(null);
        List<Integration_Log__c> fromEmpty = IntegrationLogService.writeLogs(
                new List<IntegrationLogService.IntegrationLogEntry>());
        Test.stopTest();

        System.assertNotEquals(null, fromNull,
                'writeLogs(null) must return an empty list, not null');
        System.assertEquals(0, fromNull.size(),
                'writeLogs(null) must return an empty list');

        System.assertNotEquals(null, fromEmpty,
                'writeLogs(empty) must return an empty list, not null');
        System.assertEquals(0, fromEmpty.size(),
                'writeLogs(empty) must return an empty list');
    }

    /**
     * testWriteLogsBulk200
     * Verifies that 200 entries are inserted via a single DML statement.
     * Governor-limit proxy: entire insertion must complete within Test.startTest/stopTest
     * with 200 entries and no DML count exception.
     */
    @isTest
    static void testWriteLogsBulk200() {
        List<IntegrationLogService.IntegrationLogEntry> entries =
                new List<IntegrationLogService.IntegrationLogEntry>();

        for (Integer i = 0; i < 200; i++) {
            String corrId = 'BULK-' + String.valueOf(i).leftPad(10, '0') + '-XXXXXX';
            corrId = corrId.left(36);
            entries.add(buildEntry(corrId, 'Success'));
        }

        Test.startTest();
        List<Integration_Log__c> results = IntegrationLogService.writeLogs(entries);
        Test.stopTest();

        System.assertEquals(200, results.size(),
                'writeLogs must return 200 records');
        for (Integration_Log__c r : results) {
            System.assertNotEquals(null, r.Id,
                    'Each inserted record must have an Id');
        }

        Integer dbCount = [SELECT COUNT() FROM Integration_Log__c];
        System.assertEquals(200, dbCount,
                '200 records must be in the database after bulk insert');
    }

    /**
     * testStatusDefault
     * Verifies that when status is null, the service defaults Status__c to 'Pending'.
     */
    @isTest
    static void testStatusDefault() {
        String corrId = 'DEFAULT-STATUS-' + String.valueOf(Datetime.now().getTime());
        corrId = corrId.left(36);

        IntegrationLogService.IntegrationLogEntry entry = buildEntry(corrId, null);

        Test.startTest();
        Integration_Log__c result = IntegrationLogService.writeLog(entry);
        Test.stopTest();

        Integration_Log__c saved = [
            SELECT Status__c
            FROM   Integration_Log__c
            WHERE  Id = :result.Id
        ];
        System.assertEquals('Pending', saved.Status__c,
                'Status must default to Pending when not supplied');
    }
}