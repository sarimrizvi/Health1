public with sharing class EventExpenseGridController {

    public class ExpenseRow {
        @AuraEnabled public Id expenseId;
        @AuraEnabled public String category;
        @AuraEnabled public Decimal budgetAmount;
        @AuraEnabled public Decimal actualAmount;
        @AuraEnabled public String description;
    }

    public class GridResult {
        @AuraEnabled public List<ExpenseRow> rows;
        @AuraEnabled public Integer attachmentCount;
        @AuraEnabled public Boolean canEditBudget;
        @AuraEnabled public Boolean canEditActual;
        @AuraEnabled public Boolean showActualColumn;
        @AuraEnabled public String recordTypeDevName;
    }

    private static final Set<String> ACTUAL_RTS = new Set<String>{ 'Sironix_Event' };
    private static final Set<String> ACTUAL_STATUSES = new Set<String>{ 'Approved', 'Completed' };
    private static final Set<String> BUDGET_STATUSES = new Set<String>{ 'Draft' };

    @AuraEnabled(cacheable=false)
    public static GridResult loadGrid(Id eventId) {
        GridResult res = new GridResult();
        res.rows = new List<ExpenseRow>();
        res.attachmentCount = 0;
        res.canEditBudget = false;
        res.canEditActual = false;
        res.showActualColumn = false;
        if (eventId == null) return res;

        Map<String, ExpenseRow> byCategory = new Map<String, ExpenseRow>();
        for (Schema.PicklistEntry pe : Event_Expense__c.Expense_Category__c.getDescribe().getPicklistValues()) {
            if (!pe.isActive()) continue;
            ExpenseRow row = new ExpenseRow();
            row.category = pe.getValue();
            byCategory.put(pe.getValue(), row);
        }

        for (Event_Expense__c ex : [
            SELECT Id, Expense_Category__c, Budget_Amount__c, Actual_Amount__c, Description__c
            FROM Event_Expense__c
            WHERE Event__c = :eventId
        ]) {
            ExpenseRow existing = byCategory.get(ex.Expense_Category__c);
            if (existing == null) {
                existing = new ExpenseRow();
                existing.category = ex.Expense_Category__c;
                byCategory.put(ex.Expense_Category__c, existing);
            }
            existing.expenseId = ex.Id;
            existing.budgetAmount = ex.Budget_Amount__c;
            existing.actualAmount = ex.Actual_Amount__c;
            existing.description = ex.Description__c;
        }

        res.rows.addAll(byCategory.values());

        res.attachmentCount = [
            SELECT COUNT()
            FROM ContentDocumentLink
            WHERE LinkedEntityId = :eventId
        ];

        Event__c evt = [
            SELECT Id, Status__c, RecordType.DeveloperName
            FROM Event__c
            WHERE Id = :eventId
            LIMIT 1
        ];
        res.recordTypeDevName = evt.RecordType.DeveloperName;
        res.showActualColumn = ACTUAL_RTS.contains(evt.RecordType.DeveloperName);
        res.canEditBudget = BUDGET_STATUSES.contains(evt.Status__c);
        res.canEditActual = res.showActualColumn && ACTUAL_STATUSES.contains(evt.Status__c);

        return res;
    }

    @AuraEnabled
    public static void saveGrid(Id eventId, List<ExpenseRow> rows) {
        if (eventId == null || rows == null) return;

        // Re-evaluate gates server-side so a manipulated payload can't bypass them.
        Event__c evt = [
            SELECT Status__c, RecordType.DeveloperName
            FROM Event__c
            WHERE Id = :eventId
            LIMIT 1
        ];
        Boolean canBudget = BUDGET_STATUSES.contains(evt.Status__c);
        Boolean canActual = ACTUAL_RTS.contains(evt.RecordType.DeveloperName)
                            && ACTUAL_STATUSES.contains(evt.Status__c);

        List<Event_Expense__c> toUpsert = new List<Event_Expense__c>();
        List<Event_Expense__c> toDelete = new List<Event_Expense__c>();
        for (ExpenseRow r : rows) {
            Boolean hasBudget = canBudget && r.budgetAmount != null;
            Boolean hasActual = canActual && r.actualAmount != null;
            Boolean hasDescription = r.description != null && r.description.trim().length() > 0;
            if (!hasBudget && !hasActual && !hasDescription) {
                if (r.expenseId != null) toDelete.add(new Event_Expense__c(Id = r.expenseId));
                continue;
            }
            Event_Expense__c ex = new Event_Expense__c();
            if (r.expenseId != null) {
                ex.Id = r.expenseId;
                // Event__c is a Master-Detail FK — not writeable on update.
            } else {
                ex.Event__c = eventId;
            }
            ex.Expense_Category__c = r.category;
            if (canBudget) ex.Budget_Amount__c = r.budgetAmount;
            if (canActual) ex.Actual_Amount__c = r.actualAmount;
            ex.Description__c = r.description;
            toUpsert.add(ex);
        }
        if (!toUpsert.isEmpty()) Database.upsert(toUpsert, AccessLevel.USER_MODE);
        if (!toDelete.isEmpty()) Database.delete(toDelete, AccessLevel.USER_MODE);
    }
}