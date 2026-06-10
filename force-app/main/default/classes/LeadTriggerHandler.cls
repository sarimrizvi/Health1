/**
 * LeadTriggerHandler
 *
 * Trigger handler for the standard Lead object. Introduced by slice
 * S2-LMQ-02 (Lead routing service) to wire {@link LeadAssignmentService}
 * into the Lead lifecycle.
 *
 * Scope locked to S2-LMQ-02:
 *   - Recursion guard via {@link TriggerContext} keyed by `Lead.<phase>`.
 *   - Before-insert: route incoming leads via the assignment matrix.
 *   - Before-update: re-route ONLY when Theme__c changes (the only
 *     dimension currently evaluated by the service).
 *   - All other phases are deliberate stubs marked with `TODO S2-LMQ-XX`
 *     placeholders for future Lead business logic (qualification gate,
 *     duplicate detection, MSO conversion authority).
 *
 * S2-LMQ-22 status note (2026-04-28):
 *   - Declarative {@code Lead.assignmentRules} is now the live routing path.
 *   - {@link LeadAssignmentService} remains in place as documented-inert
 *     scaffolding (its matrix CMT contains no rows whose Theme value matches
 *     any active Lead.Theme__c picklist member, so the service short-circuits
 *     without mutating ownership). Retiring this call requires updating
 *     LeadTriggerHandlerTest + LeadAssignmentServiceTest, deferred to a
 *     dedicated cleanup slice.
 *
 * Sharing
 * -------
 * Declared `with sharing` so day-to-day Lead automations honour the
 * invoking user's record visibility per `.claude/standards/security.md`.
 */
public with sharing class LeadTriggerHandler {

    /**
     * Entry point invoked from {@link LeadTrigger}. Builds the recursion
     * key, short-circuits on re-entry, then dispatches to the phase-specific
     * stub based on `Trigger.operationType`.
     */
    public void run() {
        String key = 'Lead.' + String.valueOf(Trigger.operationType);

        if (TriggerContext.hasExecuted(key)) {
            return;
        }
        TriggerContext.setExecuted(key);

        switch on Trigger.operationType {
            when BEFORE_INSERT {
                handleBeforeInsert((List<Lead>) Trigger.new);
            }
            when BEFORE_UPDATE {
                handleBeforeUpdate((List<Lead>) Trigger.new, (Map<Id, Lead>) Trigger.oldMap);
            }
            when else {
                // After-insert / after-update / delete / undelete are not
                // subscribed by LeadTrigger in this slice. The explicit
                // no-op also covers manual invocation outside a trigger
                // context (Trigger.operationType = null) for tests.
            }
        }
    }

    /**
     * Before-insert phase: route every incoming lead through the
     * assignment matrix.
     */
    private void handleBeforeInsert(List<Lead> newLeads) {
        LeadAssignmentService.assignLeads(newLeads);
        // TODO S2-LMQ-XX: duplicate detection (BR-LMQ-004), qualification
        // status defaulting (BR-LMQ-001), MSO common-mailbox tagging
        // (BR-LMQ-021).
    }

    /**
     * Before-update phase: re-route only when Theme__c changes — the only
     * routing dimension the service currently evaluates. Re-routing every
     * update would be wasteful and would also fight any manual ownership
     * changes the MSO has performed.
     */
    private void handleBeforeUpdate(List<Lead> newLeads, Map<Id, Lead> oldMap) {
        if (newLeads == null || oldMap == null) {
            return;
        }
        List<Lead> themeChanged = new List<Lead>();
        for (Lead l : newLeads) {
            Lead prior = oldMap.get(l.Id);
            if (prior == null) {
                continue;
            }
            if (prior.Theme__c != l.Theme__c) {
                themeChanged.add(l);
            }
        }
        if (!themeChanged.isEmpty()) {
            LeadAssignmentService.assignLeads(themeChanged);
        }
        // TODO S2-LMQ-XX: status progression validation (BR-LMQ-001),
        // qualification gate (BR-LMQ-002, BR-LMQ-003).
    }
}