public class AgentResponseParser {

    
@InvocableMethod(label='Parse Agent Response')
    public static List<ClaimDecision> parse(List<String> responses) {

        List<ClaimDecision> results = new List<ClaimDecision>();

        for (String raw : responses) {

            // 1. Deserialize Salesforce envelope
            AgentInformMessage envelope =
                (AgentInformMessage) System.JSON.deserialize(
                    raw,
                    AgentInformMessage.class
                );

            // 2. Extract inner JSON (already valid)
            String messageJson = envelope.value.message;
            system.debug('messageJson :' + messageJson );

            // 3. Deserialize decision
            ClaimDecision decision =
                (ClaimDecision) System.JSON.deserialize(
                    messageJson,
                    ClaimDecision.class
                );
            system.debug('decision:' + decision);
            results.add(decision);
        }

        return results;
    }


    // Normalizes pseudo‑JSON into valid JSON
    private static String normalize(String raw) {
        // Remove escaped newlines
        raw = raw.replace('\\n', '').replace('\n', '');

        // Quote keys
        raw = raw.replaceAll('(\\w+)\\s*:', '"$1":');

        // Quote string values (leave numbers unquoted)
        raw = raw.replaceAll(
            ':"?([A-Za-z][^",}]*)"?',
            ':"$1"'
        );

        return raw.trim();
    }
}