/**
 * LeadConversionService
 *
 * MSO-gated lead conversion. Introduced by slice S2-LMQ-04 per architect
 * §B6 slice 4: "MSO conversion flow + LeadConversionService".
 *
 * Scope locked to S2-LMQ-04:
 *   - Authority check: caller must have User.MSO_Conversion_Authority__c
 *     (deployed in S0-UMA-03). Non-MSO callers get a per-row failure
 *     result; the service does NOT throw. Failure-as-data lets the Flow
 *     wrapper surface the error to the user without terminating.
 *   - Bulk-safe: takes a List<Id>, builds Database.LeadConvert objects,
 *     calls Database.convertLead with allOrNone=false. One SOQL for
 *     existing-account lookups, one SOQL for the converted-status label.
 *   - Existing-account linking: when Lead.Account__c (deployed by
 *     S2-LMQ-01) is set, the conversion targets that Account instead of
 *     creating a duplicate. This implements BR-LMQ-006.
 *   - Campaign carry-forward: Lead.Primary_Campaign__c (S2-LMQ-21) flows
 *     to Opportunity.CampaignId on conversion. Additional Campaigns attach
 *     via standard CampaignMember junction.
 *   - Always creates an Opportunity (doNotCreateOpportunity=false). The
 *     Opportunity's record type is the org default for the running user
 *     UNLESS the Lead carries a `Theme__c` value — IB-tagged Leads have
 *     their Opportunity re-record-typed to `IB_Opportunity` in a second
 *     DML pass (S2-LMQ-04a).
 *
 * Out of scope (each is a deliberate placeholder for a focused future slice):
 *   - Tender / CapEx per-record-type conversion mapping (only IB is wired today)
 *   - Lead-to-Account / Lead-to-Contact / Lead-to-Opportunity FIELD mapping
 *     beyond the platform default (custom mappings live on the Lead in
 *     Setup → Lead Custom Field Mappings — admin handover)
 *   - Approval workflow trigger after conversion (BR-LMQ-009)
 *   - IB post-conversion Account tagging (Theme__c → Account)
 *
 * Sharing
 * -------
 * Declared `with sharing` so the conversion honours the invoking user's
 * record visibility per `.claude/standards/security.md`. The MSO
 * authority field is read in the running user context.
 */
public with sharing class LeadConversionService {

    /**
     * Per-row result returned to the Flow / LWC / Apex caller.
     */
    public class ConvertResult {
        @InvocableVariable @AuraEnabled public Id leadId;
        @InvocableVariable @AuraEnabled public Boolean success;
        @InvocableVariable @AuraEnabled public String message;
        @InvocableVariable @AuraEnabled public Id accountId;
        @InvocableVariable @AuraEnabled public Id contactId;
        @InvocableVariable @AuraEnabled public Id opportunityId;
    }

    /**
     * Invocable entry point. Convert one or more Leads to
     * Account+Contact+Opportunity, gated by MSO authority.
     *
     * @param leadIds Lead Ids to convert. Null/empty returns an empty list.
     * @return One ConvertResult per input row, in the same order.
     */
    @InvocableMethod(
        label='Convert Lead as MSO'
        description='Converts Leads to Account/Contact/Opportunity. Caller must have User.MSO_Conversion_Authority__c = true.'
    )
    public static List<ConvertResult> convertLeadAsMso(List<Id> leadIds) {
        List<ConvertResult> results = new List<ConvertResult>();
        if (leadIds == null || leadIds.isEmpty()) {
            return results;
        }

        // Authority gate. Failure-as-data per row so the caller (Flow)
        // surfaces the error without terminating the interview.
        if (!hasMsoAuthority()) {
            for (Id leadId : leadIds) {
                results.add(buildFailure(
                    leadId,
                    'Unauthorized: User.MSO_Conversion_Authority__c must be true to convert leads.'
                ));
            }
            return results;
        }

        // Resolve the converted-status label once. Org-config sanity check.
        String convertedStatus = resolveConvertedStatus();
        if (convertedStatus == null) {
            for (Id leadId : leadIds) {
                results.add(buildFailure(
                    leadId,
                    'Org has no LeadStatus marked as converted. Configure a converted status before retrying.'
                ));
            }
            return results;
        }

        // Read existing-account lookups (S2-LMQ-01 deployed Lead.Account__c)
        // AND the IB Theme__c tag (S2-LMQ-04a routes tagged leads to the IB
        // Opportunity record type after conversion).
        // S2-LMQ-16 adds Account.Lifecycle_Status stamping on conversion.
        // S2-LMQ-21 adds Primary_Campaign__c → Opportunity.CampaignId (BA 2026-04-23).
        // S3-QA-05 removed Product_Registration_Status__c carry-forward —
        // canonical writer is now the Opp auto-stamp flow (live from
        // Account.BillingCountry × Theme × CMT, per BRD matrix row 20).
        Map<Id, Lead> leadById = new Map<Id, Lead>([
            SELECT Id, Account__c, Theme__c,
                   Fulfillment_Type__c, Primary_Campaign__c
            FROM Lead
            WHERE Id IN :leadIds
        ]);

        // Build LeadConvert objects in input order so the result list
        // maps 1:1 to the input list.
        List<Database.LeadConvert> converts = new List<Database.LeadConvert>();
        for (Id leadId : leadIds) {
            Database.LeadConvert lc = new Database.LeadConvert();
            lc.setLeadId(leadId);
            lc.setConvertedStatus(convertedStatus);
            lc.setDoNotCreateOpportunity(false);
            Lead l = leadById.get(leadId);
            if (l != null && l.Account__c != null) {
                lc.setAccountId(l.Account__c);
            }
            converts.add(lc);
        }

        List<Database.LeadConvertResult> lcResults =
            Database.convertLead(converts, /* allOrNone */ false);

        // Collect Opportunities created from IB-themed Leads so we can
        // reassign them to the IB_Opportunity record type in one bulk DML.
        // The LeadConvert API has no direct "Opportunity RT" setter, so the
        // correction runs post-conversion.
        List<Id> ibOpportunityIds = new List<Id>();

        // S2-LMQ-16 — post-conversion field carry-forward (Product Reg Status
        // Lead→Opp, Account.Lifecycle_Status=Dormant).
        Map<Id, Id> accountToLeadId = new Map<Id, Id>();
        Map<Id, Id> opportunityToLeadId = new Map<Id, Id>();

        for (Integer i = 0; i < lcResults.size(); i++) {
            Database.LeadConvertResult lcr = lcResults[i];
            ConvertResult r = new ConvertResult();
            r.leadId = leadIds[i];
            if (lcr.isSuccess()) {
                r.success       = true;
                r.message       = 'Converted';
                r.accountId     = lcr.getAccountId();
                r.contactId     = lcr.getContactId();
                r.opportunityId = lcr.getOpportunityId();

                Lead lead = leadById.get(leadIds[i]);
                if (r.opportunityId != null
                    && lead != null
                    && !String.isBlank(lead.Theme__c)) {
                    ibOpportunityIds.add(r.opportunityId);
                }

                // S2-LMQ-16 — track Lead → Account / Opportunity links for
                // post-conversion stamping.
                if (r.accountId != null) {
                    accountToLeadId.put(r.accountId, leadIds[i]);
                }
                if (r.opportunityId != null) {
                    opportunityToLeadId.put(r.opportunityId, leadIds[i]);
                }
            } else {
                r.success = false;
                r.message = flattenErrors(lcr.getErrors());
            }
            results.add(r);
        }

        if (!ibOpportunityIds.isEmpty()) {
            routeOpportunitiesToIbRecordType(ibOpportunityIds);
        }

        // S2-LMQ-16 / S2-LMQ-17 — stamp new-from-conversion Accounts:
        //   Lifecycle_Status__c = 'Dormant'   (S2-LMQ-16, IB-LEA-003 AC4)
        //   Is_Active_HML__c    = true        (S2-LMQ-17, LEA-003 AC1)
        // LEA-003 AC1 also requests SAP_Customer_Id__c = 'Pending', but the
        // field is a unique External Id — the literal 'Pending' collides
        // across records. Blank value IS the canonical upsert-anchor pattern;
        // SAP sync populates the real value on first invoice. Tracked as
        // OQ-LEA-003-SAP.
        // Skip when Lead.Account__c was set — an existing Account was reused.
        if (!accountToLeadId.isEmpty()) {
            List<Account> accsToStamp = new List<Account>();
            for (Id accId : accountToLeadId.keySet()) {
                Id leadId = accountToLeadId.get(accId);
                Lead src = leadById.get(leadId);
                if (src != null && src.Account__c == accId) {
                    // Existing Account reused — don't override its defaults.
                    continue;
                }
                accsToStamp.add(new Account(
                    Id = accId,
                    Lifecycle_Status__c = 'Dormant',
                    Is_Active_HML__c = true
                ));
            }
            if (!accsToStamp.isEmpty()) {
                update accsToStamp;
            }
        }

        // S2-LMQ-21 — carry Primary_Campaign__c → Opportunity.CampaignId
        // (IB-LEA-004 AC4, BA confirmed 2026-04-23). Additional Campaigns
        // attach via standard CampaignMember junction.
        //
        // Product_Registration_Status__c is NO LONGER carried from Lead:
        // S3-QA-05 introduced Opp_Auto_Stamp_Product_Registration_Status
        // (before-save flow) which computes it live from
        // Account.BillingCountry × Theme__c × Product_Country_Mapping__mdt.
        // Carrying the Lead's frozen value would fight the flow; the flow
        // is the canonical writer per BRD Opportunity matrix row 20.
        if (!opportunityToLeadId.isEmpty()) {
            Map<Id, Lead> leadCarryFwd = new Map<Id, Lead>([
                SELECT Id, Primary_Campaign__c
                FROM Lead WHERE Id IN :opportunityToLeadId.values()
            ]);
            List<Opportunity> oppsToStamp = new List<Opportunity>();
            for (Id oppId : opportunityToLeadId.keySet()) {
                Lead src = leadCarryFwd.get(opportunityToLeadId.get(oppId));
                if (src == null) continue;
                if (src.Primary_Campaign__c != null) {
                    oppsToStamp.add(new Opportunity(
                        Id = oppId,
                        CampaignId = src.Primary_Campaign__c
                    ));
                }
            }
            if (!oppsToStamp.isEmpty()) {
                update oppsToStamp;
            }
        }

        return results;
    }

    /**
     * Bulk-update the given Opportunities to the IB_Opportunity record type.
     * Wrapped so the lookup of the RT id runs exactly once per call. Silently
     * skips if the org has no IB_Opportunity record type configured (defensive
     * — should never happen in deployed state, but the service must not throw
     * on bad config).
     */
    @TestVisible
    private static void routeOpportunitiesToIbRecordType(List<Id> oppIds) {
        if (oppIds == null || oppIds.isEmpty()) {
            return;
        }
        Schema.RecordTypeInfo ibInfo =
            Schema.SObjectType.Opportunity
                .getRecordTypeInfosByDeveloperName()
                .get('IB_Opportunity');
        if (ibInfo == null) {
            return;
        }
        Id ibRtId = ibInfo.getRecordTypeId();
        List<Opportunity> toUpdate = new List<Opportunity>();
        for (Id oid : oppIds) {
            toUpdate.add(new Opportunity(Id = oid, RecordTypeId = ibRtId));
        }
        // The running user (MSO) may not have the IB_Opportunity record
        // type assigned to their profile — that's a separate admin-handover
        // concern. Re-typing the freshly-converted Opportunity is a pipeline
        // step (the system choosing the right RT based on Lead.Theme__c),
        // not a user edit. SYSTEM_MODE bypasses the profile RT visibility
        // check for this single DML, leaving all other sharing intact.
        Database.update(toUpdate, AccessLevel.SYSTEM_MODE);
    }

    /**
     * Test seam — also the production implementation. Reads the
     * running user's MSO_Conversion_Authority__c via SOQL. Returns
     * false defensively if the field is null.
     */
    @TestVisible
    private static Boolean hasMsoAuthority() {
        for (User u : [
            SELECT MSO_Conversion_Authority__c
            FROM User
            WHERE Id = :UserInfo.getUserId()
            LIMIT 1
        ]) {
            return u.MSO_Conversion_Authority__c == true;
        }
        return false;
    }

    /**
     * Resolves the org's converted LeadStatus label. Returns null if
     * the org has no converted status configured (which should never
     * happen on a properly-configured org but the service must not
     * throw on bad config).
     */
    @TestVisible
    private static String resolveConvertedStatus() {
        for (LeadStatus ls : [
            SELECT MasterLabel FROM LeadStatus WHERE IsConverted = true LIMIT 1
        ]) {
            return ls.MasterLabel;
        }
        return null;
    }

    private static ConvertResult buildFailure(Id leadId, String msg) {
        ConvertResult r = new ConvertResult();
        r.leadId  = leadId;
        r.success = false;
        r.message = msg;
        return r;
    }

    private static String flattenErrors(List<Database.Error> errors) {
        if (errors == null || errors.isEmpty()) {
            return 'Unknown convert error';
        }
        List<String> parts = new List<String>();
        for (Database.Error e : errors) {
            parts.add(e.getStatusCode() + ': ' + e.getMessage());
        }
        return String.join(parts, ' | ');
    }
}