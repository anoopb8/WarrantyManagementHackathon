/**
 * @description Invocable Apex class to retrieve Asset Service History based on Claim Number
 * This service queries from Claim → ClaimItem → Asset → ServiceAppointment
 */
public without sharing class AssetServiceHistoryService {
    
    /**
     * @description Invocable method to get asset service history by claim number
     * @param requests List of request wrappers containing claim numbers
     * @return List of response wrappers containing asset service history records
     */
    @InvocableMethod(
        label='Get Asset Service History by Claim' 
        description='Retrieves service appointment records for assets associated with a claim'
        category='Asset Management'
    )
    public static List<AssetServiceHistoryResponse> getAssetServiceHistory(
        List<AssetServiceHistoryRequest> requests
    ) {
        List<AssetServiceHistoryResponse> responses = new List<AssetServiceHistoryResponse>();
        
        if (requests == null || requests.isEmpty()) {
            return responses;
        }
        
        // Process each request
        for (AssetServiceHistoryRequest request : requests) {
            AssetServiceHistoryResponse response = new AssetServiceHistoryResponse();
            
            if (String.isBlank(request.claimNumber)) {
                response.success = false;
                response.errorMessage = 'Claim Number is required';
                responses.add(response);
                continue;
            }
            
            try {
                // Get asset IDs from claim items
                Set<Id> assetIds = getAssetIdsFromClaim(request.claimNumber);
                
                if (assetIds.isEmpty()) {
                    response.success = true;
                    response.serviceAppointments = new List<ServiceAppointment>();
                    response.message = 'No assets found for the claim';
                } else {
                    // Query service appointments for assets
                    List<ServiceAppointment> serviceAppointments = queryServiceAppointments(assetIds);
                    response.success = true;
                    response.serviceAppointments = serviceAppointments;
                    response.message = 'Successfully retrieved ' + serviceAppointments.size() + ' service appointment(s)';
                }
                
            } catch (Exception e) {
                response.success = false;
                response.errorMessage = 'Error retrieving asset service history: ' + e.getMessage();
            }
            
            responses.add(response);
        }
        
        return responses;
    }
    
    /**
     * @description Gets asset IDs from claim items associated with a claim
     * @param claimNumber The Claim Number (Claim_Number__c) of the claim
     * @return Set of asset IDs
     */
    private static Set<Id> getAssetIdsFromClaim(String claimNumber) {
        Set<Id> assetIds = new Set<Id>();
        
        // First, get the Claim Id from Claim_Number__c
        List<Claim> claims = [
            SELECT Id
            FROM Claim
            WHERE Claim_Number__c = :claimNumber
            
            LIMIT 1
        ];
        
        if (claims.isEmpty()) {
            return assetIds;
        }
        
        Id claimId = claims[0].Id;
        
        // Query claim items and get their associated assets
        List<ClaimItem> claimItems = [
            SELECT Id, AssetId
            FROM ClaimItem
            WHERE ClaimId = :claimId
            AND AssetId != null
            
        ];
        
        for (ClaimItem item : claimItems) {
            if (item.AssetId != null) {
                assetIds.add(item.AssetId);
            }
        }
        
        return assetIds;
    }
    
    /**
     * @description Queries service appointments for given asset IDs
     * @param assetIds Set of asset IDs
     * @return List of ServiceAppointment records
     */
    private static List<ServiceAppointment> queryServiceAppointments(Set<Id> assetIds) {
        return [
            SELECT Id,
                   AppointmentNumber,
                   ParentRecordId,
                   ParentRecordType,
                   Subject,
                   Description,
                   Status,
                   StatusCategory,
                   SchedStartTime,
                   SchedEndTime,
                   ActualStartTime,
                   ActualEndTime,
                   ActualDuration,
                   DurationType,
                   Duration,
                   CreatedDate,
                   CreatedById,
                   CreatedBy.Name,
                   LastModifiedDate,
                   LastModifiedById,
                   LastModifiedBy.Name
            FROM ServiceAppointment
            WHERE ParentRecordId IN :assetIds
            AND ParentRecordType = 'Asset'
            
            ORDER BY ActualStartTime DESC NULLS LAST, SchedStartTime DESC, CreatedDate DESC
        ];
    }
    
    /**
     * @description Input wrapper class for the invocable method
     */
    public class AssetServiceHistoryRequest {
        @InvocableVariable(
            label='Claim Number' 
            description='The Claim Number (Claim_Number__c) of the claim to retrieve asset service history for'
            required=true
        )
        public String claimNumber;
    }
    
    /**
     * @description Output wrapper class for the invocable method
     */
    public class AssetServiceHistoryResponse {
        @InvocableVariable(
            label='Success' 
            description='Indicates whether the operation was successful'
        )
        public Boolean success;
        
        @InvocableVariable(
            label='Service Appointments' 
            description='List of service appointment records for the assets'
        )
        public List<ServiceAppointment> serviceAppointments;
        
        @InvocableVariable(
            label='Message' 
            description='Success or informational message'
        )
        public String message;
        
        @InvocableVariable(
            label='Error Message' 
            description='Error message if the operation failed'
        )
        public String errorMessage;
        
        public AssetServiceHistoryResponse() {
            this.success = false;
            this.serviceAppointments = new List<ServiceAppointment>();
        }
    }
}