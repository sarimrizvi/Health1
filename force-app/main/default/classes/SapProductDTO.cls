/**
 * SapProductDTO
 * -----------------------------------------------------------------
 * SKELETON ONLY — placeholder DTO for SAP Product master payloads.
 *
 * The real SAP Product payload structure is unresolved at this slice.
 * See OQ-S0-ITI-02-002. Inner Request/Response classes will be added
 * once the SAP Product / Price master OData contract is published by
 * the SAP Basis team and validated against BRD §11.2.2.4 + §17.
 *
 * Until then this class exists to:
 *   - Reserve the API name `SapProductDTO` so callers can be authored
 *     against the type.
 *   - Make the SapProductAdapter skeleton compile against an existing
 *     symbol when future code is added.
 *
 * NO fictional fields are declared here intentionally. Adding speculative
 * fields would create downstream serialization mismatches once the real
 * contract is published.
 */
public inherited sharing class SapProductDTO {
    public SapProductDTO() {}
}