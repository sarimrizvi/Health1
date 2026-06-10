/**
 * OpportunityTrigger
 *
 * One-line dispatch trigger for the standard Opportunity object. Delegates
 * all phase-specific logic to {@link OpportunityTriggerHandler}. Introduced
 * by slice S2-OPP-02.
 *
 * No business logic in the trigger itself per
 * `.claude/standards/apex.md` (one trigger per object, delegate to a
 * handler).
 */
trigger OpportunityTrigger on Opportunity (before insert, before update) {
    new OpportunityTriggerHandler().run();
}