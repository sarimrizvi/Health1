/**
 * LeadAssignmentService
 *
 * Resolves the assigned owner for incoming Leads using the
 * {@link LeadAssignmentMatrix__mdt} custom metadata type. Introduced by
 * slice S2-LMQ-02 (Lead routing service) per architect §B6.
 *
 * Scope locked to S2-LMQ-02:
 *   - Domestic-routing infrastructure ONLY (matrix CMT structure + service
 *     + trigger wiring + tests).
 *   - NO matrix rows are deployed in this slice. Production rows arrive
 *     from the BR-S1-T4 IB matrix workshop output and a separate domestic
 *     matrix sign-off. Until then, the service is INERT — it queries the
 *     matrix, finds zero active rows, and assigns nothing.
 *   - Matching dimension limited to Lead.Theme__c (the only routable Lead
 *     custom field deployed in S2-LMQ-01). Region / Business Type / Product
 *     Category dimensions are wildcarded server-side because the
 *     corresponding Lead custom fields do not exist yet. They will be
 *     enabled by a focused future slice that adds those Lead fields.
 *
 * Sharing
 * -------
 * Declared `with sharing` so any Lead DML inherits the invoking user's
 * record visibility. The CMT itself does not enforce sharing (CMT is global
 * read-only metadata) — that is consistent with how Salesforce treats CMTs.
 *
 * Bulk safety
 * -----------
 *   - One SOQL per call to fetch the matrix (cached in a static field
 *     within a single transaction).
 *   - Zero DML inside this service: it only mutates in-memory Lead.OwnerId
 *     fields. The trigger handler that invokes the service runs in a
 *     before-insert / before-update phase so the platform persists the
 *     mutated Owner without an extra DML statement.
 */
public with sharing class LeadAssignmentService {

    /**
     * Test seam: tests can override the matrix rows used by the service
     * without inserting CMT records (CMT is metadata, not DML-able from a
     * test). When non-null, the service uses this list instead of querying.
     */
    @TestVisible
    private static List<LeadAssignmentMatrix__mdt> matrixOverride;

    /**
     * Per-transaction cache of the active matrix rows. Cleared by setting
     * matrixOverride in tests. Production code uses this cache to avoid
     * re-querying the CMT on every batch in the same transaction.
     */
    private static List<LeadAssignmentMatrix__mdt> cachedActiveMatrix;

    /**
     * Resolves and applies routing for the supplied leads in-place.
     * Each lead whose match function returns a non-null Assigned_User_Id__c
     * has its OwnerId mutated. Leads with no match are left untouched
     * (the platform's default ownership rules apply).
     *
     * Bulk-safe: one matrix fetch, in-memory iteration, zero DML.
     *
     * @param leads The leads to route. Null/empty input is a no-op.
     */
    public static void assignLeads(List<Lead> leads) {
        if (leads == null || leads.isEmpty()) {
            return;
        }
        List<LeadAssignmentMatrix__mdt> matrix = getActiveMatrix();
        if (matrix.isEmpty()) {
            // Inert mode — no matrix rows have been deployed yet
            // (BR-S1-T4 workshop output is the gating dependency).
            return;
        }
        for (Lead l : leads) {
            Id resolvedOwner = resolveOwnerForLead(l, matrix);
            if (resolvedOwner != null) {
                l.OwnerId = resolvedOwner;
            }
        }
    }

    /**
     * Returns the cached active matrix rows, populating the cache on the
     * first call within a transaction. Tests bypass the cache by setting
     * {@link #matrixOverride}.
     */
    @TestVisible
    private static List<LeadAssignmentMatrix__mdt> getActiveMatrix() {
        if (matrixOverride != null) {
            return matrixOverride;
        }
        if (cachedActiveMatrix != null) {
            return cachedActiveMatrix;
        }
        cachedActiveMatrix = [
            SELECT Business_Type__c, Region__c, Theme__c,
                   Product_Category__c, Assigned_User_Id__c, Is_Active__c
            FROM LeadAssignmentMatrix__mdt
            WHERE Is_Active__c = true
        ];
        return cachedActiveMatrix;
    }

    /**
     * Walks the matrix in declared order and returns the Assigned_User_Id__c
     * of the first row whose criteria match the lead. Null criteria are
     * wildcards.
     *
     * @return A valid User Id, or null when no row matches or the matched
     *         row's Assigned_User_Id__c is invalid / blank.
     */
    private static Id resolveOwnerForLead(Lead l, List<LeadAssignmentMatrix__mdt> matrix) {
        for (LeadAssignmentMatrix__mdt row : matrix) {
            if (matches(row, l)) {
                return parseUserId(row.Assigned_User_Id__c);
            }
        }
        return null;
    }

    /**
     * Match function. Theme__c is the ONLY dimension currently evaluated
     * because it is the only Lead custom field deployed by S2-LMQ-01.
     * Other dimensions (Region, Business Type, Product Category) are
     * wildcarded server-side and will be enabled when a future slice adds
     * the corresponding Lead custom fields.
     */
    @TestVisible
    private static Boolean matches(LeadAssignmentMatrix__mdt row, Lead l) {
        if (row.Is_Active__c != true) {
            return false;
        }
        if (row.Theme__c != null && row.Theme__c != l.Theme__c) {
            return false;
        }
        // Region / Business Type / Product Category wildcarded — see class header.
        return true;
    }

    /**
     * Defensive parse: a CMT row could carry an invalid User Id string
     * (deactivated user, typo, wrong sandbox refresh). The service must
     * NOT throw on bad data — it logs nothing and returns null so the
     * lead falls back to the platform's default ownership.
     */
    private static Id parseUserId(String idText) {
        if (String.isBlank(idText)) {
            return null;
        }
        try {
            Id parsed = (Id) idText;
            if (parsed.getSobjectType() != User.SObjectType) {
                return null;
            }
            return parsed;
        } catch (StringException e) {
            return null;
        }
    }
}