/**
 * Tells the person-based sample client sources (Contacts, Person Accounts)
 * which people belong to a Financial Services Cloud household. Such a person is
 * a member of that household's client, so those sources do not list them as a
 * client of their own.
 *
 * Nobody counts as a household member unless a client source registered as
 * "Household" is active: without one, no source would list the household, and
 * leaving its members out would hide them altogether. A firm that registers its
 * own household source under another name changes HOUSEHOLD_SOURCE to match.
 */
public with sharing class RetiFloHouseholdMembers {
    @TestVisible
    private static final String HOUSEHOLD_SOURCE = 'Household';
    private static Set<Id> cached;

    /**
     * @return the Contact ids of the active members of every household; empty when no household source is active
     */
    // The query text is constant.
    @SuppressWarnings('PMD.ApexSOQLInjection')
    public static Set<Id> contactIds() {
        if (cached == null) {
            cached = new Set<Id>();
            if (RetiFloClientSources.active().containsKey(HOUSEHOLD_SOURCE)) {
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
