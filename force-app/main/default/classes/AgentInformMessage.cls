public class AgentInformMessage {

    public String type;
    public AgentValue value;

    public class AgentValue {
        public List<Object> result;
        public String feedbackId;
        public String message;              // <-- THIS is what we care about
        public Boolean isContentSafe;
        public List<Object> citedReferences;
    }
}