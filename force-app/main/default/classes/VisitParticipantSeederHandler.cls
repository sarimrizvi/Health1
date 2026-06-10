/**
 * VisitParticipantSeederHandler
 *
 * Invoked from VisitTrigger AFTER_INSERT. Auto-creates child
 * Visit_Participant__c rows on Visit__c insert:
 *   - 1 row with Role='Self', User=Visit.OwnerId
 *   - 1 row with Role='Manager', User=Visit.Owner.Manager.Id (only if set)
 *
 * Idempotent: pre-queries existing (Visit, Role) pairs and skips dups.
 *
 * Sharing: without sharing — required because the rep inserting the Visit
 * may not have read on its peer User records via standard hierarchy.
 */
public without sharing class VisitParticipantSeederHandler {

    public static void seedOnInsert(List<Visit__c> newVisits) {
        if (newVisits == null || newVisits.isEmpty()) return;

        Set<Id> visitIds = new Set<Id>();
        Set<Id> ownerIds = new Set<Id>();
        for (Visit__c v : newVisits) {
            visitIds.add(v.Id);
            if (v.OwnerId != null) ownerIds.add(v.OwnerId);
        }

        // Resolve managers from User table — cross-object Manager.Id requires
        // an explicit query (formula reference Owner.Manager.Id is not stable
        // across all sharing contexts).
        Map<Id, Id> managerByUser = new Map<Id, Id>();
        for (User u : [SELECT Id, ManagerId FROM User WHERE Id IN :ownerIds]) {
            if (u.ManagerId != null) managerByUser.put(u.Id, u.ManagerId);
        }

        // Idempotency check — collect Visit|Role keys already present.
        Set<String> existingKeys = new Set<String>();
        for (Visit_Participant__c vp : [
            SELECT Visit__c, Role__c, User__c
            FROM Visit_Participant__c
            WHERE Visit__c IN :visitIds AND Role__c IN ('Self', 'Manager')
        ]) {
            existingKeys.add(vp.Visit__c + '|' + vp.Role__c);
        }

        List<Visit_Participant__c> toInsert = new List<Visit_Participant__c>();
        for (Visit__c v : newVisits) {
            if (v.OwnerId == null) continue;
            // Skip non-user owners (Queues) — owner type prefix '005' = User.
            String ownerPrefix = String.valueOf(v.OwnerId).substring(0, 3);
            if (ownerPrefix != '005') continue;

            String selfKey = v.Id + '|Self';
            if (!existingKeys.contains(selfKey)) {
                toInsert.add(new Visit_Participant__c(
                    Visit__c = v.Id,
                    Role__c  = 'Self',
                    User__c  = v.OwnerId
                ));
                existingKeys.add(selfKey);
            }

            Id mgrId = managerByUser.get(v.OwnerId);
            if (mgrId != null) {
                String mgrKey = v.Id + '|Manager';
                if (!existingKeys.contains(mgrKey)) {
                    toInsert.add(new Visit_Participant__c(
                        Visit__c = v.Id,
                        Role__c  = 'Manager',
                        User__c  = mgrId
                    ));
                    existingKeys.add(mgrKey);
                }
            }
        }
        if (!toInsert.isEmpty()) {
            Database.insert(toInsert, false);
        }
    }
}