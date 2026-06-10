public with sharing class BeatPlanLineBulkController {

    public class RowResult {
        @AuraEnabled public Integer index;
        @AuraEnabled public Boolean ok;
        @AuraEnabled public Id recordId;
        @AuraEnabled public String error;
        public RowResult(Integer i, Boolean o, Id id, String e) {
            this.index = i;
            this.ok = o;
            this.recordId = id;
            this.error = e;
        }
    }

    public class CreateLinesResult {
        @AuraEnabled public Boolean allOk;
        @AuraEnabled public Integer successCount;
        @AuraEnabled public Integer failCount;
        @AuraEnabled public List<RowResult> rows;
        public CreateLinesResult() {
            this.allOk = true;
            this.successCount = 0;
            this.failCount = 0;
            this.rows = new List<RowResult>();
        }
    }

    @AuraEnabled
    public static CreateLinesResult createLines(Id beatPlanId, List<Beat_Plan_Line__c> rows) {
        if (beatPlanId == null) {
            throw new AuraHandledException('Beat Plan id is required.');
        }
        CreateLinesResult resp = new CreateLinesResult();
        if (rows == null || rows.isEmpty()) {
            return resp;
        }
        for (Beat_Plan_Line__c r : rows) {
            r.Beat_Plan__c = beatPlanId;
        }
        Savepoint sp = Database.setSavepoint();
        Database.SaveResult[] srs = Database.insert(rows, false);
        for (Integer i = 0; i < srs.size(); i++) {
            Database.SaveResult sr = srs[i];
            if (sr.isSuccess()) {
                resp.rows.add(new RowResult(i, true, sr.getId(), null));
                resp.successCount++;
            } else {
                String msg = '';
                for (Database.Error err : sr.getErrors()) {
                    msg += err.getMessage() + '; ';
                }
                if (msg.endsWith('; ')) msg = msg.substring(0, msg.length() - 2);
                resp.rows.add(new RowResult(i, false, null, msg));
                resp.failCount++;
                resp.allOk = false;
            }
        }
        if (!resp.allOk) {
            Database.rollback(sp);
        }
        return resp;
    }
}