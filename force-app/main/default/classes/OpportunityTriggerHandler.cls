/**
 * OpportunityTriggerHandler
 *
 * Trigger handler for the standard Opportunity object. Introduced by slice
 * S2-OPP-02 to maintain {@code Stage_Entry_Date__c} for time-in-stage
 * analytics per architect §B8 slice 2.
 *
 * Scope locked to S2-OPP-02:
 *   - Recursion guard via {@link TriggerContext} keyed by `Opportunity.<phase>`.
 *   - Before-insert: stamp `Stage_Entry_Date__c` = TODAY for every new
 *     opportunity (the first stage entry). Caller-supplied values are
 *     overwritten so the field is always system-managed.
 *   - Before-update: stamp `Stage_Entry_Date__c` = TODAY ONLY for
 *     opportunities whose `StageName` actually changed. Records that touch
 *     other fields without changing the stage are left untouched.
 *
 * Out of scope (each is a deliberate `TODO S2-OPP-XX` placeholder for a
 * future bounded slice):
 *   - Win/Loss validation rule (S2-OPP-03)
 *   - Tender document checklist gates (S2-OPP-04)
 *   - Pricing / order / SAP push behaviour
 *   - Stage progression validation (forbid backwards moves, etc.)
 *
 * Sharing
 * -------
 * Declared `with sharing` so day-to-day Opportunity automations honour the
 * invoking user's record visibility per `.claude/standards/security.md`.
 *
 * Bulk safety
 * -----------
 *   - Pure in-memory mutation in the before-* phases. Zero SOQL, zero DML.
 *   - One linear scan over the trigger batch.
 */
public with sharing class OpportunityTriggerHandler {

    /**
     * Entry point invoked from {@link OpportunityTrigger}. Builds the
     * recursion key, short-circuits on re-entry, then dispatches to the
     * phase-specific stub based on `Trigger.operationType`.
     */
    public void run() {
        String key = 'Opportunity.' + String.valueOf(Trigger.operationType);

        if (TriggerContext.hasExecuted(key)) {
            return;
        }
        TriggerContext.setExecuted(key);

        switch on Trigger.operationType {
            when BEFORE_INSERT {
                handleBeforeInsert((List<Opportunity>) Trigger.new);
            }
            when BEFORE_UPDATE {
                handleBeforeUpdate(
                    (List<Opportunity>) Trigger.new,
                    (Map<Id, Opportunity>) Trigger.oldMap
                );
            }
            when else {
                // After-* phases are not subscribed by OpportunityTrigger.
                // The explicit no-op also covers manual invocation outside
                // a trigger context (Trigger.operationType = null) which
                // the test suite exercises to prove the recursion guard.
            }
        }
    }

    /**
     * Before-insert phase: stamp Stage_Entry_Date__c = TODAY for every
     * new opportunity. The first stage entry IS the insert moment.
     *
     * @param newOpps Trigger.new cast to Opportunity. Null/empty is a no-op.
     */
    private void handleBeforeInsert(List<Opportunity> newOpps) {
        if (newOpps == null || newOpps.isEmpty()) {
            return;
        }
        Date today = Date.today();
        for (Opportunity o : newOpps) {
            o.Stage_Entry_Date__c = today;
        }
        // TODO S2-OPP-XX: stage progression validation (no backwards moves);
        // currency / record-type defaulting; SAP outbox seeding (post Theme 1).
    }

    /**
     * Before-update phase: stamp Stage_Entry_Date__c = TODAY ONLY for
     * opportunities whose StageName actually changed. Records that change
     * other fields without changing the stage are deliberately left
     * untouched so the existing entry date for the current stage is
     * preserved.
     *
     * @param newOpps Trigger.new cast to Opportunity.
     * @param oldMap  Trigger.oldMap cast to Opportunity.
     */
    private void handleBeforeUpdate(List<Opportunity> newOpps, Map<Id, Opportunity> oldMap) {
        if (newOpps == null || oldMap == null || newOpps.isEmpty()) {
            return;
        }
        Date today = Date.today();
        for (Opportunity o : newOpps) {
            Opportunity prior = oldMap.get(o.Id);
            if (prior == null) {
                continue;
            }
            if (o.StageName != prior.StageName) {
                o.Stage_Entry_Date__c = today;
            }
        }
        // TODO S2-OPP-XX: Win/Loss reason guard (S2-OPP-03 validation rule);
        // Tender document checklist (S2-OPP-04); CapEx 90/10 split formulas
        // post BR-S1-T5 workshop.
    }
}