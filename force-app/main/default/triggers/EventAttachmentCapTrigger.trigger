trigger EventAttachmentCapTrigger on ContentDocumentLink (before insert) {
    EventAttachmentCapHandler.enforceCap(Trigger.new);
}