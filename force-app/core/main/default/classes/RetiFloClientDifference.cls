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
    /** On "has a partner" only: who Salesforce's partner is, so a person sees what a choice would keep or remove. */
    @AuraEnabled
    public String salesforceDetail;
    /** On "has a partner" only: who RetiFlo's partner is. */
    @AuraEnabled
    public String retifloDetail;

    /**
     * Compares the two sides' view of one client. Partner details are compared
     * only when both sides have a partner; when only one has, that shows as a
     * single difference on "has a partner". RetiFlo does not require a
     * partner's last name, so when it holds none the last name is not compared:
     * Salesforce cannot hold a person without one, and the two could never agree.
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
            if (field == RetiFloClientProfile.PARTNER_LAST_NAME && String.isBlank(theirs.get(field))) {
                continue;
            }
            // equals(): the != operator ignores case on strings, and names are case-sensitive here.
            if (!ours.get(field).equals(theirs.get(field))) {
                RetiFloClientDifference difference = new RetiFloClientDifference();
                difference.field = field;
                difference.label = RetiFloClientProfile.LABELS.get(field);
                difference.salesforceValue = ours.get(field);
                difference.retifloValue = theirs.get(field);
                if (field == RetiFloClientProfile.HAS_PARTNER) {
                    difference.salesforceDetail = describe(salesforceSide.partner);
                    difference.retifloDetail = describe(retifloSide.partner);
                }
                differences.add(difference);
            }
        }
        return differences;
    }

    private static String describe(RetiFloModels.Person partner) {
        if (partner == null) {
            return null;
        }
        List<String> parts = new List<String>();
        if (String.isNotBlank(RetiFloClientProfile.nameOf(partner))) {
            parts.add(RetiFloClientProfile.nameOf(partner));
        }
        if (partner.dateOfBirth != null) {
            parts.add('born ' + String.valueOf(partner.dateOfBirth));
        }
        return String.join(parts, ', ');
    }
}
