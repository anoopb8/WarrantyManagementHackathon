/**
 * ClaimEligibilityEvaluator
 * 
 * Validates claim eligibility by checking:
 * 1. Warranty expiry (AssetWarranty.EndDate >= TODAY())
 * 2. Charge type code validation with cascading logic:
 *    - First check CodeSet at ClaimCoverage (FaultCodeId)
 *    - If null, check ChargeTypeCodeId at ClaimCoveragePaymentDetail level
 *    - Validate CodeSet's Effective Date (StartDate <= TODAY() AND EndDate >= TODAY())
 * 
 * Query Path for Warranty:
 * Claim → ClaimItem → ClaimCoverage → AssetWarranty → Asset
 * 
 * Query Path for Charge Codes (Cascading):
 * Claim → ClaimItem → ClaimCoverage → FaultCodeId (CodeSet)
 *   OR
 * Claim → ClaimItem → ClaimCoverage → ClaimCoveragePaymentDetail → ChargeTypeCodeId (CodeSet)
 */
public without sharing class ClaimEligibilityEvaluator {
    
    @InvocableMethod(label='Evaluate Claim Eligibility' description='Validates warranty status and charge type codes for a claim')
    public static List<Result> evaluateEligibility(List<Request> requests) {
        List<Result> results = new List<Result>();
        
        for (Request req : requests) {
            Result result = new Result();
            result.validationMessage = '';
            List<String> messages = new List<String>();
            
            try {
                // Step 1: Validate warranty
                result.warrantyValid = validateWarranty(req.claimNumber, messages);
                
                // Step 2: Validate charge type codes
                result.chargeCodesValid = validateChargeTypeCodes(req.claimNumber, messages);
                
                // Overall eligibility
                result.isEligible = result.warrantyValid && result.chargeCodesValid;
                
                // Set result status based on eligibility
                if (!result.warrantyValid || !result.chargeCodesValid || !result.isEligible) {
                    result.resultStatus = 'Manual Review Needed';
                } else {
                    result.resultStatus = 'Approved';
                }
                
                // Compile validation messages
                result.validationMessage = String.join(messages, '\n');
                
            } catch (Exception e) {
                result.isEligible = false;
                result.warrantyValid = false;
                result.chargeCodesValid = false;
                result.validationMessage = 'Error during eligibility evaluation: ' + e.getMessage();
            }
            
            results.add(result);
        }
        
        return results;
    }
    
    /**
     * Validates warranty by checking AssetWarranty.EndDate >= TODAY()
     * Query path: Claim → ClaimItem → ClaimCoverage → AssetWarranty
     */
    private static Boolean validateWarranty(String claimNumber, List<String> messages) {
        // Query for AssetWarranty through the relationship chain using Claim_Number__c
        List<Claim> claims = [
            SELECT Id, 
                (SELECT Id, 
                    (SELECT Id, AssetWarrantyId, AssetWarranty.EndDate, AssetWarranty.AssetId
                     FROM ClaimCoverages
                     WHERE AssetWarrantyId != null
                     LIMIT 1)
                 FROM ClaimItems
                 LIMIT 1)
            FROM Claim
            WHERE Claim_Number__c = :claimNumber
            LIMIT 1
        ];
        
        if (claims.isEmpty() || claims[0].ClaimItems == null || claims[0].ClaimItems.isEmpty()) {
            messages.add('❌ Warranty: No claim items found');
            return false;
        }
        
        List<ClaimItem> claimItems = claims[0].ClaimItems;
        if (claimItems[0].ClaimCoverages == null || claimItems[0].ClaimCoverages.isEmpty()) {
            messages.add('❌ Warranty: No claim coverage found');
            return false;
        }
        
        ClaimCoverage coverage = claimItems[0].ClaimCoverages[0];
        if (coverage.AssetWarrantyId == null) {
            messages.add('❌ Warranty: No asset warranty associated');
            return false;
        }
        
        Date warrantyEndDate = coverage.AssetWarranty.EndDate;
        Date today = Date.today();
        
        if (warrantyEndDate >= today) {
            messages.add('✓ Warranty: Valid until ' + warrantyEndDate.format());
            return true;
        } else {
            messages.add('❌ Warranty: Expired on ' + warrantyEndDate.format());
            return false;
        }
    }
    
    /**
     * Validates charge type codes with cascading logic:
     * 1. Check CodeSet at ClaimCoverage level (FaultCodeId)
     * 2. If null, check ChargeTypeCodeId at ClaimCoveragePaymentDetail level
     * 3. Validate CodeSet's Effective Date at whichever level it's found
     */
    private static Boolean validateChargeTypeCodes(String claimNumber, List<String> messages) {
        // Query ClaimCoverages with their ClaimCoveragePaymentDetails
        List<Claim> claims = [
            SELECT Id,
                (SELECT Id,
                    (SELECT Id, FaultCodeId,
                        (SELECT Id, ChargeTypeCodeId 
                         FROM ClaimCoveragePaymentDetails)
                     FROM ClaimCoverages)
                 FROM ClaimItems)
            FROM Claim
            WHERE Claim_Number__c = :claimNumber
            LIMIT 1
        ];
        
        if (claims.isEmpty() || claims[0].ClaimItems == null || claims[0].ClaimItems.isEmpty()) {
            messages.add('❌ Charge Codes: No claim items found');
            return false;
        }
        
        // Collect all ClaimCoverages
        List<ClaimCoverage> allCoverages = new List<ClaimCoverage>();
        for (ClaimItem ci : claims[0].ClaimItems) {
            if (ci.ClaimCoverages != null) {
                allCoverages.addAll(ci.ClaimCoverages);
            }
        }
        
        if (allCoverages.isEmpty()) {
            messages.add('⚠ Charge Codes: No claim coverages found to validate');
            return false;
        }
        
        // Collect all CodeSet IDs for bulk query
        Set<Id> codeSetIds = new Set<Id>();
        
        for (ClaimCoverage cov : allCoverages) {
            // Check ClaimCoverage level first
            if (cov.FaultCodeId != null) {
                codeSetIds.add(cov.FaultCodeId);
            } else {
                // If null at ClaimCoverage, check ClaimCoveragePaymentDetail
                if (cov.ClaimCoveragePaymentDetails != null) {
                    for (ClaimCoveragePaymentDetail detail : cov.ClaimCoveragePaymentDetails) {
                        if (detail.ChargeTypeCodeId != null) {
                            codeSetIds.add(detail.ChargeTypeCodeId);
                        }
                    }
                }
            }
        }
        
        if (codeSetIds.isEmpty()) {
            messages.add('❌ Charge Codes: No CodeSet found at ClaimCoverage or ClaimCoveragePaymentDetail level');
            return false;
        }
        
        // Query all CodeSets with Effective Date validation
        Map<Id, CodeSet> codeSetMap = new Map<Id, CodeSet>([
            SELECT Id, Name, StartDate, EndDate
            FROM CodeSet
            WHERE Id IN :codeSetIds
        ]);
        
        Boolean allValid = true;
        Integer validCount = 0;
        Integer invalidCount = 0;
        Date today = Date.today();
        
        // Validate each ClaimCoverage
        for (ClaimCoverage cov : allCoverages) {
            Id codeSetId = null;
            String codeSetLevel = '';
            
            // Check ClaimCoverage level first
            if (cov.FaultCodeId != null) {
                codeSetId = cov.FaultCodeId;
                codeSetLevel = 'ClaimCoverage.FaultCodeId';
            } else {
                // Fall back to ClaimCoveragePaymentDetail level
                if (cov.ClaimCoveragePaymentDetails != null && !cov.ClaimCoveragePaymentDetails.isEmpty()) {
                    for (ClaimCoveragePaymentDetail detail : cov.ClaimCoveragePaymentDetails) {
                        if (detail.ChargeTypeCodeId != null) {
                            codeSetId = detail.ChargeTypeCodeId;
                            codeSetLevel = 'ClaimCoveragePaymentDetail.ChargeTypeCodeId';
                            break; // Use first valid CodeSet found
                        }
                    }
                }
            }
            
            // Validate CodeSet if found
            if (codeSetId != null) {
                if (!codeSetMap.containsKey(codeSetId)) {
                    messages.add('❌ Charge Code: ClaimCoverage ' + cov.Id + ' - CodeSet ' + codeSetId + ' not found');
                    invalidCount++;
                    allValid = false;
                    continue;
                }
                
                CodeSet codeSet = codeSetMap.get(codeSetId);
                
                // Validate Effective Date: StartDate <= TODAY AND EndDate >= TODAY
                Boolean isEffective = (codeSet.StartDate == null || codeSet.StartDate <= today) &&
                                     (codeSet.EndDate == null || codeSet.EndDate >= today);
                
                if (isEffective) {
                    messages.add('✓ Charge Code: ClaimCoverage ' + cov.Id + ' - CodeSet "' + codeSet.Name + 
                               '" (' + codeSetLevel + ') is valid and effective');
                    validCount++;
                } else {
                    String effectiveMsg = codeSet.StartDate != null ? 
                        'Effective: ' + codeSet.StartDate.format() : 'No effective date';
                    String expirationMsg = codeSet.EndDate != null ? 
                        'Expires: ' + codeSet.EndDate.format() : 'No expiration date';
                    messages.add('❌ Charge Code: ClaimCoverage ' + cov.Id + ' - CodeSet "' + codeSet.Name + 
                               '" (' + codeSetLevel + ') is NOT effective. ' + effectiveMsg + ', ' + expirationMsg);
                    invalidCount++;
                    allValid = false;
                }
            } else {
                messages.add('❌ Charge Code: ClaimCoverage ' + cov.Id + 
                           ' - No CodeSet found at ClaimCoverage or ClaimCoveragePaymentDetail level');
                invalidCount++;
                allValid = false;
            }
        }
        
        if (allValid) {
            messages.add('✓ Charge Codes: All ' + validCount + ' claim coverages validated with effective CodeSets');
        } else {
            messages.add('❌ Charge Codes: ' + invalidCount + ' of ' + allCoverages.size() + 
                       ' claim coverages failed validation');
        }
        
        return allValid;
    }
    
    // Request wrapper class
    public class Request {
        @InvocableVariable(required=true label='Claim Number' description='The Claim_Number__c of the Claim record to evaluate')
        public String claimNumber;
    }
    
    // Result wrapper class
    public class Result {
        @InvocableVariable(label='Is Eligible' description='Overall eligibility status')
        public Boolean isEligible;
        
        @InvocableVariable(label='Warranty Valid' description='Whether the warranty is still active')
        public Boolean warrantyValid;
        
        @InvocableVariable(label='Charge Codes Valid' description='Whether all charge type codes are valid')
        public Boolean chargeCodesValid;
        
        @InvocableVariable(label='Validation Message' description='Detailed validation messages')
        public String validationMessage;
        
        @InvocableVariable(label='Result Status' description='Manual Review Needed or Approved based on eligibility')
        public String resultStatus;
    }
}