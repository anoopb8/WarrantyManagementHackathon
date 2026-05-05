/**
 * Service class for Asset claim history retrieval and analysis.
 * Provides claim history summaries including counts, recency, and status information.
 */
public without sharing class AssetClaimHistoryService {

    // ─── Constants ───────────────────────────────────────────────────────
    private static final String ERROR_NULL_INPUT = 'Claim Number cannot be null or empty.';
    private static final String ERROR_INVALID_CLAIM = 'Claim record not found for Claim Number: ';
    private static final String ERROR_INVALID_ASSET = 'Asset record not found for Id: ';
    private static final String ERROR_NO_ASSET = 'Claim has no associated Asset: ';

    // ─── Invocable Method ────────────────────────────────────────────────

    /**
     * Invocable method to retrieve claim history summaries by Claim Number.
     * Identifies the Asset from the Claim and returns all claim history for that Asset.
     * Callable from Flows, Process Builder, and Agentforce.
     * @param requests List of Request inputs containing claim numbers
     * @return List of Response outputs with claim history data for the asset
     */
    @InvocableMethod(
        label='Get Asset Claim History from Claim'
        description='Retrieves asset claim history by providing a Claim Number - identifies asset and returns all related claims'
        category='Asset Management'
    )
    public static List<Response> getClaimHistory(List<Request> requests) {
        List<Response> responses = new List<Response>();

        // Collect all claim numbers upfront for bulkified query
        Set<String> allClaimNumbers = new Set<String>();
        for (Request req : requests) {
            if (String.isNotBlank(req.claimNumber)) {
                allClaimNumbers.add(req.claimNumber);
            }
        }

        // Query claims through ClaimItems to get their asset Ids
        Map<String, Id> claimNumberToAssetMap;
        Map<String, Claim> inputClaimMap;
        try {
            // First, query claims to get basic claim info by Claim_Number__c
            Map<String, Claim> claimMap = new Map<String, Claim>();
            for (Claim c : [
                SELECT Id, Name, Claim_Number__c
                FROM Claim
                WHERE Claim_Number__c IN :allClaimNumbers
                
            ]) {
                claimMap.put(c.Claim_Number__c, c);
            }

            // Get Claim Ids for ClaimItem query
            Set<Id> claimIds = new Set<Id>();
            for (Claim c : claimMap.values()) {
                claimIds.add(c.Id);
            }

            // Query ClaimItems to get the Asset associations
            List<ClaimItem> claimItems = [
                SELECT Id, ClaimId, AssetId, Claim.Claim_Number__c
                FROM ClaimItem
                WHERE ClaimId IN :claimIds
                AND AssetId != null
                
            ];

            claimNumberToAssetMap = new Map<String, Id>();
            inputClaimMap = claimMap;
            Set<Id> assetIds = new Set<Id>();
            
            // Map claim numbers to their assets through ClaimItems
            for (ClaimItem claimItem : claimItems) {
                if (claimItem.AssetId != null && claimItem.Claim.Claim_Number__c != null) {
                    claimNumberToAssetMap.put(claimItem.Claim.Claim_Number__c, claimItem.AssetId);
                    assetIds.add(claimItem.AssetId);
                }
            }

            // Get claim summaries for all identified assets
            List<ClaimHistorySummary> summaries = getClaimHistorySummaries(assetIds);
            Map<Id, ClaimHistorySummary> summaryByAssetMap = new Map<Id, ClaimHistorySummary>();
            for (ClaimHistorySummary summary : summaries) {
                summaryByAssetMap.put(summary.assetId, summary);
            }

            // Process each request
            for (Request req : requests) {
                responses.add(processRequestFromClaim(req, claimNumberToAssetMap, inputClaimMap, summaryByAssetMap));
            }

        } catch (Exception e) {
            // If bulk query fails, return errors for all requests
            for (Request req : requests) {
                Response res = new Response();
                res.isSuccess = false;
                res.errorMessage = e.getMessage();
                res.errorType = e.getTypeName();
                responses.add(res);
            }
        }

        return responses;
    }

    // ─── Public API ──────────────────────────────────────────────────────

    /**
     * Retrieves claim history summary for multiple assets.
     * @param assetIds Set of Asset Ids to retrieve claim history for
     * @return List of ClaimHistorySummary wrapper objects containing aggregated claim data
     * @throws AssetClaimHistoryServiceException if retrieval fails
     * @example
     * Set<Id> assetIds = new Set<Id>{ '02ixx000000001AAA' };
     * List<AssetClaimHistoryService.ClaimHistorySummary> summaries = 
     *     AssetClaimHistoryService.getClaimHistorySummaries(assetIds);
     */
    public static List<ClaimHistorySummary> getClaimHistorySummaries(Set<Id> assetIds) {
        if (assetIds == null || assetIds.isEmpty()) {
            throw new AssetClaimHistoryServiceException(ERROR_NULL_INPUT);
        }

        // Validate assets exist
        Map<Id, Asset> assetMap = new Map<Id, Asset>(
            [SELECT Id, Name FROM Asset WHERE Id IN :assetIds ]
        );

        // Query claim history with aggregations
        Map<Id, List<Claim>> claimsByAsset = queryClaimsByAsset(assetIds);

        // Build summaries
        List<ClaimHistorySummary> summaries = new List<ClaimHistorySummary>();
        for (Id assetId : assetIds) {
            Asset asset = assetMap.get(assetId);
            if (asset == null) {
                throw new AssetClaimHistoryServiceException(ERROR_INVALID_ASSET + assetId);
            }

            List<Claim> claims = claimsByAsset.get(assetId);
            summaries.add(buildClaimSummary(asset, claims));
        }

        return summaries;
    }

    /**
     * Retrieves detailed claim history for a single asset.
     * @param assetId The Asset Id to retrieve claim history for
     * @return ClaimHistorySummary wrapper containing aggregated claim data and detailed claims
     * @throws AssetClaimHistoryServiceException if retrieval fails
     * @example
     * Id assetId = '02ixx000000001AAA';
     * AssetClaimHistoryService.ClaimHistorySummary summary = 
     *     AssetClaimHistoryService.getClaimHistorySummary(assetId);
     */
    public static ClaimHistorySummary getClaimHistorySummary(Id assetId) {
        if (assetId == null) {
            throw new AssetClaimHistoryServiceException(ERROR_NULL_INPUT);
        }

        List<ClaimHistorySummary> summaries = getClaimHistorySummaries(new Set<Id>{ assetId });
        return summaries.isEmpty() ? null : summaries[0];
    }

    // ─── Private Helpers ─────────────────────────────────────────────────

    /**
     * Queries claims grouped by asset with all necessary fields.
     * Uses ClaimItem relationship to find claims associated with assets.
     * @param assetIds Set of Asset Ids to query claims for
     * @return Map of Asset Id to List of Claim records
     */
    private static Map<Id, List<Claim>> queryClaimsByAsset(Set<Id> assetIds) {
        // Query ClaimItems to get Claim Ids for the given Assets
        List<ClaimItem> claimItems = [
            SELECT Id, ClaimId, AssetId
            FROM ClaimItem
            WHERE AssetId IN :assetIds
            
        ];

        // Build map of Asset Id to Set of Claim Ids
        Map<Id, Set<Id>> assetToClaimIdsMap = new Map<Id, Set<Id>>();
        Set<Id> allClaimIds = new Set<Id>();
        
        for (ClaimItem claimItem : claimItems) {
            if (!assetToClaimIdsMap.containsKey(claimItem.AssetId)) {
                assetToClaimIdsMap.put(claimItem.AssetId, new Set<Id>());
            }
            assetToClaimIdsMap.get(claimItem.AssetId).add(claimItem.ClaimId);
            allClaimIds.add(claimItem.ClaimId);
        }

        // Query all claims
        Map<Id, Claim> claimMap = new Map<Id, Claim>([
            SELECT Id, Name, Status, ClaimType, CreatedDate, 
                   ActualAmount
            FROM Claim
            WHERE Id IN :allClaimIds
            
            ORDER BY CreatedDate DESC
        ]);

        // Group claims by Asset Id
        Map<Id, List<Claim>> claimsByAsset = new Map<Id, List<Claim>>();
        for (Id assetId : assetToClaimIdsMap.keySet()) {
            List<Claim> assetClaims = new List<Claim>();
            for (Id claimId : assetToClaimIdsMap.get(assetId)) {
                Claim claim = claimMap.get(claimId);
                if (claim != null) {
                    assetClaims.add(claim);
                }
            }
            claimsByAsset.put(assetId, assetClaims);
        }

        return claimsByAsset;
    }

    /**
     * Builds a ClaimHistorySummary from an asset and its claims.
     * @param asset The Asset record
     * @param claims List of Claim records for the asset (can be null or empty)
     * @return ClaimHistorySummary wrapper with aggregated data
     */
    private static ClaimHistorySummary buildClaimSummary(Asset asset, List<Claim> claims) {
        ClaimHistorySummary summary = new ClaimHistorySummary();
        summary.assetId = asset.Id;
        summary.assetName = asset.Name;
        summary.claims = claims ?? new List<Claim>();

        // Calculate aggregations
        summary.totalClaimCount = summary.claims.size();
        summary.statusCounts = new Map<String, Integer>();
        summary.typeCounts = new Map<String, Integer>();
        
        Decimal totalAmount = 0;
        DateTime mostRecentClaimDate = null;
        DateTime oldestClaimDate = null;

        for (Claim claim : summary.claims) {
            // Count by status
            String status = claim.Status ?? 'Unknown';
            Integer statusCount = summary.statusCounts.get(status) ?? 0;
            summary.statusCounts.put(status, statusCount + 1);

            // Count by type
            String type = claim.ClaimType ?? 'Unknown';
            Integer typeCount = summary.typeCounts.get(type) ?? 0;
            summary.typeCounts.put(type, typeCount + 1);

            // Track amounts
            if (claim.ActualAmount != null) {
                totalAmount += claim.ActualAmount;
            }

            // Track dates for recency
            if (claim.CreatedDate != null) {
                if (mostRecentClaimDate == null || claim.CreatedDate > mostRecentClaimDate) {
                    mostRecentClaimDate = claim.CreatedDate;
                }
                if (oldestClaimDate == null || claim.CreatedDate < oldestClaimDate) {
                    oldestClaimDate = claim.CreatedDate;
                }
            }
        }

        summary.totalClaimAmount = totalAmount;
        summary.mostRecentClaimDate = mostRecentClaimDate;
        summary.oldestClaimDate = oldestClaimDate;
        summary.hasActiveClaims = summary.statusCounts.containsKey('Open') || 
                                   summary.statusCounts.containsKey('In Progress');

        return summary;
    }

    // ─── Private Helpers for Invocable ───────────────────────────────────

    /**
     * Processes a single invocable request from a Claim Number and returns a response.
     * Errors are captured in the response, not thrown.
     * @param req The input request containing claim number
     * @param claimNumberToAssetMap Map of claim number to asset Id
     * @param inputClaimMap Map of input claim numbers to Claim records
     * @param summaryMap Pre-queried claim summaries keyed by asset Id
     * @return A Response with success/error information and claim data
     */
    private static Response processRequestFromClaim(
        Request req, 
        Map<String, Id> claimNumberToAssetMap,
        Map<String, Claim> inputClaimMap,
        Map<Id, ClaimHistorySummary> summaryMap
    ) {
        Response res = new Response();

        try {
            if (String.isBlank(req.claimNumber)) {
                res.isSuccess = false;
                res.errorMessage = 'Claim Number is required';
                res.errorType = 'REQUIRED_FIELD_MISSING';
                return res;
            }

            // Check if claim exists
            Claim inputClaim = inputClaimMap.get(req.claimNumber);
            if (inputClaim == null) {
                res.isSuccess = false;
                res.errorMessage = ERROR_INVALID_CLAIM + req.claimNumber;
                res.errorType = 'NOT_FOUND';
                return res;
            }

            // Get the asset Id for this claim
            Id assetId = claimNumberToAssetMap.get(req.claimNumber);
            if (assetId == null) {
                res.isSuccess = false;
                res.errorMessage = ERROR_NO_ASSET + req.claimNumber;
                res.errorType = 'NO_ASSET_ASSOCIATION';
                return res;
            }

            // Get the claim history summary for the asset
            ClaimHistorySummary summary = summaryMap.get(assetId);
            if (summary == null) {
                res.isSuccess = false;
                res.errorMessage = 'Asset claim history not available for asset Id: ' + assetId;
                res.errorType = 'NOT_FOUND';
                return res;
            }

            // Populate response with claim data
            res.isSuccess = true;
            res.claimId = inputClaim.Id;
            res.claimNumber = inputClaim.Claim_Number__c;
            res.assetId = summary.assetId;
            res.assetName = summary.assetName;
            res.totalClaimCount = summary.totalClaimCount;
            res.totalClaimAmount = summary.totalClaimAmount;
            res.mostRecentClaimDate = summary.mostRecentClaimDate;
            res.oldestClaimDate = summary.oldestClaimDate;
            res.hasActiveClaims = summary.hasActiveClaims;
            res.openClaimCount = summary.statusCounts.get('Open') ?? 0;
            res.closedClaimCount = summary.statusCounts.get('Closed') ?? 0;
            res.inProgressClaimCount = summary.statusCounts.get('In Progress') ?? 0;

        } catch (Exception e) {
            res.isSuccess = false;
            res.errorMessage = e.getMessage();
            res.errorType = e.getTypeName();
        }

        return res;
    }

    // ─── Request / Response DTOs ─────────────────────────────────────────

    /**
     * Input parameters from the calling Flow or Agentforce action.
     */
    public class Request {
        @InvocableVariable(label='Claim Number' description='The Claim Number (Claim_Number__c) of the Claim to retrieve asset claim history for' required=true)
        public String claimNumber;
    }

    /**
     * Output results returned to the calling Flow or Agentforce action.
     */
    public class Response {
        @InvocableVariable(label='Success' description='Whether the action succeeded')
        public Boolean isSuccess;

        @InvocableVariable(label='Error Message' description='Error details if the action failed')
        public String errorMessage;

        @InvocableVariable(label='Error Type' description='Exception type name if the action failed')
        public String errorType;

        @InvocableVariable(label='Input Claim Id' description='The Claim Id provided as input')
        public Id claimId;

        @InvocableVariable(label='Input Claim Number' description='The Claim Number (Claim_Number__c) of the input claim')
        public String claimNumber;

        @InvocableVariable(label='Asset Id' description='The Asset Id associated with the claim')
        public Id assetId;

        @InvocableVariable(label='Asset Name' description='The Asset Name')
        public String assetName;

        @InvocableVariable(label='Total Claim Count' description='Total number of claims for this asset')
        public Integer totalClaimCount;

        @InvocableVariable(label='Total Claim Amount' description='Total dollar amount of all claims')
        public Decimal totalClaimAmount;

        @InvocableVariable(label='Most Recent Claim Date' description='Date of the most recent claim')
        public DateTime mostRecentClaimDate;

        @InvocableVariable(label='Oldest Claim Date' description='Date of the oldest claim')
        public DateTime oldestClaimDate;

        @InvocableVariable(label='Has Active Claims' description='Whether there are any open or in-progress claims')
        public Boolean hasActiveClaims;

        @InvocableVariable(label='Open Claim Count' description='Number of claims with Open status')
        public Integer openClaimCount;

        @InvocableVariable(label='Closed Claim Count' description='Number of claims with Closed status')
        public Integer closedClaimCount;

        @InvocableVariable(label='In Progress Claim Count' description='Number of claims with In Progress status')
        public Integer inProgressClaimCount;
    }

    // ─── Wrapper Classes ─────────────────────────────────────────────────

    /**
     * Wrapper class containing claim history summary information for an asset.
     */
    public class ClaimHistorySummary {
        @AuraEnabled public Id assetId { get; set; }
        @AuraEnabled public String assetName { get; set; }
        @AuraEnabled public Integer totalClaimCount { get; set; }
        @AuraEnabled public Decimal totalClaimAmount { get; set; }
        @AuraEnabled public DateTime mostRecentClaimDate { get; set; }
        @AuraEnabled public DateTime oldestClaimDate { get; set; }
        @AuraEnabled public Boolean hasActiveClaims { get; set; }
        @AuraEnabled public Map<String, Integer> statusCounts { get; set; }
        @AuraEnabled public Map<String, Integer> typeCounts { get; set; }
        @AuraEnabled public List<Claim> claims { get; set; }

        public ClaimHistorySummary() {
            this.totalClaimCount = 0;
            this.totalClaimAmount = 0;
            this.hasActiveClaims = false;
            this.statusCounts = new Map<String, Integer>();
            this.typeCounts = new Map<String, Integer>();
            this.claims = new List<Claim>();
        }
    }

    // ─── Exception ───────────────────────────────────────────────────────

    /**
     * Custom exception for AssetClaimHistoryService errors.
     */
    public class AssetClaimHistoryServiceException extends Exception {}
}