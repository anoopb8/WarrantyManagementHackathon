public class WarrantyAgentService {

    public static String processMessage(String message, String phone) {

        // Simple intent detection (can replace with AI later)
        if(message.toLowerCase().contains('claim')) {

            Warranty_Claim__c claim = new Warranty_Claim__c();
            claim.Customer_Phone__c = phone;
            claim.Issue_Description__c = message;
            claim.Status__c = 'New';

            insert claim;

            return '✅ Your warranty claim has been created. Our team will contact you.';
        }

        return 'Hello! Type "claim" to create a warranty request.';
    }
}