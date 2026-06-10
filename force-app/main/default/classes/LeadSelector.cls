/**
 * LeadSelector
 *
 * Read-only selector for the standard Lead object. Introduced by slice
 * S2-LMQ-02 (Lead routing service) per architect §B6 implementation slice 2.
 *
 * Scope locked to S2-LMQ-02:
 *   - selectByIds: bulk-safe SOQL by Id with the routable field set
 *
 * Sharing
 * -------
 * Declared `with sharing` so all Lead reads honour the invoking user's
 * row-level visibility per `.claude/standards/security.md`.
 */
public with sharing class LeadSelector {

    /**
     * Selects Leads by Id and returns the routable field set used by
     * {@link LeadAssignmentService}. The field set is intentionally narrow:
     * additional fields can be added in a focused future slice.
     *
     * @param leadIds Set of Lead Ids to fetch (null/empty returns an empty list).
     * @return List of Lead records (may be smaller than the input set if some
     *         Ids are not visible to the running user).
     */
    public static List<Lead> selectByIds(Set<Id> leadIds) {
        if (leadIds == null || leadIds.isEmpty()) {
            return new List<Lead>();
        }
        return [
            SELECT Id, OwnerId, Theme__c, Country, LeadSource
            FROM Lead
            WHERE Id IN :leadIds
        ];
    }
}