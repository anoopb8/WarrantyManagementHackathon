public class ClaimItemInvocable {


    /**
     * Wrapper class for Flow input
     */
    public class ClaimItemRequest {
        @InvocableVariable(required=true)
        public Id claimId;
        
        @InvocableVariable(required=true)
        public String claimNumber;

        @InvocableVariable(required=true)
        public String accountId;

        @InvocableVariable
        public String assetId;

        @InvocableVariable
        public String vehicleId;

        @InvocableVariable
        public String Description;

        @InvocableVariable
        public String Category;
    }

    /**
     * Wrapper class for Flow output
     */
    public class ClaimItemResponse {
        @InvocableVariable
        public Boolean success;

        @InvocableVariable
        public String message;
        
        @InvocableVariable
        public String claimItemId;
    }

    /**
     * Invocable method called from Flow
     */
    @InvocableMethod(
        label='Create Claim Items'
        description='Creates Claim Item records for Warranty Claims'
    )
    public static List<ClaimItemResponse> createClaimItems(
        List<ClaimItemRequest> requests
    ) {
        List<ClaimItemResponse> responses = new List<ClaimItemResponse>();
        List<ClaimItem> itemsToInsert = new List<ClaimItem>();

        for (ClaimItemRequest req : requests) {
            ClaimItemResponse response = new ClaimItemResponse();

            try {
                ClaimItem item = new ClaimItem();
                item.Name = req.claimNumber;
                item.ClaimId = req.claimId;
                item.AssetId = req.assetId;
                item.Category = 'Claim Asset';
                item.Description = req.Description;
				item.FaultDate = date.today().addDays(-15);
                itemsToInsert.add(item);
				response.success = true;
            	response.message = 'Prepared successfully';
               
            } catch (Exception e) {
                response.success = false;
                response.message = e.getMessage();
            }

            responses.add(response);
            
        }

        if (!itemsToInsert.isEmpty()) {
            try {
                insert itemsToInsert;                
               
			for (Integer i = 0; i < itemsToInsert.size(); i++) {
                    responses[i].claimItemId = itemsToInsert[i].Id;
                }


            } catch (DmlException dmlEx) {
                for (ClaimItemResponse resp : responses) {
                    resp.success = false;
                    resp.message = dmlEx.getMessage();
                }
            }
        }

        return responses;
    }
}