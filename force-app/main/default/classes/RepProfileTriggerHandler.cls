/**
 * RepProfileTriggerHandler
 *
 * Trigger handler for Rep_Profile__c. Introduced by slice S4-LDC-01a to
 * auto-populate `L1_Manager__c` from `Rep__c → User.ManagerId` at record
 * creation (and on re-parenting to a different rep), so managers land in
 * place without a separate admin step.
 *
 * Scope locked to S4-LDC-01a:
 *   - Recursion guard via {@link TriggerContext} keyed `Rep_Profile__c.<phase>`.
 *   - Before-insert: for every row whose `Rep__c` is set AND `L1_Manager__c`
 *     is blank, look up the rep's User.ManagerId and assign it.
 *   - Before-update: same, PLUS re-populate when `Rep__c` changes.
 *   - Caller-supplied `L1_Manager__c` values are respected — the trigger only
 *     fills BLANK slots, so admin corrections stick.
 *
 * Sharing: `with sharing` so User visibility rules apply.
 *
 * Bulk safety: one SOQL for the unique set of Rep user IDs.
 */
public with sharing class RepProfileTriggerHandler {

    public void run() {
        String key = 'Rep_Profile__c.' + String.valueOf(Trigger.operationType);
        if (TriggerContext.hasExecuted(key)) {
            return;
        }
        TriggerContext.setExecuted(key);

        switch on Trigger.operationType {
            when BEFORE_INSERT {
                populateL1Manager(
                    (List<Rep_Profile__c>) Trigger.new,
                    null
                );
            }
            when BEFORE_UPDATE {
                populateL1Manager(
                    (List<Rep_Profile__c>) Trigger.new,
                    (Map<Id, Rep_Profile__c>) Trigger.oldMap
                );
            }
            when else {
                // After-* not subscribed. Manual invocation (operationType = null)
                // is a no-op so the recursion guard test can exercise the key path.
            }
        }
    }

    /**
     * Auto-populates L1_Manager__c from the Rep's User.ManagerId for every
     * profile that needs it:
     *   - insert: Rep__c set AND L1_Manager__c blank
     *   - update: same, PLUS re-fills when Rep__c changed and L1 is still blank
     *
     * Existing (user-set) L1_Manager__c values are preserved — we never
     * overwrite, so admin corrections survive a Rep swap.
     */
    @TestVisible
    private static void populateL1Manager(List<Rep_Profile__c> newRows, Map<Id, Rep_Profile__c> oldMap) {
        if (newRows == null || newRows.isEmpty()) {
            return;
        }
        List<Rep_Profile__c> needsLookup = new List<Rep_Profile__c>();
        Set<Id> repIds = new Set<Id>();
        for (Rep_Profile__c rp : newRows) {
            if (rp.Rep__c == null || rp.L1_Manager__c != null) {
                continue;
            }
            // On update, only refresh when Rep__c actually changed OR was blank before
            if (oldMap != null) {
                Rep_Profile__c prior = oldMap.get(rp.Id);
                if (prior != null && prior.Rep__c == rp.Rep__c) {
                    continue;
                }
            }
            needsLookup.add(rp);
            repIds.add(rp.Rep__c);
        }
        if (needsLookup.isEmpty()) {
            return;
        }
        Map<Id, User> usersById = new Map<Id, User>(
            [SELECT Id, ManagerId FROM User WHERE Id IN :repIds]
        );
        for (Rep_Profile__c rp : needsLookup) {
            User rep = usersById.get(rp.Rep__c);
            if (rep != null && rep.ManagerId != null) {
                rp.L1_Manager__c = rep.ManagerId;
            }
        }
    }
}