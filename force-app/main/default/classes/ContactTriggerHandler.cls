/**
 * ContactTriggerHandler
 *
 * Framework-only trigger handler for the Contact object. Introduced by slice
 * S1-CDM-03 (Primary Contact Flow + Contact Trigger skeleton) to establish the
 * trigger scaffolding that subsequent Contact-Doctor-Master slices will extend
 * with real business logic.
 *
 * Scope locked to the S1-CDM-03 contract:
 *   - Primary-contact enforcement is handled declaratively by the flow
 *     AccountContactRelation_Enforce_Primary. This handler contains NO
 *     primary-contact logic.
 *   - No KOL validation, no Specialty validation, no other Contact business
 *     logic. All `handle*` methods are deliberate stubs tagged with
 *     `TODO S1-CDM-04+` markers identifying the future concern.
 *
 * Recursion control
 * -----------------
 * Uses the shared transaction-scoped recursion guard in
 * {@link TriggerContext}. The convention for the key is:
 *
 *   `Contact.` + String.valueOf(Trigger.operationType)
 *
 * e.g. `Contact.BEFORE_INSERT`, `Contact.AFTER_UPDATE`. One key per operation
 * phase keeps different phases independent inside the same transaction while
 * still short-circuiting re-entrant execution of the same phase (for example
 * when a downstream workflow/flow causes a nested DML on Contact).
 *
 * Sharing
 * -------
 * Declared `with sharing` — Contact automations must honour the invoking
 * user's record visibility per `.claude/standards/security.md`.
 */
public with sharing class ContactTriggerHandler {

    /**
     * Entry point invoked from {@link ContactTrigger}. Builds the recursion
     * key, short-circuits on re-entry, then dispatches to the phase-specific
     * stub based on `Trigger.operationType`.
     */
    public void run() {
        if (Trigger.isExecuting && Trigger.isBefore && (Trigger.isInsert || Trigger.isUpdate)) {
            ContactDuplicateBlocker.block(
                (List<Contact>) Trigger.new,
                (Map<Id, Contact>) Trigger.oldMap
            );
        }

        // Default Contact_Type__c / Department__c BEFORE the recursion guard
        // so the values are populated on every batch of inserts in a
        // transaction (e.g. bulk Lead conversion fires one trigger per Lead).
        // The guard short-circuits the rest of the handler against re-entrant
        // dispatch, but field defaults must run for every fresh batch.
        if (Trigger.isExecuting && Trigger.isBefore && Trigger.isInsert) {
            applyContactTypeDepartmentDefaults((List<Contact>) Trigger.new);
        }

        String key = 'Contact.' + String.valueOf(Trigger.operationType);

        if (TriggerContext.hasExecuted(key)) {
            return;
        }
        TriggerContext.setExecuted(key);

        switch on Trigger.operationType {
            when BEFORE_INSERT {
                handleBeforeInsert((List<Contact>) Trigger.new);
            }
            when BEFORE_UPDATE {
                handleBeforeUpdate((List<Contact>) Trigger.new, (Map<Id, Contact>) Trigger.oldMap);
            }
            when AFTER_INSERT {
                handleAfterInsert((List<Contact>) Trigger.new);
            }
            when AFTER_UPDATE {
                handleAfterUpdate((List<Contact>) Trigger.new, (Map<Id, Contact>) Trigger.oldMap);
            }
            when else {
                // Delete/undelete phases are not subscribed by ContactTrigger;
                // this explicit no-op also covers invocations from outside a
                // trigger context (where Trigger.operationType is null), which
                // the handler test suite exercises to prove the recursion guard.
            }
        }
    }

    /**
     * Placeholder for the before-insert phase.
     */
    private void handleBeforeInsert(List<Contact> newContacts) {
        return;
    }

    /**
     * Defaults the S2-CDM Contact_Type__c and Department__c fields when they
     * are blank so that records produced by Lead conversion (which has no
     * per-field override hook for these custom fields) satisfy the
     * Contact_Type_And_Department_Required validation rule. The defaults are
     * deliberately conservative — they only fire when the caller has not
     * supplied a value, so any explicit business value passed in via UI /
     * Apex DML is preserved unchanged. Lives outside the recursion guard so
     * that batched DML (e.g. bulk Lead conversion that fires the Contact
     * trigger once per converted Lead in the same transaction) gets defaults
     * on every batch.
     */
    private void applyContactTypeDepartmentDefaults(List<Contact> newContacts) {
        if (newContacts == null || newContacts.isEmpty()) {
            return;
        }
        for (Contact c : newContacts) {
            if (String.isBlank(c.Contact_Type__c)) {
                c.Contact_Type__c = 'Staff';
            }
            if (String.isBlank(c.Department__c)) {
                c.Department__c = 'Medical';
            }
        }
    }

    /**
     * Placeholder for the before-update phase.
     */
    private void handleBeforeUpdate(List<Contact> newContacts, Map<Id, Contact> oldMap) {
        return;
    }

    /**
     * Placeholder for the after-insert phase.
     */
    private void handleAfterInsert(List<Contact> newContacts) {
        // TODO S1-CDM-04+: KPI rollups (Physician Coverage, Sironix potential aggregates).
        return;
    }

    /**
     * Placeholder for the after-update phase.
     */
    private void handleAfterUpdate(List<Contact> newContacts, Map<Id, Contact> oldMap) {
        // TODO S1-CDM-04+: field-history tracking (publish change events for downstream audit).
        return;
    }
}