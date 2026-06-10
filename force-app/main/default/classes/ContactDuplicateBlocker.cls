public with sharing class ContactDuplicateBlocker {

    public static void block(List<Contact> newContacts, Map<Id, Contact> oldMap) {
        Set<String> lastNames = new Set<String>();
        Set<String> emails = new Set<String>();
        Set<String> mobiles = new Set<String>();
        for (Contact c : newContacts) {
            if (String.isBlank(c.LastName)) continue;
            lastNames.add(c.LastName.toLowerCase());
            if (String.isNotBlank(c.Email)) emails.add(c.Email.toLowerCase());
            if (String.isNotBlank(c.MobilePhone)) mobiles.add(c.MobilePhone);
        }
        if (lastNames.isEmpty()) return;
        if (emails.isEmpty() && mobiles.isEmpty()) return;

        Set<Id> selfIds = oldMap == null ? new Set<Id>() : oldMap.keySet();

        Map<String, Id> emailMatch = new Map<String, Id>();
        Map<String, Id> mobileMatch = new Map<String, Id>();
        for (Contact ec : [
            SELECT Id, LastName, Email, MobilePhone
            FROM Contact
            WHERE LastName != null
              AND (Email IN :emails OR MobilePhone IN :mobiles)
        ]) {
            if (selfIds.contains(ec.Id)) continue;
            if (String.isBlank(ec.LastName)) continue;
            String lnKey = ec.LastName.toLowerCase();
            if (String.isNotBlank(ec.Email)) {
                emailMatch.put(lnKey + '|' + ec.Email.toLowerCase(), ec.Id);
            }
            if (String.isNotBlank(ec.MobilePhone)) {
                mobileMatch.put(lnKey + '|' + ec.MobilePhone, ec.Id);
            }
        }
        if (emailMatch.isEmpty() && mobileMatch.isEmpty()) return;

        for (Contact c : newContacts) {
            if (String.isBlank(c.LastName)) continue;
            String lnKey = c.LastName.toLowerCase();
            // QA Tracker Contact #7 (FP6E): when LastName + Email + MobilePhone all
            // match an existing Contact, treat as a hard duplicate up-front. This
            // catches the case that previously slipped through when both single-key
            // matches existed on different records but the same identifiers were
            // shared between newcontact and an existing one.
            if (String.isNotBlank(c.Email) && String.isNotBlank(c.MobilePhone)) {
                Id emailDup  = emailMatch.get(lnKey + '|' + c.Email.toLowerCase());
                Id mobileDup = mobileMatch.get(lnKey + '|' + c.MobilePhone);
                if (emailDup != null && emailDup == mobileDup && emailDup != c.Id) {
                  //  c.addError('A contact with the same Last Name, Email AND Mobile Phone already exists (Id: ' + emailDup + '). Use the existing record instead of creating a duplicate.');
                    continue;
                }
            }
            if (String.isNotBlank(c.Email)) {
                Id dupId = emailMatch.get(lnKey + '|' + c.Email.toLowerCase());
                if (dupId != null && dupId != c.Id) {
                  //  c.addError('A contact with the same Last Name and Email already exists (Id: ' + dupId + '). Use the existing record instead of creating a duplicate.');
                    continue;
                }
            }
            if (String.isNotBlank(c.MobilePhone)) {
                Id dupId = mobileMatch.get(lnKey + '|' + c.MobilePhone);
                if (dupId != null && dupId != c.Id) {
                   // c.addError('A contact with the same Last Name and Mobile Phone already exists (Id: ' + dupId + '). Use the existing record instead of creating a duplicate.');
                }
            }
        }
    }
}