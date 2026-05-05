public class ClaimDecision{

    @InvocableVariable(label='Eligibility Status')
    public String EligibilityStatus;

    @InvocableVariable(label='Warranty Validity')
    public String WarrantyValidity;

    @InvocableVariable(label='Charge Code Validity')
    public String ChargeCodeStatus;
    
    @InvocableVariable(label='Confidence Score')
    public Integer ConfidenceScore;

    @InvocableVariable(label='Status')
    public String Status;

    @InvocableVariable(label='Summary Explanation')
    public String SummaryExplanation;
}