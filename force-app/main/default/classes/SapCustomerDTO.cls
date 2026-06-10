/**
 * SapCustomerDTO
 * -----------------------------------------------------------------
 * SKELETON ONLY — placeholder DTO for SAP Customer master payloads.
 *
 * The real SAP Customer payload structure is unresolved at this slice.
 * See OQ-S0-ITI-02-001. Inner Request/Response classes will be added
 * once the SAP Customer master OData contract is published by the
 * SAP Basis team and validated against BRD §11.2.2.4 + §17.
 *
 * Until then this class exists to:
 *   - Reserve the API name `SapCustomerDTO` so callers can be authored
 *     against the type.
 *   - Make the SapCustomerAdapter skeleton compile against an existing
 *     symbol when future code is added.
 *
 * NO fictional fields are declared here intentionally. Adding speculative
 * fields would create downstream serialization mismatches once the real
 * contract is published.
 */
public inherited sharing class SapCustomerDTO {
    public SapCustomerDTO() {}
}