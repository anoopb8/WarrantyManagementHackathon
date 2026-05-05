/**
 * ClaimConfidenceCalculator
 * 
 * Calculates a confidence score (0-100) for a claim based on:
 * 1. Historical claims for the same Asset in the last 2 months
 * 2. Recent claims (last 1 month) with Status 'Settled' or 'In Progress'
 * 
 * Scoring Algorithm:
 * - Score 90+ if valid claim with no recent claims
 * - Score 50 if any claim in last 1 month with Status 'Settled' or 'In Progress'
 * - Score 80-89 if valid claim with only old claims (>1 month ago)
 * 
 * Query Path:
 * Claim → ClaimItem → ClaimCoverage → AssetWarranty → Asset
 * Then query all Claims for the same Asset within date ranges
 */
public with sharing class ClaimConfidenceCalculator {
    
    @InvocableMethod(label='Calculate Claim Confidence Score' description='Calculates confidence score based on historical claim patterns')
    public static List<Result> calculateConfidence(List<Request> requests) {
        List<Result> results = new List<Result>();
        
        for (Request req : requests) {
            Result result = new Result();
            result.confidenceScore = 0;
            result.requiresReview = true;
            result.scoringDetails = '';
            result.historicalClaimCount = 0;
            List<String> details = new List<String>();
            
            try {
                // Step 1: Get the Asset ID from the claim
                Id assetId = getAssetIdForClaim(req.claimId);
                
                if (assetId == null) {
                    result.scoringDetails = 'Cannot calculate score: No asset associated with claim';
                    result.requiresReview = true;
                    results.add(result);
                    continue;
                }
                
                details.add('Asset ID: ' + assetId);
                
                // Step 2: Query historical claims for the asset (last 2 months)
                Date twoMonthsAgo = Date.today().addMonths(-2);
                Date oneMonthAgo = Date.today().addMonths(-1);
                
                // Query historical claims for the same asset using joins through ClaimItem -> ClaimCoverage -> AssetWarranty
                // Resolve asset warranty -> claim coverage -> claim items -> claims using separate queries
                List<AssetWarranty> aws = [SELECT Id FROM AssetWarranty WHERE AssetId = :assetId];
                Set<Id> awIds = new Set<Id>();
                for (AssetWarranty a: aws) awIds.add(a.Id);
                List<ClaimCoverage> covs = awIds.isEmpty() ? new List<ClaimCoverage>() : [SELECT ClaimItemId FROM ClaimCoverage WHERE AssetWarrantyId IN :awIds];
                Set<Id> claimItemIds = new Set<Id>();
                for (ClaimCoverage c: covs) if (c.ClaimItemId != null) claimItemIds.add(c.ClaimItemId);
                List<ClaimItem> items = claimItemIds.isEmpty() ? new List<ClaimItem>() : [SELECT ClaimId FROM ClaimItem WHERE Id IN :claimItemIds];
                Set<Id> claimIds = new Set<Id>();
                for (ClaimItem ci: items) if (ci.ClaimId != null) claimIds.add(ci.ClaimId);
                List<Claim> historicalClaims = claimIds.isEmpty() ? new List<Claim>() : [SELECT Id, Status, CreatedDate FROM Claim WHERE Id IN :claimIds AND CreatedDate >= :twoMonthsAgo AND Id != :req.claimId ORDER BY CreatedDate DESC];
                
                result.historicalClaimCount = historicalClaims.size();
                details.add('Historical claims (last 2 months): ' + result.historicalClaimCount);
                
                // Step 3: Count recent claims with problematic status
                Integer recentProblematicClaims = 0;
                Integer oldClaimsCount = 0;
                
                for (Claim claim : historicalClaims) {
                    if (claim.CreatedDate >= oneMonthAgo) {
                        // Recent claim (last 1 month)
                        if (claim.Status == 'Settled' || claim.Status == 'In Progress') {
                            recentProblematicClaims++;
                            details.add('⚠ Recent claim (' + claim.CreatedDate.format() + '): Status = ' + claim.Status);
                        }
                    } else {
                        // Old claim (1-2 months ago)
                        oldClaimsCount++;
                    }
                }
                
                // Step 4: Calculate score based on algorithm
                if (recentProblematicClaims > 0) {
                    // Score 50 if any recent problematic claims
                    result.confidenceScore = 50;
                    details.add('Score: 50 (Recent problematic claims detected)');
                    result.requiresReview = true;
                } else if (result.historicalClaimCount == 0) {
                    // Score 95 if no historical claims at all
                    result.confidenceScore = 95;
                    details.add('Score: 95 (No historical claims, clean record)');
                    result.requiresReview = false;
                } else if (oldClaimsCount > 0) {
                    // Score 80-89 if only old claims exist
                    // Use a sliding scale: 89 for 1 old claim, down to 80 for 10+ old claims
                    Integer baseScore = 89;
                    Integer penalty = Math.min(oldClaimsCount - 1, 9);
                    result.confidenceScore = baseScore - penalty;
                    details.add('Score: ' + result.confidenceScore + ' (Old claims only, no recent issues)');
                    result.requiresReview = result.confidenceScore < 80;
                } else {
                    // Recent claims exist but none are problematic
                    result.confidenceScore = 90;
                    details.add('Score: 90 (Recent claims with acceptable status)');
                    result.requiresReview = false;
                }
                
                // Final review threshold
                if (result.confidenceScore < 80) {
                    result.requiresReview = true;
                    details.add('⚠ Manual review required (score < 80)');
                } else {
                    details.add('✓ No manual review needed (score >= 80)');
                }
                
                result.scoringDetails = String.join(details, '\n');
                
            } catch (Exception e) {
                result.confidenceScore = 0;
                result.requiresReview = true;
                result.scoringDetails = 'Error calculating confidence: ' + e.getMessage();
                result.historicalClaimCount = 0;
            }
            
            results.add(result);
        }
        
        return results;
    }
    
    /**
     * Gets the Asset ID associated with a Claim
     * Query path: Claim → ClaimItem → ClaimCoverage → AssetWarranty → Asset
     */
    private static Id getAssetIdForClaim(String claimId) {
        List<Claim> claims = [
            SELECT Id,
                (SELECT Id,
                    (SELECT Id, AssetWarrantyId, AssetWarranty.AssetId
                     FROM ClaimCoverages
                     WHERE AssetWarrantyId != null
                     LIMIT 1)
                 FROM ClaimItems
                 LIMIT 1)
            FROM Claim
            WHERE Id = :claimId
            LIMIT 1
        ];
        
        if (claims.isEmpty() || claims[0].ClaimItems.isEmpty()) {
            return null;
        }
        
        List<ClaimItem> claimItems = claims[0].ClaimItems;
        if (claimItems[0].ClaimCoverages.isEmpty()) {
            return null;
        }
        
        ClaimCoverage coverage = claimItems[0].ClaimCoverages[0];
        if (coverage.AssetWarrantyId == null || coverage.AssetWarranty.AssetId == null) {
            return null;
        }
        
        return coverage.AssetWarranty.AssetId;
    }
    
    // Request wrapper class
    public class Request {
        @InvocableVariable(required=true label='Claim ID' description='The ID of the Claim record to evaluate')
        public String claimId;
    }
    
    // Result wrapper class
    public class Result {
        @InvocableVariable(label='Confidence Score' description='Calculated confidence score from 0-100')
        public Decimal confidenceScore;
        
        @InvocableVariable(label='Requires Review' description='Whether the claim requires manual review')
        public Boolean requiresReview;
        
        @InvocableVariable(label='Scoring Details' description='Detailed explanation of scoring logic')
        public String scoringDetails;
        
        @InvocableVariable(label='Historical Claim Count' description='Number of historical claims found for the asset')
        public Integer historicalClaimCount;
    }
}