/**
 * AccountChainRollupService
 *
 * Lookup-relationship rollup helper. Salesforce native rollup-summary works
 * only across master-detail; Account ParentId is a self-lookup, so we need
 * an Apex aggregate.
 *
 * Invoked from Account_Chain_Parent_Rollup flow on child Account
 * insert/update/delete. Recomputes Chain_Children_Revenue_HML__c and
 * Chain_Children_Surgery_Volume__c on the parent Account.
 *
 * Per Solutioning §16 + D-M1-10.
 */
public with sharing class AccountChainRollupService {

    @InvocableMethod(label='Recompute Chain Parent Rollup')
    public static void recompute(List<List<String>> parentAccountIds) {
        if (parentAccountIds == null || parentAccountIds.isEmpty()) return;
        Set<Id> uniqueParents = new Set<Id>();
        for (List<String> batch : parentAccountIds) {
            if (batch == null) continue;
            for (String s : batch) {
                if (String.isNotBlank(s)) uniqueParents.add((Id) s);
            }
        }
        if (uniqueParents.isEmpty()) return;

        // Aggregate child Annual_Revenue_HML and Annual_Surgery_Volume per parent.
        Map<Id, Decimal> revenueByParent = new Map<Id, Decimal>();
        Map<Id, Decimal> volumeByParent = new Map<Id, Decimal>();

        for (AggregateResult ar : [
            SELECT ParentId parentId,
                   SUM(Annual_Revenue_HML__c)    sumRev,
                   SUM(Annual_Surgery_Volume__c) sumVol
            FROM Account
            WHERE ParentId IN :uniqueParents
            GROUP BY ParentId
        ]) {
            Id pid = (Id) ar.get('parentId');
            revenueByParent.put(pid, (Decimal) ar.get('sumRev'));
            volumeByParent.put(pid, (Decimal) ar.get('sumVol'));
        }

        List<Account> toUpdate = new List<Account>();
        for (Id pid : uniqueParents) {
            toUpdate.add(new Account(
                Id = pid,
                Chain_Children_Revenue_HML__c    = revenueByParent.get(pid),
                Chain_Children_Surgery_Volume__c = volumeByParent.get(pid)
            ));
        }
        if (!toUpdate.isEmpty()) {
            // System update — parent accounts may be owned by anyone.
            update toUpdate;
        }
    }
}