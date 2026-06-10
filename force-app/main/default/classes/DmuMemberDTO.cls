/**
 * DmuMemberDTO
 *
 * Outbound DTO for accountDmuMap — one row per Contact in the Account's
 * Decision Making Unit (governance + procurement + clinical roles).
 */
public class DmuMemberDTO {
    @AuraEnabled public Id      relationId;
    @AuraEnabled public Id      contactId;
    @AuraEnabled public String  contactName;
    @AuraEnabled public String  hospitalRole;
    @AuraEnabled public String  contactRole;
    @AuraEnabled public String  influenceLevel;
    @AuraEnabled public String  doctorSpeciality;
    @AuraEnabled public String  hcpCategory;
    @AuraEnabled public Date    lastVisitDate;
    @AuraEnabled public Boolean isPrimaryAccount;
    @AuraEnabled public Boolean isDecisionMaker;
}