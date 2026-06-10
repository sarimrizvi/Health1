/**
 * Apex managed sharing for Coaching_Cycle__c (Private OWD). Grants access to:
 *   - Coachee_User__c (the rep being coached)   — Edit
 *   - Coach_User__c (the coach running the cycle) — Edit
 *   - L1_Manager__c on the parent Rep_Profile   — Read
 *   - L2_Manager (L1_Manager.User.ManagerId)    — Read (skip-level visibility)
 *
 * `without sharing` because share-table writes require Modify All on parent.
 */
public without sharing class CoachingCycleShareHandler {

    public static void maintainShares(List<Coaching_Cycle__c> newRecords, Map<Id, Coaching_Cycle__c> oldMap) {
        // Collect cycle Ids that need share evaluation + the user Ids to share with.
        Set<Id> cycleIds = new Set<Id>();
        Set<Id> repProfileIds = new Set<Id>();
        for (Coaching_Cycle__c c : newRecords) {
            Coaching_Cycle__c oldC = oldMap != null && oldMap.containsKey(c.Id) ? oldMap.get(c.Id) : null;
            Boolean coacheeChanged = (oldC == null || oldC.Coachee_User__c != c.Coachee_User__c);
            Boolean coachChanged   = (oldC == null || oldC.Coach_User__c != c.Coach_User__c);
            Boolean repChanged     = (oldC == null || oldC.Rep_Profile__c != c.Rep_Profile__c);
            if (coacheeChanged || coachChanged || repChanged) {
                cycleIds.add(c.Id);
                if (c.Rep_Profile__c != null) repProfileIds.add(c.Rep_Profile__c);
            }
        }
        if (cycleIds.isEmpty()) return;

        // Resolve L1_Manager from each cycle's Rep_Profile, and L2_Manager from L1.User.ManagerId.
        Map<Id, Id> l1MgrByRepProfile = new Map<Id, Id>();
        Map<Id, Id> l2MgrByRepProfile = new Map<Id, Id>();
        Set<Id> l1UserIds = new Set<Id>();
        if (!repProfileIds.isEmpty()) {
            for (Rep_Profile__c rp : [SELECT Id, L1_Manager__c FROM Rep_Profile__c WHERE Id IN :repProfileIds]) {
                if (rp.L1_Manager__c != null) {
                    l1MgrByRepProfile.put(rp.Id, rp.L1_Manager__c);
                    l1UserIds.add(rp.L1_Manager__c);
                }
            }
        }
        if (!l1UserIds.isEmpty()) {
            Map<Id, Id> mgrOfMgrByUser = new Map<Id, Id>();
            for (User u : [SELECT Id, ManagerId FROM User WHERE Id IN :l1UserIds]) {
                if (u.ManagerId != null) mgrOfMgrByUser.put(u.Id, u.ManagerId);
            }
            for (Id rpId : l1MgrByRepProfile.keySet()) {
                Id l1 = l1MgrByRepProfile.get(rpId);
                Id l2 = mgrOfMgrByUser.get(l1);
                if (l2 != null) l2MgrByRepProfile.put(rpId, l2);
            }
        }

        // Determine wanted (cycleId, userId) pairs with appropriate access:
        //   Coachee + Coach → Edit (need to update child Coaching_Rating rows)
        //   L1_Manager      → Read (visibility only)
        Map<String, Coaching_Cycle__Share> wanted = new Map<String, Coaching_Cycle__Share>();
        for (Coaching_Cycle__c c : newRecords) {
            if (!cycleIds.contains(c.Id)) continue;
            // Edit-access users
            for (Id userId : new Set<Id>{ c.Coachee_User__c, c.Coach_User__c }) {
                if (userId == null || userId == c.OwnerId) continue;
                String key = c.Id + '|' + userId;
                Coaching_Cycle__Share s = new Coaching_Cycle__Share();
                s.ParentId = c.Id;
                s.UserOrGroupId = userId;
                s.AccessLevel = 'Edit';
                s.RowCause = Schema.Coaching_Cycle__Share.RowCause.Manual;
                wanted.put(key, s);
            }
            // Read-access users: L1 Manager + L2 Manager (skip-level)
            for (Id mgrId : new Set<Id>{
                c.Rep_Profile__c != null ? l1MgrByRepProfile.get(c.Rep_Profile__c) : null,
                c.Rep_Profile__c != null ? l2MgrByRepProfile.get(c.Rep_Profile__c) : null
            }) {
                if (mgrId == null || mgrId == c.OwnerId) continue;
                String key = c.Id + '|' + mgrId;
                if (!wanted.containsKey(key)) { // Edit takes precedence if already set
                    Coaching_Cycle__Share s = new Coaching_Cycle__Share();
                    s.ParentId = c.Id;
                    s.UserOrGroupId = mgrId;
                    s.AccessLevel = 'Read';
                    s.RowCause = Schema.Coaching_Cycle__Share.RowCause.Manual;
                    wanted.put(key, s);
                }
            }
        }
        if (wanted.isEmpty()) return;

        // Skip pairs that already exist.
        Set<String> existing = new Set<String>();
        for (Coaching_Cycle__Share s : [
            SELECT ParentId, UserOrGroupId
            FROM Coaching_Cycle__Share
            WHERE ParentId IN :cycleIds AND RowCause = 'Manual'
        ]) {
            existing.add(s.ParentId + '|' + s.UserOrGroupId);
        }

        List<Coaching_Cycle__Share> toInsert = new List<Coaching_Cycle__Share>();
        for (String key : wanted.keySet()) {
            if (!existing.contains(key)) toInsert.add(wanted.get(key));
        }
        if (!toInsert.isEmpty()) {
            Database.insert(toInsert, false);
        }
    }
}