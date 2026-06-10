/**
 * CategoryPotentialRollupService
 *
 * Recomputes Account.Total_Annual_Category_Potential__c and
 * Account.Total_Surgery_Volume_Potential__c by aggregating
 * Customer_Category_Potential__c children. Same pattern as
 * AccountChainRollupService (F17).
 *
 * QA Tracker Account #3 — "Category Potential value not rolling up on Account".
 */
public with sharing class CategoryPotentialRollupService {

    @InvocableMethod(label='Recompute Category Potential on Account')
    public static void recompute(List<List<String>> accountIds) {
        if (accountIds == null || accountIds.isEmpty()) return;
        Set<Id> ids = new Set<Id>();
        for (List<String> batch : accountIds) {
            if (batch == null) continue;
            for (String s : batch) {
                if (String.isNotBlank(s)) ids.add((Id) s);
            }
        }
        if (ids.isEmpty()) return;

        Map<Id, Decimal> potentialByAccount = new Map<Id, Decimal>();
        Map<Id, Decimal> volumeByAccount = new Map<Id, Decimal>();

        for (AggregateResult ar : [
            SELECT Account__c acct,
                   SUM(Annual_Potential__c)    sumPot,
                   SUM(Number_of_Surgeries__c) sumVol
            FROM Customer_Category_Potential__c
            WHERE Account__c IN :ids
            GROUP BY Account__c
        ]) {
            Id aid = (Id) ar.get('acct');
            potentialByAccount.put(aid, (Decimal) ar.get('sumPot'));
            volumeByAccount.put(aid, (Decimal) ar.get('sumVol'));
        }

        List<Account> toUpdate = new List<Account>();
        for (Id aid : ids) {
            // QA Tracker Account #1 (FP6E): keep the existing Annual_Surgery_Volume__c
            // field in sync with the CCP rollup so the legacy field surfaces the same
            // value as Total_Surgery_Volume_Potential__c. Field kept as Number type
            // to avoid type-change cascades (validation rules, page layouts, PSes).
            toUpdate.add(new Account(
                Id = aid,
                Total_Annual_Category_Potential__c = potentialByAccount.get(aid),
                Total_Surgery_Volume_Potential__c  = volumeByAccount.get(aid),
                Annual_Surgery_Volume__c           = volumeByAccount.get(aid)
            ));
        }
        if (!toUpdate.isEmpty()) update toUpdate;
    }
}