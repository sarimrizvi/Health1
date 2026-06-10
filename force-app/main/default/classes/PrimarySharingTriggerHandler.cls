/**
 * PrimarySharingTriggerHandler
 *
 * Integrity guard for Primary_Sharing__c. Introduced by slice S4-PSI-02a
 * per BRD §15.2 + §16: the sum of Approved Primary Sharings for a given
 * (Period × Category × Division) bucket must not exceed the parent
 * Target__c.Target_Value for that same bucket. Salesforce declarative
 * VRs can't do cross-row aggregation, so the enforcement lives here.
 *
 * Scope locked to S4-PSI-02a:
 *   - Before-insert / before-update dispatch
 *   - Recursion guard via TriggerContext
 *   - Only Approved rows are validated — Draft / Pending / Rejected
 *     rows pass through so Finance can freely edit in-flight work.
 *   - If no Target__c exists for the bucket, the constraint is skipped
 *     (Phase 1 — admin may create targets after shares exist; a future
 *     "require target" slice can harden this).
 *
 * Bulk safety:
 *   - 1 SOQL for existing-Approved aggregates.
 *   - 1 SOQL for Target__c records.
 *   - In-memory aggregation; no DML; no per-row SOQL.
 *
 * Sharing: with sharing — the validation runs as the submitting user.
 */
public with sharing class PrimarySharingTriggerHandler {

    public void run() {
        String key = 'Primary_Sharing__c.' + String.valueOf(Trigger.operationType);
        if (TriggerContext.hasExecuted(key)) {
            return;
        }
        TriggerContext.setExecuted(key);

        switch on Trigger.operationType {
            when BEFORE_INSERT {
                enforceSumConstraint(
                    (List<Primary_Sharing__c>) Trigger.new, null
                );
            }
            when BEFORE_UPDATE {
                enforceSumConstraint(
                    (List<Primary_Sharing__c>) Trigger.new,
                    (Map<Id, Primary_Sharing__c>) Trigger.oldMap
                );
            }
            when else {
                // After-* not subscribed by PrimarySharingTrigger.
            }
        }
    }

    /**
     * Rejects rows whose bucket's Approved sum exceeds the matching
     * Target.Target_Value. Only Approved rows are validated — other
     * statuses pass without lookup cost.
     */
    @TestVisible
    private static void enforceSumConstraint(
        List<Primary_Sharing__c> newRows,
        Map<Id, Primary_Sharing__c> oldMap
    ) {
        List<Primary_Sharing__c> approved = new List<Primary_Sharing__c>();
        Set<String> periods = new Set<String>();
        for (Primary_Sharing__c p : newRows) {
            if (p.Status__c == 'Approved') {
                approved.add(p);
                if (String.isNotBlank(p.Period__c)) periods.add(p.Period__c);
            }
        }
        if (approved.isEmpty()) {
            return;
        }

        // Skip IDs in the current batch so we don't double-count on update.
        Set<Id> batchIds = new Set<Id>();
        for (Primary_Sharing__c p : newRows) {
            if (p.Id != null) batchIds.add(p.Id);
        }

        // Existing-DB Approved sums, grouped by bucket key.
        Map<String, Decimal> existingSumByBucket = new Map<String, Decimal>();
        for (AggregateResult ar : [
            SELECT Period__c period, Category__c cat, Division__c div,
                   SUM(Target_Value__c) total
            FROM Primary_Sharing__c
            WHERE Period__c IN :periods
              AND Status__c = 'Approved'
              AND Id NOT IN :batchIds
            GROUP BY Period__c, Category__c, Division__c
        ]) {
            String k = bucketKey(
                (String) ar.get('period'),
                (String) ar.get('cat'),
                (String) ar.get('div')
            );
            existingSumByBucket.put(k, (Decimal) ar.get('total'));
        }

        // Add every new-row contribution to the bucket totals.
        Map<String, Decimal> totalSumByBucket = new Map<String, Decimal>(existingSumByBucket);
        for (Primary_Sharing__c p : approved) {
            String k = bucketKey(p.Period__c, p.Category__c, p.Division__c);
            Decimal current = totalSumByBucket.containsKey(k) ? totalSumByBucket.get(k) : 0;
            Decimal add     = (p.Target_Value__c == null) ? 0 : p.Target_Value__c;
            totalSumByBucket.put(k, current + add);
        }

        // Target lookup.
        Map<String, Decimal> targetByBucket = new Map<String, Decimal>();
        for (Target__c t : [
            SELECT Period__c, Category__c, Division__c, Target_Value__c
            FROM Target__c
            WHERE Period__c IN :periods
        ]) {
            String k = bucketKey(t.Period__c, t.Category__c, t.Division__c);
            targetByBucket.put(k, t.Target_Value__c);
        }

        // Validate.
        for (Primary_Sharing__c p : approved) {
            String k = bucketKey(p.Period__c, p.Category__c, p.Division__c);
            if (!targetByBucket.containsKey(k)) {
                continue;  // no target set → skip (Phase 1 policy)
            }
            Decimal target = targetByBucket.get(k);
            Decimal sumTotal = totalSumByBucket.get(k);
            if (target != null && sumTotal != null && sumTotal > target) {
                p.addError(
                    'Approved Primary Sharing sum for (' + k + ') is ' + sumTotal.setScale(2)
                    + ', which exceeds the Target of ' + target.setScale(2)
                    + '. Reduce Target_Value or raise the Target first.'
                );
            }
        }
    }

    private static String bucketKey(String period, String category, String division) {
        return (period == null ? '' : period) + '|'
             + (category == null ? '' : category) + '|'
             + (division == null ? '' : division);
    }
}