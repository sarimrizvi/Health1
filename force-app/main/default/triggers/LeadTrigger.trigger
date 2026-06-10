/**
 * LeadTrigger
 *
 * One-line dispatch trigger for the standard Lead object. Delegates all
 * phase-specific logic to {@link LeadTriggerHandler}. Introduced by slice
 * S2-LMQ-02 (Lead routing service).
 *
 * No business logic in the trigger itself per
 * `.claude/standards/apex.md` (one trigger per object, delegate to a
 * handler).
 */
trigger LeadTrigger on Lead (before insert, before update) {
    new LeadTriggerHandler().run();
}