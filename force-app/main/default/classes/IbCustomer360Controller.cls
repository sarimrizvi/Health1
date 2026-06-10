/**
 * IbCustomer360Controller
 *
 * Apex controller for the ibCustomer360Panel LWC. Returns the per-country
 * Brand (a.k.a. Division) product-registration matrix derived from the
 * Product_Country_Mapping__mdt custom metadata. The matrix is the source
 * of truth for IB-ACC-004 AC1/AC4 — changes to the CMT propagate to every
 * Account in that country without any per-Account update.
 *
 * Parameter-shape: primitive Id inbound, DTO outbound, per
 * .claude/standards/apex.md §"@AuraEnabled parameter shape".
 *
 * Sharing
 * -------
 * `with sharing` — users only see matrix rows for Accounts they can
 * access. The CMT itself is org-wide readable.
 */
public with sharing class IbCustomer360Controller {

    /**
     * Brand registration matrix for the supplied Account's BillingCountry.
     * Returns an empty list if Account has no BillingCountry or if there
     * are no matching CMT rows — the LWC renders the empty state.
     */
    @AuraEnabled(cacheable=true)
    public static List<BrandRegistrationDTO> getBrandRegistrationMatrix(Id accountId) {
        List<BrandRegistrationDTO> out = new List<BrandRegistrationDTO>();
        if (accountId == null) {
            return out;
        }
        Account acc;
        for (Account a : [
            SELECT Id, BillingCountry
            FROM Account
            WHERE Id = :accountId
            LIMIT 1
        ]) {
            acc = a;
        }
        if (acc == null || String.isBlank(acc.BillingCountry)) {
            return out;
        }
        // S3-QA-09: migrated from Product_Country_Mapping__mdt to
        // Product_Registration__c custom object (sandbox CMT deploy blocker +
        // admin UX + reporting needs). Schema is identical for consumers
        // except the License_Number / Regulatory_Authority / Last_Audit_Date
        // additions (not read here — those are for admin UI).
        for (Product_Registration__c m : [
            SELECT Country__c, Division__c, Registration_Status__c,
                   Registration_Expiry_Date__c, Notes__c
            FROM Product_Registration__c
            WHERE Country__c = :acc.BillingCountry
            ORDER BY Division__c ASC
        ]) {
            BrandRegistrationDTO d = new BrandRegistrationDTO();
            d.division         = m.Division__c;
            d.status           = m.Registration_Status__c;
            d.expiryDate       = m.Registration_Expiry_Date__c;
            d.notes            = m.Notes__c;
            out.add(d);
        }
        return out;
    }

    /**
     * Contract renewal status for the supplied Account. Exposes a simple
     * bucket ({Expired, Critical, Warning, Notice, Current, No Contract})
     * that the LWC can highlight without re-deriving the thresholds.
     *
     * Mirrors the thresholds used by Account_Contract_Renewal_Reminder
     * flow (60/30/15-day task windows) so the visual badge and the
     * scheduled-task trigger stay in lockstep.
     */
    @AuraEnabled(cacheable=true)
    public static ContractStatusDTO getContractStatus(Id accountId) {
        ContractStatusDTO out = new ContractStatusDTO();
        out.status = 'No Contract';
        if (accountId == null) {
            return out;
        }
        for (Account a : [
            SELECT Id, Contract_Start_Date__c, Contract_End_Date__c
            FROM Account
            WHERE Id = :accountId
            LIMIT 1
        ]) {
            out.startDate = a.Contract_Start_Date__c;
            out.endDate   = a.Contract_End_Date__c;
            if (a.Contract_End_Date__c == null) {
                return out;
            }
            Integer days = Date.today().daysBetween(a.Contract_End_Date__c);
            out.daysToExpiry = days;
            if (days < 0)        { out.status = 'Expired'; }
            else if (days <= 15) { out.status = 'Critical'; }
            else if (days <= 30) { out.status = 'Warning'; }
            else if (days <= 60) { out.status = 'Notice'; }
            else                 { out.status = 'Current'; }
        }
        return out;
    }
}