/**
 * One field on which Salesforce and RetiFlo disagree about a client.
 */
public with sharing class RetiFloClientDifference {
    /** The field's key, one of RetiFloClientProfile.FIELDS. */
    @AuraEnabled
    public String field;
    /** The field's label, for a person. */
    @AuraEnabled
    public String label;
    /** The value Salesforce holds, normalised. */
    @AuraEnabled
    public String salesforceValue;
    /** The value RetiFlo holds, normalised. */
    @AuraEnabled
    public String retifloValue;

    /**
     * Compares the two sides' view of one client. Partner details are compared
     * only when both sides have a partner; when only one has, that shows as a
     * single difference on "has a partner".
     * @param salesforceSide The profile read from Salesforce
     * @param retifloSide The profile RetiFlo returned
     * @return the fields that differ; empty when a side is missing or RetiFlo returned no identity
     */
    public static List<RetiFloClientDifference> compare(RetiFloClientProfile salesforceSide, RetiFloClientProfile retifloSide) {
        List<RetiFloClientDifference> differences = new List<RetiFloClientDifference>();
        if (salesforceSide == null || retifloSide == null || !retifloSide.isIdentityReadable()) {
            return differences;
        }
        Map<String, String> ours = salesforceSide.toValues();
        Map<String, String> theirs = retifloSide.toValues();
        Boolean bothHavePartner = salesforceSide.partner != null && retifloSide.partner != null;
        for (String field : RetiFloClientProfile.FIELDS) {
            if (RetiFloClientProfile.PARTNER_FIELDS.contains(field) && !bothHavePartner) {
                continue;
            }
            // equals(): the != operator ignores case on strings, and names are case-sensitive here.
            if (!ours.get(field).equals(theirs.get(field))) {
                RetiFloClientDifference difference = new RetiFloClientDifference();
                difference.field = field;
                difference.label = RetiFloClientProfile.LABELS.get(field);
                difference.salesforceValue = ours.get(field);
                difference.retifloValue = theirs.get(field);
                differences.add(difference);
            }
        }
        return differences;
    }
}
