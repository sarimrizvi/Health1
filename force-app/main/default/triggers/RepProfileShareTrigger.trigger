trigger RepProfileShareTrigger on Rep_Profile__c (after insert, after update) {
    RepProfileShareHandler.maintainShares(Trigger.new, Trigger.oldMap);
}