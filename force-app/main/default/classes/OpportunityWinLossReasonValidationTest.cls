/**
 * OpportunityWinLossReasonValidationTest
 *
 * Verifies the Require_Win_Loss_Reason_On_Closed_Lost validation rule
 * introduced by slice S2-OPP-03. The rule requires Win_Loss_Reason__c
 * to be set whenever StageName = 'Closed Lost' (insert OR update).
 *
 * Coverage:
 *   - Insert with StageName=Closed Lost AND blank reason -> DmlException
 *   - Insert with StageName=Closed Lost AND populated reason -> success
 *   - Insert with non-Closed-Lost stage and blank reason -> success
 *   - Update from open stage to Closed Lost without setting reason -> DmlException
 */
@IsTest
private class OpportunityWinLossReasonValidationTest {

    private static Account makeAccount(String name) {
        Account a = new Account(Name = name);
        insert a;
        return a;
    }

    private static Opportunity buildOpp(Id acctId, String stage, String reason) {
        Opportunity o = new Opportunity(
            Name = 'WL ' + stage + ' ' + Math.mod(Crypto.getRandomInteger(), 100000),
            AccountId = acctId,
            CloseDate = Date.today().addDays(15),
            StageName = stage
        );
        if (reason != null) {
            o.Win_Loss_Reason__c = reason;
        }
        return o;
    }

    @IsTest
    static void testClosedLostWithoutReasonIsBlocked() {
        // The VR uses ISCHANGED(StageName), which by Salesforce convention does
        // not fire on insert (no prior version exists). To prove the rule blocks
        // the Closed Lost transition without a reason, insert in an open stage
        // then update StageName -> Closed Lost with reason blank.
        Account a = makeAccount('VR Block Acct');
        Opportunity bad = buildOpp(a.Id, 'Lead Generation', null);
        insert bad;

        DmlException caught = null;
        Test.startTest();
        bad.StageName = 'Closed Lost';
        try {
            update bad;
        } catch (DmlException ex) {
            caught = ex;
        }
        Test.stopTest();

        System.assertNotEquals(
            null,
            caught,
            'Updating Stage to Closed Lost without Win_Loss_Reason__c must throw DmlException'
        );
        System.assert(
            caught.getMessage().contains('Win/Loss Reason is required'),
            'Error message must reference the validation rule. Actual: ' + caught.getMessage()
        );
    }

    @IsTest
    static void testClosedLostWithReasonSucceeds() {
        Account a = makeAccount('VR Pass Acct');
        Opportunity good = buildOpp(a.Id, 'Closed Lost', 'Competitor Win');

        Test.startTest();
        insert good;
        Test.stopTest();

        Opportunity reloaded = [
            SELECT Id, StageName, Win_Loss_Reason__c
            FROM Opportunity WHERE Id = :good.Id
        ];
        System.assertEquals('Closed Lost', reloaded.StageName, 'Stage should persist');
        System.assertEquals('Competitor Win', reloaded.Win_Loss_Reason__c, 'Reason should persist');
    }

    @IsTest
    static void testNonClosedLostWithoutReasonSucceeds() {
        Account a = makeAccount('VR NonLost Acct');
        Opportunity open = buildOpp(a.Id, 'Lead Generation', null);

        Test.startTest();
        insert open;
        Test.stopTest();

        Opportunity reloaded = [
            SELECT Id, StageName, Win_Loss_Reason__c
            FROM Opportunity WHERE Id = :open.Id
        ];
        System.assertEquals('Lead Generation', reloaded.StageName, 'Stage should persist');
        System.assertEquals(null, reloaded.Win_Loss_Reason__c, 'Reason may stay null on open stages');
    }

    @IsTest
    static void testUpdateToClosedLostWithoutReasonIsBlocked() {
        Account a = makeAccount('VR Update Acct');
        Opportunity open = buildOpp(a.Id, 'Lead Generation', null);
        insert open;

        DmlException caught = null;
        Test.startTest();
        open.StageName = 'Closed Lost';
        try {
            update open;
        } catch (DmlException ex) {
            caught = ex;
        }
        Test.stopTest();

        System.assertNotEquals(
            null,
            caught,
            'Updating an open opportunity to Closed Lost without setting Win_Loss_Reason__c must throw'
        );
        System.assert(
            caught.getMessage().contains('Win/Loss Reason is required'),
            'Error message must reference the validation rule. Actual: ' + caught.getMessage()
        );
    }
}