/**
 * Tells the person-based sample client sources (Contacts, Person Accounts)
 * which people belong to a Financial Services Cloud household. Such a person is
 * a member of that household's client, so those sources do not list them as a
 * client of their own. In an org without the FSC household model nobody is a
 * household member.
 */
public with sharing class RetiFloHouseholdMembers {
    private static Set<Id> cached;

    /**
     * @return the Contact ids of the active members of every household; empty without the FSC household model
     */
    // The query text is constant.
    @SuppressWarnings('PMD.ApexSOQLInjection')
    public static Set<Id> contactIds() {
        if (cached == null) {
            cached = new Set<Id>();
            if (new RetiFloHouseholdClientSource().isAvailable()) {
                String soql =
                    'SELECT ContactId FROM AccountContactRelation WHERE IsActive = true AND AccountId IN' +
                    ' (SELECT AccountId FROM PartyRelationshipGroup WHERE Type = \'Household\')';
                for (SObject relation : Database.query(soql, AccessLevel.USER_MODE)) {
                    cached.add((Id) relation.get('ContactId'));
                }
            }
        }
        return cached;
    }
}
