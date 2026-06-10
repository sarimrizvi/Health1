/**
 * ContractStatusDTO
 *
 * Outbound DTO for ibCustomer360Panel Section 2 (Contract status badge).
 * status buckets align with Account_Contract_Renewal_Reminder flow
 * thresholds (60/30/15/0 days) so UI and scheduled alerts stay in sync.
 */
public class ContractStatusDTO {
    @AuraEnabled public Date    startDate;
    @AuraEnabled public Date    endDate;
    @AuraEnabled public Integer daysToExpiry;
    @AuraEnabled public String  status;  // Expired | Critical | Warning | Notice | Current | No Contract
}