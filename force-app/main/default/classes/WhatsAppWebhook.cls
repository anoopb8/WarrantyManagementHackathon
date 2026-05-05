@RestResource(urlMapping='/whatsapp/*')
global without sharing class WhatsAppWebhook {
    
    @HttpPost
    global static void handleMessage() {
        
        RestRequest req = RestContext.request;
        
        String userMessage = '';
        
        // ✅ FIX: Read parameters instead of raw body
        if(req.params.containsKey('Body')) {
            userMessage = req.params.get('Body');
        }
        
        System.debug('User Message: ' + userMessage);
        
        String responseMessage = processWithAgent(userMessage);
        // ADDED BY KARINA ON 20TH LINE ONLY
        RestContext.response.statusCode = 200;
        
        RestContext.response.addHeader('Content-Type','text/xml');
        RestContext.response.responseBody = Blob.valueOf(
            '<Response><Message>' + responseMessage + '</Message></Response>'
        );
    }
    
    /* private static String processWithAgent(String input) {

if(String.isBlank(input)) {
return 'I did not receive your message. Please try again.';
}

if(input.toLowerCase().contains('warranty')) {
return 'Sure, I can help you create a warranty claim. What is the product name?';
}

return 'Hello! How can I assist you today?';
}*/
    private static String processWithAgent(String input) {
        
        try {
            
            Map<String, Object> inputs = new Map<String, Object>();
            inputs.put('userMessage', input);
            
            System.debug('FLOW STARTING');
            
            Flow.Interview.WhatsApp_Agent_Flow flow =
                new Flow.Interview.WhatsApp_Agent_Flow(inputs);
            
            flow.start();
            
            System.debug('FLOW COMPLETED');
            
            //String response = (String) flow.getVariableValue('agentResponse');
            //ADDED BY KARINA STARTED ON 57TH LINE ENDED ON 80TH LINE
            Object rawResponse = flow.getVariableValue('agentResponse');
            if(rawResponse == null){
                return '⚠️ Agent returned no response';
               
            }
            
// Convert object into Map to read message
Map<String, Object> responseMap = (Map<String, Object>) rawResponse;

// Extract the actual message text
if (responseMap.containsKey('value')) {
    Map<String, Object> valueMap =
        (Map<String, Object>) responseMap.get('value');

    if (valueMap.containsKey('message')) {
        return String.valueOf(valueMap.get('message'));
    }
}

// Fallback if structure changes
return '⚠️ Unable to parse agent response';

// ✅ NEW CODE ADDED – END

                
                
                
         /*   System.debug('DEBUG RESPONSE: ' + response);
            
            if(String.isBlank(response)) {
                return '⚠️ Flow returned empty';
            }
            
            return response;
*/
            
        } catch (Exception e) {
            System.debug('ERROR: ' + e.getMessage());
            return '❌ Flow failed: ' + e.getMessage();
        }
    }
}