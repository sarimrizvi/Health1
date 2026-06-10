/**
 * VisitParticipantTrigger
 *
 * Dispatches Visit_Participant__c DML phases to VisitParticipantShareHandler:
 *   AFTER_INSERT  — grant Visit__Share + sync calendar Event
 *   AFTER_UPDATE  — if User__c moved, revoke old share/event + grant new
 *   AFTER_DELETE  — revoke share + delete orphan Event
 *
 * One trigger per object per `.claude/standards/apex.md`.
 */
trigger VisitParticipantTrigger on Visit_Participant__c (
    after insert,
    after update,
    after delete
) {
    if (Trigger.isAfter) {
        if (Trigger.isInsert) {
            VisitParticipantShareHandler.afterInsert(Trigger.new);
        } else if (Trigger.isUpdate) {
            VisitParticipantShareHandler.afterUpdate(Trigger.new, Trigger.oldMap);
        } else if (Trigger.isDelete) {
            VisitParticipantShareHandler.afterDelete(Trigger.old);
        }
    }
}