/**
 * IntegrationException
 *
 * Typed exception hierarchy for integration failures.
 * Callers can catch at the appropriate level of specificity:
 *   - IntegrationException.TransientException  → retry is safe
 *   - IntegrationException.PermanentException  → do not retry; alert/DLQ
 *   - IntegrationException                     → unknown category
 *
 * BRD ref: F-04 Integration Infrastructure
 */
public virtual class IntegrationException extends Exception {

    /**
     * TransientException
     *
     * Thrown when the remote system returned a response that may succeed
     * on a subsequent attempt (5xx, 408 Request Timeout, 429 Too Many Requests,
     * or a network-level connection failure).
     *
     * Must extend the outer IntegrationException — otherwise callers that
     * catch / instanceof-check against IntegrationException won't see the
     * subtype (original F-04 scaffolding had `extends Exception`; fixed
     * during S2-POM-03a deploy when the compiler rejected the base class).
     */
    public class TransientException extends IntegrationException {}

    /**
     * PermanentException
     *
     * Thrown when the remote system returned a definitive failure response
     * that will not be resolved by retrying (4xx other than 408/429).
     */
    public class PermanentException extends IntegrationException {}
}