/**
 * AccountDmuController
 *
 * Apex controller for the accountDmuMap LWC (ACT-002 AC78). Returns the
 * Decision Making Unit view for an Account: every Contact linked via
 * AccountContactRelation with a Hospital_Role__c populated, grouped by
 * that role.
 *
 * `with sharing` — DMU maps must honour rep visibility: a rep only sees
 * contacts on accounts they have access to.
 */
public with sharing class AccountDmuController {

    @AuraEnabled(cacheable=true)
    public static List<DmuMemberDTO> getDmuForAccount(Id accountId) {
        List<DmuMemberDTO> out = new List<DmuMemberDTO>();
        if (accountId == null) {
            return out;
        }
        // S4-CON-01 — also surface Influence_Level (DMU classification) so
        // the LWC can flag Decision Makers visually + sort by influence.
        for (AccountContactRelation acr : [
            SELECT Id,
                   Contact.Id,
                   Contact.Name,
                   Contact.Doctor_Speciality__c,
                   Contact.HCP_Categorisation__c,
                   Contact.Last_Visit_Date__c,
                   Hospital_Role__c,
                   Contact_Role__c,
                   Influence_Level__c,
                   Is_Primary_Account__c
            FROM AccountContactRelation
            WHERE AccountId = :accountId
              AND (Hospital_Role__c != null OR Influence_Level__c != null)
            ORDER BY Hospital_Role__c ASC, Contact.LastName ASC
        ]) {
            DmuMemberDTO d = new DmuMemberDTO();
            d.relationId       = acr.Id;
            d.contactId        = acr.Contact.Id;
            d.contactName      = acr.Contact.Name;
            d.hospitalRole     = acr.Hospital_Role__c;
            d.contactRole      = acr.Contact_Role__c;
            d.influenceLevel   = acr.Influence_Level__c;
            d.doctorSpeciality = acr.Contact.Doctor_Speciality__c;
            d.hcpCategory      = acr.Contact.HCP_Categorisation__c;
            d.lastVisitDate    = acr.Contact.Last_Visit_Date__c;
            d.isPrimaryAccount = acr.Is_Primary_Account__c == true;
            d.isDecisionMaker  = acr.Influence_Level__c == 'Decision Maker';
            out.add(d);
        }
        return out;
    }
}