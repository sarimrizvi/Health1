/**
 * AccountTeamMemberTrigger
 *
 * - Restricts create/edit/delete to System Administrator profile and users
 *   with User.MSO_Conversion_Authority__c = true.
 * - Defaults TeamMemberRole to 'FLM' when blank on insert.
 */
trigger AccountTeamMemberTrigger on AccountTeamMember (before insert, before update, before delete) {
    if (Trigger.isInsert || Trigger.isUpdate) {
        AccountTeamMemberTriggerHandler.enforceMSOOnly(Trigger.new);
    } else if (Trigger.isDelete) {
        AccountTeamMemberTriggerHandler.enforceMSOOnly(Trigger.old);
    }
    if (Trigger.isInsert) {
        new AccountTeamMemberTriggerHandler().defaultRole(Trigger.new);
    }
}