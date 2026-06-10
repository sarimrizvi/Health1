/**
 * IntegrationAdapter
 *
 * Interface that all integration adapters must implement.
 * Each concrete adapter encapsulates the protocol, authentication,
 * and payload-translation concerns for a single external system.
 *
 * BRD ref: F-04 Integration Infrastructure
 */
public interface IntegrationAdapter {
    /**
     * Execute a single integration call described by the supplied request.
     *
     * @param request  Fully-populated IntegrationDTO.IntegrationRequest.
     * @return         IntegrationDTO.IntegrationResponse with status, body, and error detail.
     */
    IntegrationDTO.IntegrationResponse execute(IntegrationDTO.IntegrationRequest request);
}