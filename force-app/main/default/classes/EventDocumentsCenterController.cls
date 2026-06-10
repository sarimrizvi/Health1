public with sharing class EventDocumentsCenterController {

    public class GuidanceRow {
        @AuraEnabled public String title;
        @AuraEnabled public String body;
        @AuraEnabled public String contextNote;
        @AuraEnabled public Decimal sortOrder;
    }

    public class FileRow {
        @AuraEnabled public Id contentDocumentId;
        @AuraEnabled public String title;
        @AuraEnabled public String url;
        @AuraEnabled public String fileExt;
        @AuraEnabled public Decimal sizeKb;
        @AuraEnabled public Datetime uploadedAt;
        @AuraEnabled public String uploadedBy;
        @AuraEnabled public String docType;
    }

    public class TypeOption {
        @AuraEnabled public String label;
        @AuraEnabled public String value;
    }

    public class CenterData {
        @AuraEnabled public List<GuidanceRow> guidance;
        @AuraEnabled public List<FileRow> files;
        @AuraEnabled public List<TypeOption> docTypes;
    }

    @AuraEnabled(cacheable=true)
    public static CenterData getCenterData(Id eventId) {
        CenterData d = new CenterData();
        d.guidance = new List<GuidanceRow>();
        d.files = new List<FileRow>();
        d.docTypes = new List<TypeOption>();

        for (Document_Type_Guidance__mdt g : [
            SELECT Title__c, Body__c, Context_Note__c, Display_Order__c
            FROM Document_Type_Guidance__mdt
            WHERE Is_Active__c = true
            ORDER BY Display_Order__c NULLS LAST, Title__c
        ]) {
            GuidanceRow r = new GuidanceRow();
            r.title = g.Title__c;
            r.body = g.Body__c;
            r.contextNote = g.Context_Note__c;
            r.sortOrder = g.Display_Order__c;
            d.guidance.add(r);
        }

        for (Schema.PicklistEntry pe : Event_Document__c.Document_Type__c.getDescribe().getPicklistValues()) {
            if (!pe.isActive()) continue;
            TypeOption t = new TypeOption();
            t.label = pe.getLabel();
            t.value = pe.getValue();
            d.docTypes.add(t);
        }

        if (eventId == null) return d;

        Set<Id> cdIds = new Set<Id>();
        for (ContentDocumentLink cdl : [
            SELECT ContentDocumentId FROM ContentDocumentLink
            WHERE LinkedEntityId = :eventId
        ]) cdIds.add(cdl.ContentDocumentId);

        Map<Id, String> cdIdToDocType = new Map<Id, String>();
        if (!cdIds.isEmpty()) {
            for (Event_Document__c ed : [
                SELECT Id, Document_Type__c FROM Event_Document__c WHERE Event__c = :eventId
            ]) {
                for (ContentDocumentLink cdl : [
                    SELECT ContentDocumentId FROM ContentDocumentLink
                    WHERE LinkedEntityId = :ed.Id AND ContentDocumentId IN :cdIds
                ]) {
                    cdIdToDocType.put(cdl.ContentDocumentId, ed.Document_Type__c);
                }
            }
        }

        if (cdIds.isEmpty()) return d;

        for (ContentVersion cv : [
            SELECT Id, ContentDocumentId, Title, FileExtension, ContentSize, CreatedDate, CreatedBy.Name
            FROM ContentVersion
            WHERE ContentDocumentId IN :cdIds AND IsLatest = true
            ORDER BY CreatedDate DESC
        ]) {
            FileRow f = new FileRow();
            f.contentDocumentId = cv.ContentDocumentId;
            f.title = cv.Title;
            f.fileExt = cv.FileExtension;
            f.sizeKb = (cv.ContentSize != null) ? (Decimal.valueOf(cv.ContentSize) / 1024).setScale(1) : 0;
            f.uploadedAt = cv.CreatedDate;
            f.uploadedBy = cv.CreatedBy.Name;
            f.url = '/lightning/r/ContentDocument/' + cv.ContentDocumentId + '/view';
            f.docType = cdIdToDocType.get(cv.ContentDocumentId);
            d.files.add(f);
        }
        return d;
    }

    @AuraEnabled
    public static void tagUploadedFiles(Id eventId, List<Id> contentDocumentIds, String docType) {
        if (eventId == null || contentDocumentIds == null || contentDocumentIds.isEmpty() || String.isBlank(docType)) {
            return;
        }
        Event_Document__c ed = new Event_Document__c(
            Event__c = eventId,
            Document_Type__c = docType
        );
        insert ed;

        List<ContentDocumentLink> links = new List<ContentDocumentLink>();
        for (Id cdId : contentDocumentIds) {
            links.add(new ContentDocumentLink(
                LinkedEntityId = ed.Id,
                ContentDocumentId = cdId,
                ShareType = 'V',
                Visibility = 'AllUsers'
            ));
        }
        if (!links.isEmpty()) insert links;
    }
}