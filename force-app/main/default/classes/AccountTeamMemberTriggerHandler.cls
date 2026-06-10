public with sharing class AccountTeamMemberTriggerHandler {

    private static Boolean cachedIsPrivileged;

    public void defaultRole(List<AccountTeamMember> rows) {
        for (AccountTeamMember m : rows) {
            if (String.isBlank(m.TeamMemberRole)) {
                m.TeamMemberRole = 'FLM';
            }
        }
    }

    public static void enforceMSOOnly(List<AccountTeamMember> rows) {
        if (isPrivileged()) return;
        for (AccountTeamMember m : rows) {
            m.addError('Only MSO users and System Administrators can create, edit, or delete Account Team Members.');
        }
    }

    private static Boolean isPrivileged() {
        if (cachedIsPrivileged != null) return cachedIsPrivileged;
        User u = [SELECT Profile.Name, MSO_Conversion_Authority__c FROM User WHERE Id = :UserInfo.getUserId() LIMIT 1];
        cachedIsPrivileged = (u.Profile.Name == 'System Administrator') || (u.MSO_Conversion_Authority__c == true);
        return cachedIsPrivileged;
    }
}