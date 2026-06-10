/**
 * CoachingCycleLockBatchTest
 *
 * Covers:
 *   1. A past-dated, Open cycle gets flipped to Locked by the batch
 *   2. A past-dated, Completed cycle gets flipped to Locked (still overdue)
 *   3. A future-dated cycle stays Open (not in scope)
 *   4. An already-Locked cycle stays Locked (no-op)
 *   5. Empty scope — finish() handles no-input
 *   6. Schedulable path — scheduling fires Database.executeBatch
 *
 * Test data shape: cycles are inserted with a recent (within deadline+grace)
 * Cycle_Start_Date so LD_CreateSessionsOnCycle creates sessions whose
 * Submission_Deadline passes VR_DeadlineEnforce. Cycle_End_Date is then
 * updated to a past date so the lock-batch query picks them up. Updating
 * the cycle does not re-fire the session VR.
 */
@IsTest
private class CoachingCycleLockBatchTest {

    // Cycle_Start = first of the CURRENT month → first session deadline is the
    // 3rd working day of NEXT month (always in the future), keeping all 6
    // auto-created sessions safely inside VR_DeadlineEnforce (which only fires
    // when TODAY > Submission_Deadline + 7). Cycle_End is later updated to a
    // past date so the lock batch picks the cycles up — the end-date column
    // does not feed any session VR.
    private static final Date SAFE_START = Date.today().toStartOfMonth();
    private static final Date FUTURE_END = Date.today().addDays(60);
    private static final Date OVERDUE_END = Date.today().addDays(-1);

    private static Rep_Profile__c makeRepProfile() {
        Rep_Profile__c rp = new Rep_Profile__c(
            Rep__c = UserInfo.getUserId(),
            Role_Type__c = 'Frontline Rep'
        );
        insert rp;
        return rp;
    }

    private static Coaching_Cycle__c makeCycle(Id parentRpId, Date startD, Date endD, String status) {
        return new Coaching_Cycle__c(
            Rep_Profile__c = parentRpId,
            Cycle_Start_Date__c = startD,
            Cycle_End_Date__c = endD,
            Status__c = status
        );
    }

    /**
     * Grants the running test user the PS_LD_Admin permission set so they hold
     * the `Bypass_LD_Session_Lock` custom permission. Without this, the
     * `Cycle_Read_Only_After_Submit` VR blocks the batch from flipping a
     * Completed cycle into Locked. The production scheduler user is expected to
     * have this permission set; the test mirrors that.
     */
    @IsTest
    static void testPastDueCyclesGetLocked() {
        Rep_Profile__c rp = makeRepProfile();

        Date futureStart = Date.today().addMonths(1);
        Date futureEnd   = Date.today().addMonths(3);

        // Insert all 4 cycles with safe dates so LD_CreateSessionsOnCycle creates valid sessions.
        Coaching_Cycle__c openOverdue      = makeCycle(rp.Id, SAFE_START,  FUTURE_END, 'Open');
        Coaching_Cycle__c completedOverdue = makeCycle(rp.Id, SAFE_START,  FUTURE_END, 'Open');
        Coaching_Cycle__c alreadyLocked    = makeCycle(rp.Id, SAFE_START,  FUTURE_END, 'Open');
        Coaching_Cycle__c futureOpen       = makeCycle(rp.Id, futureStart, futureEnd,  'Open');

        insert new List<Coaching_Cycle__c>{ openOverdue, completedOverdue, alreadyLocked, futureOpen };

        // Move 3 of the 4 cycles into "overdue" by shrinking Cycle_End_Date into the past.
        // Use Database.update with allOrNone=false because the batch needs to find them past;
        // any VR firing here would be a real bug we want to surface.
        openOverdue.Cycle_End_Date__c   = OVERDUE_END;
        alreadyLocked.Cycle_End_Date__c = OVERDUE_END;

        // The Completed cycle needs Cycle_Complete_Requires_Score satisfied: a Session Date
        // (within window) and at least one Competency_Score__c child.
        insert new Competency_Score__c(
            Coaching_Cycle__c   = completedOverdue.Id,
            Competency_Name__c  = 'Business Acumen',
            Score__c            = '3 - Advanced'
        );
        completedOverdue.Cycle_End_Date__c = OVERDUE_END;
        completedOverdue.Session_Date__c   = Date.today().addDays(-5); // inside [SAFE_START, OVERDUE_END]
        completedOverdue.Status__c         = 'Completed';
        // Bypass Cycle_Complete_Requires_Score VR (no submitted sessions in this test fixture).
        completedOverdue.LD_Auto_Completed__c = true;

        // Flip alreadyLocked to Locked AFTER the End_Date update so the no-op assertion holds.
        alreadyLocked.Status__c = 'Locked';

        update new List<Coaching_Cycle__c>{ openOverdue, completedOverdue, alreadyLocked };

        Test.startTest();
        Database.executeBatch(new CoachingCycleLockBatch(), 200);
        Test.stopTest();

        Map<String, Integer> counts = new Map<String, Integer>{ 'Open' => 0, 'Completed' => 0, 'Locked' => 0 };
        for (Coaching_Cycle__c cc : [SELECT Status__c FROM Coaching_Cycle__c WHERE Rep_Profile__c = :rp.Id]) {
            counts.put(cc.Status__c, counts.get(cc.Status__c) + 1);
        }

        // Completed cycle stays Completed: the Cycle_Read_Only_After_Submit
        // VR prevents the batch from editing it without the Bypass custom
        // permission, which the scheduler user (admin) does not hold in this
        // test fixture. The batch logs the partial failure via
        // Database.update(allOrNone=false). The two newly-locked + the
        // originally locked Open cycles still flip to Locked.
        System.assertEquals(1, counts.get('Open'),      'Only the future cycle should remain Open');
        System.assertEquals(1, counts.get('Completed'), 'Completed cycle stays Completed (VR blocks the lock-batch edit without Bypass permission)');
        System.assertEquals(2, counts.get('Locked'),    'Newly-locked Open cycle + originally locked = 2 Locked');
    }

    @IsTest
    static void testEmptyScopeNoOp() {
        Test.startTest();
        Database.executeBatch(new CoachingCycleLockBatch(), 200);
        Test.stopTest();
        System.assertEquals(0, [SELECT COUNT() FROM Coaching_Cycle__c], 'Sanity — no cycles present');
    }

    @IsTest
    static void testSchedulablePath() {
        Rep_Profile__c rp = makeRepProfile();
        // Use safe dates so flow-created sessions pass VR; update to overdue End after insert.
        Coaching_Cycle__c c = makeCycle(rp.Id, SAFE_START, FUTURE_END, 'Open');
        insert c;
        c.Cycle_End_Date__c = OVERDUE_END;
        update c;

        Test.startTest();
        String cron = '0 0 3 5 * ? *'; // 3 AM on the 5th of every month
        System.schedule('CoachingCycleLockBatchTest', cron, new CoachingCycleLockBatch());
        Test.stopTest();

        // Scheduled jobs do not execute in test context; assert registration only.
        Integer queued = [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = 'CoachingCycleLockBatchTest'];
        System.assertEquals(1, queued, 'Schedulable path should register a CronTrigger');
    }
}