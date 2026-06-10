/**
 * TenderDocumentChecklistController
 *
 * Apex controller for the tenderDocumentChecklist LWC. Queries
 * ContentDocumentLink for the supplied Opportunity, and matches each
 * attached file's title against a hardcoded catalogue of 5 Tender
 * document types. Returns a per-type checklist with required-flag,
 * gating-stage, uploaded status, and matched file titles.
 *
 * Slice S2-OPP-04. Bounded:
 *   - Hardcoded type catalogue (5 entries) — moving the catalogue to a
 *     Custom Metadata Type is a deliberate future enhancement
 *   - Substring match (case-insensitive) on file title — clean files
 *     produced by the Tender data team are the assumption; richer
 *     classification (file extension, ContentVersion fields, etc.) is a
 *     focused future slice
 *   - No write operations, no Opportunity DML, no stage gate enforcement
 *
 * Sharing
 * -------
 * Declared `with sharing` so all Content* reads honour the invoking
 * user's record visibility per `.claude/standards/security.md`.
 */
public with sharing class TenderDocumentChecklistController {

    /**
     * Hardcoded catalogue of Tender document types per BRD §11.2.2.
     * Each row defines: business label, required-yes/no, gating stage
     * (where applicable), and a list of substring tokens that match
     * candidate file titles.
     */
    private static final List<DocTypeDefinition> CATALOGUE = new List<DocTypeDefinition>{
        new DocTypeDefinition('NIT / Tender Notice', true,  'Bid Submitted',     new List<String>{ 'NIT', 'TENDER NOTICE' }),
        new DocTypeDefinition('Technical Bid',       false, '',                  new List<String>{ 'TECHNICAL BID', 'TECH BID' }),
        new DocTypeDefinition('Financial Bid',       false, '',                  new List<String>{ 'FINANCIAL BID', 'FIN BID' }),
        new DocTypeDefinition('Award Letter',        true,  'Won (RC Value Won)', new List<String>{ 'AWARD LETTER', 'AWARD' }),
        new DocTypeDefinition('Contract Agreement',  false, '',                  new List<String>{ 'CONTRACT AGREEMENT', 'CONTRACT' })
    };

    /**
     * Returns the document checklist for the supplied Opportunity.
     * Result is `cacheable=true` so the LWC can use @wire and refreshApex.
     *
     * @param opportunityId Opportunity Id (null/blank returns an empty list).
     */
    @AuraEnabled(cacheable=true)
    public static List<ChecklistItem> getChecklist(Id opportunityId) {
        List<ChecklistItem> results = new List<ChecklistItem>();
        if (opportunityId == null) {
            return results;
        }

        // Build the file-title list for this Opportunity. We query
        // ContentDocumentLink for the linked entity, then ContentDocument
        // for the title. Bulk-safe: one SOQL.
        List<String> fileTitles = new List<String>();
        for (ContentDocumentLink cdl : [
            SELECT ContentDocument.Title
            FROM ContentDocumentLink
            WHERE LinkedEntityId = :opportunityId
        ]) {
            if (cdl.ContentDocument != null && cdl.ContentDocument.Title != null) {
                fileTitles.add(cdl.ContentDocument.Title);
            }
        }

        // For each catalogue entry, find matching files (case-insensitive
        // substring) and assemble the checklist item.
        for (DocTypeDefinition def : CATALOGUE) {
            ChecklistItem item = new ChecklistItem();
            item.documentType    = def.label;
            item.required        = def.required;
            item.requiredAtStage = def.gatingStage;
            item.matchedFiles    = new List<String>();
            for (String title : fileTitles) {
                if (matches(title, def.tokens)) {
                    item.matchedFiles.add(title);
                }
            }
            item.uploaded = !item.matchedFiles.isEmpty();
            results.add(item);
        }
        return results;
    }

    /**
     * Case-insensitive substring match: returns true if the title
     * contains ANY of the tokens. Tokens are uppercased; the title is
     * uppercased once per call.
     */
    @TestVisible
    private static Boolean matches(String title, List<String> tokens) {
        if (String.isBlank(title) || tokens == null) {
            return false;
        }
        String upper = title.toUpperCase();
        for (String token : tokens) {
            if (token != null && upper.contains(token.toUpperCase())) {
                return true;
            }
        }
        return false;
    }

    /**
     * Catalogue row.
     */
    private class DocTypeDefinition {
        public String label;
        public Boolean required;
        public String gatingStage;
        public List<String> tokens;

        public DocTypeDefinition(String label, Boolean required, String gatingStage, List<String> tokens) {
            this.label       = label;
            this.required    = required;
            this.gatingStage = gatingStage;
            this.tokens      = tokens;
        }
    }

    /**
     * DTO returned to the LWC.
     */
    public class ChecklistItem {
        @AuraEnabled public String documentType;
        @AuraEnabled public Boolean required;
        @AuraEnabled public String requiredAtStage;
        @AuraEnabled public Boolean uploaded;
        @AuraEnabled public List<String> matchedFiles;
    }
}