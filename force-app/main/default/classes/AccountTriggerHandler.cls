/**
 * AccountTriggerHandler
 *
 * Trigger handler for the Account object. Introduced by slice S1-AML-05
 * (Account criteria-based sharing rules + cycle-detection trigger skeleton).
 *
 * Scope locked to the S1-AML-05 contract:
 *   - Recursion guard via {@link TriggerContext} keyed by `Account.<phase>`.
 *   - Cycle-detection on the custom self-lookup `Chain_Account_Parent__c`
 *     (the gap explicitly carried forward from S1-AML-02 / OQ-AML-H03).
 *     Salesforce enforces cycle prevention on standard `ParentId`
 *     automatically, but custom self-lookups have NO platform protection.
 *   - All other phases are deliberate stubs marked with `TODO S1-AML-XX`
 *     placeholders for future Account business logic.
 *
 * Sharing
 * -------
 * Declared `with sharing` so day-to-day Account automations honour the
 * invoking user's record visibility per `.claude/standards/security.md`.
 *
 * Cycle detection runs an upward walk on `Chain_Account_Parent__c` via an
 * inner `without sharing` helper. This is intentional: data-integrity checks
 * must not be defeatable by a caller whose row-level visibility happens to
 * exclude an ancestor. The helper's elevated context is scoped to a single
 * SOQL query method and never returns user-visible data.
 *
 * Bulk safety
 * -----------
 * - One bounded SOQL query per ancestor depth level (max 50).
 * - Zero DML.
 * - Memory bounded by the number of distinct parent IDs in the trigger batch.
 */
public with sharing class AccountTriggerHandler {

    /** Maximum chain hierarchy depth walked when detecting cycles. */
    @TestVisible
    private static final Integer MAX_CHAIN_DEPTH = 50;

    /**
     * Entry point invoked from {@link AccountTrigger}. Builds the recursion
     * key, short-circuits on re-entry, then dispatches to the phase-specific
     * stub based on `Trigger.operationType`.
     */
    public void run() {
        String key = 'Account.' + String.valueOf(Trigger.operationType);

        if (TriggerContext.hasExecuted(key)) {
            return;
        }
        TriggerContext.setExecuted(key);

        switch on Trigger.operationType {
            when BEFORE_INSERT {
                handleBeforeInsert((List<Account>) Trigger.new);
            }
            when BEFORE_UPDATE {
                handleBeforeUpdate((List<Account>) Trigger.new, (Map<Id, Account>) Trigger.oldMap);
            }
            when AFTER_INSERT {
                handleAfterInsert((List<Account>) Trigger.new);
            }
            when AFTER_UPDATE {
                handleAfterUpdate((List<Account>) Trigger.new, (Map<Id, Account>) Trigger.oldMap);
            }
            when else {
                // Delete/undelete phases are not subscribed by AccountTrigger;
                // explicit no-op also covers manual invocation outside a
                // trigger context (Trigger.operationType = null) for tests.
            }
        }
    }

    /**
     * Before-insert phase: enforce chain hierarchy cycle protection on the
     * custom `Chain_Account_Parent__c` self-lookup. Self-reference is not
     * possible at insert (Id not yet assigned) but a future-Id reference
     * would land in the second pass when the parent already exists.
     */
    private void handleBeforeInsert(List<Account> newAccounts) {
        validateChainAccountCycles(newAccounts, null);
        // TODO S1-AML-XX: BU_Tag default population; account number assignment.
    }

    /**
     * Before-update phase: enforce cycle protection when
     * `Chain_Account_Parent__c` is changed.
     */
    private void handleBeforeUpdate(List<Account> newAccounts, Map<Id, Account> oldMap) {
        validateChainAccountCycles(newAccounts, oldMap);
        // TODO S1-AML-XX: lifecycle status transition guards (post S1-AML-03).
    }

    /**
     * After-insert phase placeholder.
     */
    private void handleAfterInsert(List<Account> newAccounts) {
        // TODO S1-AML-XX: KPI rollup seeding; integration outbox publishing.
        return;
    }

    /**
     * After-update phase placeholder.
     */
    private void handleAfterUpdate(List<Account> newAccounts, Map<Id, Account> oldMap) {
        // TODO S1-AML-XX: chain re-parenting cascade; SAP outbox on change.
        return;
    }

    // ------------------------------------------------------------------
    // Chain_Account_Parent__c cycle detection (S1-AML-02 OQ-AML-H03 gap)
    // ------------------------------------------------------------------

    /**
     * Validates that no record in `newAccounts` introduces a cycle on the
     * custom `Chain_Account_Parent__c` self-lookup.
     *
     * Two failure modes are caught:
     *   1. Self-reference (a.Id == a.Chain_Account_Parent__c). Detected
     *      in-memory with no SOQL.
     *   2. Transitive cycle (A -> B -> ... -> A). Detected by walking the
     *      proposed parent chain upwards via {@link CycleQuery}, capped at
     *      {@link #MAX_CHAIN_DEPTH} levels.
     *
     * On detection, the field-level `addError` is attached to
     * `Chain_Account_Parent__c` so the platform error message anchors to the
     * exact field that the user must correct.
     *
     * Records whose `Chain_Account_Parent__c` is null or unchanged in an
     * update are skipped — there is nothing to validate.
     */
    private void validateChainAccountCycles(List<Account> newAccounts, Map<Id, Account> oldMap) {
        if (newAccounts == null || newAccounts.isEmpty()) {
            return;
        }

        List<Account> toValidate = new List<Account>();
        Set<Id> startingParents = new Set<Id>();

        for (Account a : newAccounts) {
            if (a.Chain_Account_Parent__c == null) {
                continue;
            }
            // Skip unchanged updates
            if (oldMap != null && a.Id != null) {
                Account prior = oldMap.get(a.Id);
                if (prior != null && prior.Chain_Account_Parent__c == a.Chain_Account_Parent__c) {
                    continue;
                }
            }
            // Self-reference is the cheap, in-memory case
            if (a.Id != null && a.Id == a.Chain_Account_Parent__c) {
                a.addError(
                    Account.Chain_Account_Parent__c,
                    'An Account cannot be its own Chain Account Parent.'
                );
                continue;
            }
            toValidate.add(a);
            startingParents.add(a.Chain_Account_Parent__c);
        }

        if (toValidate.isEmpty()) {
            return;
        }

        // Walk upwards from each starting parent, building a child->parent map.
        Map<Id, Id> parentByChild = new CycleQuery().walkAncestors(startingParents, MAX_CHAIN_DEPTH);

        // For each candidate, walk its proposed chain looking for its own Id.
        for (Account a : toValidate) {
            if (a.Id == null) {
                // Insert: a brand-new record cannot transitively reference itself
                // unless an existing ancestor was already wired forward to it,
                // which is impossible because the new Id does not exist yet.
                continue;
            }
            Id walker = a.Chain_Account_Parent__c;
            Integer steps = 0;
            while (walker != null && steps < MAX_CHAIN_DEPTH) {
                if (walker == a.Id) {
                    a.addError(
                        Account.Chain_Account_Parent__c,
                        'Setting this Chain Account Parent would create a cycle in the chain hierarchy.'
                    );
                    break;
                }
                walker = parentByChild.get(walker);
                steps++;
            }
        }
    }

    /**
     * Inner helper that runs the upward chain walk in `without sharing`
     * context so the cycle check is not defeated by row-level visibility
     * gaps. The helper exposes only a Map<Id, Id> of parent links — no
     * Account fields are returned to the caller.
     */
    private without sharing class CycleQuery {

        /**
         * Walks the chain ancestors of the given starting IDs up to
         * {@code maxDepth} levels and returns a child->parent map covering
         * every Account encountered along the way.
         */
        public Map<Id, Id> walkAncestors(Set<Id> startingParents, Integer maxDepth) {
            Map<Id, Id> parentByChild = new Map<Id, Id>();
            if (startingParents == null || startingParents.isEmpty()) {
                return parentByChild;
            }

            Set<Id> currentLevel = new Set<Id>(startingParents);
            Integer depth = 0;

            while (!currentLevel.isEmpty() && depth < maxDepth) {
                Set<Id> toQuery = new Set<Id>();
                for (Id i : currentLevel) {
                    if (!parentByChild.containsKey(i)) {
                        toQuery.add(i);
                    }
                }
                if (toQuery.isEmpty()) {
                    break;
                }

                for (Account p : [
                    SELECT Id, Chain_Account_Parent__c
                    FROM Account
                    WHERE Id IN :toQuery
                ]) {
                    parentByChild.put(p.Id, p.Chain_Account_Parent__c);
                }

                Set<Id> nextLevel = new Set<Id>();
                for (Id i : toQuery) {
                    Id pid = parentByChild.get(i);
                    if (pid != null) {
                        nextLevel.add(pid);
                    }
                }
                currentLevel = nextLevel;
                depth++;
            }

            return parentByChild;
        }
    }
}