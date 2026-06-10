/**
 * Apex managed sharing for Rep_Profile__c. Grants read access to:
 *   1. The User in Rep__c so they can see their own profile + cycles + ratings
 *   2. The User in L1_Manager__c so the manager can see their direct reports
 *      on the Manager Coaching Dashboard
 *
 * Uses without sharing because share-table writes require the running
 * user to have Modify All on the parent object; system context is safest.
 */
public without sharing class RepProfileShareHandler {

    public static void maintainShares(List<Rep_Profile__c> newRecords, Map<Id, Rep_Profile__c> oldMap) {
        // Collect (profileId, userId) pairs that need a share. Use a set keyed
        // by composite string so we don't double-share if Rep == L1_Manager.
        Set<Id> profileIds = new Set<Id>();
        Map<String, Id[]> wantedShares = new Map<String, Id[]>(); // key=profileId|userId, value=[profileId, userId]

        for (Rep_Profile__c p : newRecords) {
            Rep_Profile__c oldP = oldMap != null && oldMap.containsKey(p.Id) ? oldMap.get(p.Id) : null;

            // Rep share
            if (p.Rep__c != null && p.Rep__c != p.OwnerId) {
                Boolean repChanged = (oldP == null || oldP.Rep__c != p.Rep__c);
                if (repChanged) {
                    String key = p.Id + '|' + p.Rep__c;
                    wantedShares.put(key, new List<Id>{ p.Id, p.Rep__c });
                    profileIds.add(p.Id);
                }
            }

            // L1_Manager share
            if (p.L1_Manager__c != null && p.L1_Manager__c != p.OwnerId) {
                Boolean mgrChanged = (oldP == null || oldP.L1_Manager__c != p.L1_Manager__c);
                if (mgrChanged) {
                    String key = p.Id + '|' + p.L1_Manager__c;
                    wantedShares.put(key, new List<Id>{ p.Id, p.L1_Manager__c });
                    profileIds.add(p.Id);
                }
            }
        }
        if (wantedShares.isEmpty()) return;

        // Skip pairs that already have a Manual share row.
        Set<String> existingKeys = new Set<String>();
        for (Rep_Profile__Share s : [
            SELECT ParentId, UserOrGroupId
            FROM Rep_Profile__Share
            WHERE ParentId IN :profileIds
              AND RowCause = 'Manual'
        ]) {
            existingKeys.add(s.ParentId + '|' + s.UserOrGroupId);
        }

        List<Rep_Profile__Share> toInsert = new List<Rep_Profile__Share>();
        for (String key : wantedShares.keySet()) {
            if (existingKeys.contains(key)) continue;
            Id[] ids = wantedShares.get(key);
            Rep_Profile__Share share = new Rep_Profile__Share();
            share.ParentId = ids[0];
            share.UserOrGroupId = ids[1];
            share.AccessLevel = 'Read';
            share.RowCause = Schema.Rep_Profile__Share.RowCause.Manual;
            toInsert.add(share);
        }

        if (!toInsert.isEmpty()) {
            Database.insert(toInsert, false);
        }
    }
}