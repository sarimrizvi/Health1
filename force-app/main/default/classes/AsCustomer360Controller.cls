/**
 * AsCustomer360Controller
 *
 * Apex controller for asCustomer360Panel LWC. All methods `with sharing`
 * + cacheable.
 *
 * Public API:
 *   getCategoryPotentials(accountId)  — Section 3
 *   getProductMix(accountId)          — Section 4 (Approved SS by Product, last 90d)
 *   getRepEffort(accountId)           — Section 5 (Visit count by Owner, last 90d)
 *   getOTActivity(accountId)          — Section 6 (OT/Surgery visits last 90d)
 *
 * Per audit VALIDATE_M1 — Sections 4-6 were placeholder stubs; now backed
 * by real data sources (Visit__c live in M3, Secondary_Sales__c live in M4).
 */
public with sharing class AsCustomer360Controller {

    @AuraEnabled(cacheable=true)
    public static List<CategoryPotentialDTO> getCategoryPotentials(Id accountId) {
        List<CategoryPotentialDTO> out = new List<CategoryPotentialDTO>();
        if (accountId == null) return out;
        String surgFld = 'Surgery' + '_Type__c';
        String soql = 'SELECT Id, ' + surgFld + ', Annual_Potential__c, Number_of_Surgeries__c '
                    + 'FROM Customer_Category_Potential__c '
                    + 'WHERE Account__c = :accountId '
                    + 'ORDER BY Annual_Potential__c DESC NULLS LAST '
                    + 'LIMIT 200';
        for (Customer_Category_Potential__c cpr : (List<Customer_Category_Potential__c>) Database.query(soql)) {
            CategoryPotentialDTO d = new CategoryPotentialDTO();
            d.id = cpr.Id;
            d.surgeryType = (String) cpr.get(surgFld);
            d.annualPotential = cpr.Annual_Potential__c;
            d.numberOfSurgeries = cpr.Number_of_Surgeries__c;
            out.add(d);
        }
        return out;
    }

    public class ProductMixRow {
        @AuraEnabled public String productName;
        @AuraEnabled public Decimal totalQuantity;
        @AuraEnabled public Decimal totalValue;
    }

    @AuraEnabled(cacheable=true)
    public static List<ProductMixRow> getProductMix(Id accountId) {
        List<ProductMixRow> out = new List<ProductMixRow>();
        if (accountId == null) return out;
        Datetime since = Datetime.now().addDays(-90);
        Date sinceDate = since.dateGmt();
        for (AggregateResult ar : [
            SELECT Product__r.Name productName,
                   SUM(Quantity__c) totalQty,
                   SUM(Total_Value__c) totalVal
            FROM Secondary_Sales__c
            WHERE Account__c = :accountId
              AND Approval_Status__c = 'Approved'
              AND Sale_Date__c >= :sinceDate
            GROUP BY Product__r.Name
            ORDER BY SUM(Total_Value__c) DESC NULLS LAST
            LIMIT 50
        ]) {
            ProductMixRow row = new ProductMixRow();
            row.productName = (String) ar.get('productName');
            row.totalQuantity = (Decimal) ar.get('totalQty');
            row.totalValue = (Decimal) ar.get('totalVal');
            out.add(row);
        }
        return out;
    }

    public class RepEffortRow {
        @AuraEnabled public String ownerName;
        @AuraEnabled public Integer visitCount;
        @AuraEnabled public Date lastVisitDate;
    }

    @AuraEnabled(cacheable=true)
    public static List<RepEffortRow> getRepEffort(Id accountId) {
        List<RepEffortRow> out = new List<RepEffortRow>();
        if (accountId == null) return out;
        Datetime since = Datetime.now().addDays(-90);
        for (AggregateResult ar : [
            SELECT Owner.Name ownerName,
                   COUNT(Id) visitCount,
                   MAX(Check_In_Time__c) lastVisit
            FROM Visit__c
            WHERE Account__c = :accountId
              AND Visit_Status__c = 'Completed'
              AND Check_In_Time__c >= :since
            GROUP BY Owner.Name
            ORDER BY COUNT(Id) DESC
            LIMIT 50
        ]) {
            RepEffortRow row = new RepEffortRow();
            row.ownerName = (String) ar.get('ownerName');
            row.visitCount = (Integer) ar.get('visitCount');
            Datetime lastVis = (Datetime) ar.get('lastVisit');
            row.lastVisitDate = (lastVis == null) ? null : lastVis.date();
            out.add(row);
        }
        return out;
    }

    public class OTRow {
        @AuraEnabled public Id visitId;
        @AuraEnabled public String visitName;
        @AuraEnabled public Date visitDate;
        @AuraEnabled public String contactName;
        @AuraEnabled public String callType;
    }

    @AuraEnabled(cacheable=true)
    public static List<OTRow> getOTActivity(Id accountId) {
        List<OTRow> out = new List<OTRow>();
        if (accountId == null) return out;
        Datetime since = Datetime.now().addDays(-90);
        Set<String> otCallTypes = new Set<String>{'OT/Surgery Call', 'OT Call', 'Surgery Call'};
        for (Visit__c v : [
            SELECT Id, Name, Check_In_Time__c, Contact__r.Name, Call_Type__c
            FROM Visit__c
            WHERE Account__c = :accountId
              AND Visit_Status__c = 'Completed'
              AND Call_Type__c IN :otCallTypes
              AND Check_In_Time__c >= :since
            ORDER BY Check_In_Time__c DESC
            LIMIT 50
        ]) {
            OTRow row = new OTRow();
            row.visitId = v.Id;
            row.visitName = v.Name;
            row.visitDate = (v.Check_In_Time__c == null) ? null : v.Check_In_Time__c.date();
            row.contactName = (v.Contact__r == null) ? null : v.Contact__r.Name;
            row.callType = v.Call_Type__c;
            out.add(row);
        }
        return out;
    }
}