/**
 * PrimarySharingTriggerHandlerTest
 *
 * Covers the sum-not-over-target constraint: happy path, over-target
 * rejection, non-Approved skip, no-target skip, and bulk aggregation.
 *
 * Introduced by slice S4-PSI-02a.
 */
@IsTest
private class PrimarySharingTriggerHandlerTest {

    private static Target__c seedTarget(Decimal value) {
        Target__c t = new Target__c(
            Period__c        = '2026-M1',
            Category__c      = 'Core',
            Division__c      = 'AS Core',
            Target_Value__c  = value
        );
        insert t;
        return t;
    }

    private static Primary_Sharing__c buildShare(User rep, String status, Decimal value) {
        return new Primary_Sharing__c(
            Rep__c              = rep.Id,
            Period__c           = '2026-M1',
            Category__c         = 'Core',
            Division__c         = 'AS Core',
            BU__c               = 'AS',
            Target_Value__c     = value,
            Status__c           = status,
            Lock_Status__c      = false
        );
    }

    @IsTest
    static void approvedSumBelowTarget_passes() {
        seedTarget(1000);
        User rep = TestDataFactory.createUser();

        Test.startTest();
        insert buildShare(rep, 'Approved', 400);
        Test.stopTest();

        System.assertEquals(1,
            [SELECT COUNT() FROM Primary_Sharing__c WHERE Status__c = 'Approved']);
    }

    @IsTest
    static void approvedSumOverTarget_blocks() {
        seedTarget(1000);
        User rep = TestDataFactory.createUser();

        Test.startTest();
        try {
            insert buildShare(rep, 'Approved', 1500);
            System.assert(false, 'Approved share over Target must be rejected');
        } catch (DmlException e) {
            System.assert(
                e.getMessage().contains('exceeds the Target'),
                'VR-style message must mention exceeding Target; got: ' + e.getMessage()
            );
        }
        Test.stopTest();
    }

    @IsTest
    static void multipleApprovedSharesCrossingTarget_blocked() {
        seedTarget(1000);
        User rep1 = TestDataFactory.createUser();
        User rep2 = TestDataFactory.createUser();
        insert buildShare(rep1, 'Approved', 700);  // OK standalone
        TriggerContext.reset();                    // release before-insert guard for next DML

        Test.startTest();
        try {
            insert buildShare(rep2, 'Approved', 500);  // 700 + 500 = 1200 > 1000
            System.assert(false, 'Second Approved share must fail because bucket total exceeds Target');
        } catch (DmlException e) {
            System.assert(e.getMessage().contains('exceeds the Target'));
        }
        Test.stopTest();
    }

    @IsTest
    static void nonApprovedRows_skipConstraint() {
        seedTarget(1000);
        User rep = TestDataFactory.createUser();

        Test.startTest();
        // 9999 in Draft — way over target but Status != Approved, so allowed.
        insert buildShare(rep, 'Draft', 9999);
        Test.stopTest();

        System.assertEquals(1,
            [SELECT COUNT() FROM Primary_Sharing__c WHERE Status__c = 'Draft']);
    }

    @IsTest
    static void noMatchingTarget_skipsConstraint() {
        // No Target__c inserted for this bucket.
        User rep = TestDataFactory.createUser();

        Test.startTest();
        insert buildShare(rep, 'Approved', 5000);
        Test.stopTest();

        System.assertEquals(1,
            [SELECT COUNT() FROM Primary_Sharing__c WHERE Status__c = 'Approved']);
    }

    @IsTest
    static void update_toApprovedOverTarget_blocks() {
        seedTarget(500);
        User rep = TestDataFactory.createUser();
        Primary_Sharing__c p = buildShare(rep, 'Draft', 600);
        insert p;

        Test.startTest();
        TriggerContext.reset();
        p.Status__c = 'Approved';
        try {
            update p;
            System.assert(false, 'Update to Approved over Target must be rejected');
        } catch (DmlException e) {
            System.assert(e.getMessage().contains('exceeds the Target'));
        }
        Test.stopTest();
    }
}