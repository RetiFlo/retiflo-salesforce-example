/**
 * A client source held in memory, for testing the core without any real
 * client model. Install it with use(); it then is the only active source.
 */
@IsTest
public class RetiFloFakeClientSource implements RetiFloClientSource {
    public static final String NAME = 'Fake';
    /** The clients this source holds, by externalId. */
    public Map<String, RetiFloClientProfile> profiles = new Map<String, RetiFloClientProfile>();
    /** The fields of each save() call, in order. */
    public List<Set<String>> savedFields = new List<Set<String>>();
    public Boolean available = true;
    /** Set to make save() write a record and then fail, as a source would that failed part-way. */
    public Boolean failAfterWriting = false;

    /**
     * Makes this source the only registered one for the rest of the test.
     * @return this source
     */
    public RetiFloFakeClientSource use() {
        RetiFloClientSources.testSources = new Map<String, RetiFloClientSource>{ NAME => this };
        return this;
    }

    /**
     * Adds a client: a couple filing jointly in Iowa.
     * @param externalId The CRM id to give it
     * @return the profile, for the test to adjust
     */
    public RetiFloClientProfile addCouple(String externalId) {
        RetiFloClientProfile profile = new RetiFloClientProfile();
        profile.externalId = externalId;
        profile.primary = person('Chris', 'Andrews', Date.newInstance(1968, 4, 12));
        profile.primary.email = 'chris@example.com';
        profile.primary.state = 'IA';
        profile.partner = person('Layne', 'Andrews', Date.newInstance(1970, 9, 30));
        profile.filingStatus = 'married_filing_jointly';
        profile.advisorEmail = 'jay@smithassoc.example';
        profile.defaultAdvisorEmail = 'owner@smithassoc.example';
        profile.displayName = 'Chris Andrews';
        this.profiles.put(externalId, profile);
        return profile;
    }

    /**
     * @param firstName First name
     * @param lastName Last name
     * @param dateOfBirth Date of birth
     * @return a person with those details
     */
    public static RetiFloModels.Person person(String firstName, String lastName, Date dateOfBirth) {
        RetiFloModels.Person result = new RetiFloModels.Person();
        result.firstName = firstName;
        result.lastName = lastName;
        result.dateOfBirth = dateOfBirth;
        return result;
    }

    /**
     * @return whether the test made this source available
     */
    public Boolean isAvailable() {
        return this.available;
    }

    /**
     * @param maxRows The most profiles to return
     * @return the held profiles, up to maxRows
     */
    public List<RetiFloClientProfile> listProfiles(Integer maxRows) {
        List<RetiFloClientProfile> listed = new List<RetiFloClientProfile>();
        for (RetiFloClientProfile profile : this.profiles.values()) {
            if (listed.size() < maxRows) {
                listed.add(profile);
            }
        }
        return listed;
    }

    /**
     * @param externalIds The CRM ids to look for
     * @return the held profiles with those ids
     */
    public Map<String, RetiFloClientProfile> getProfiles(Set<String> externalIds) {
        Map<String, RetiFloClientProfile> found = new Map<String, RetiFloClientProfile>();
        for (String externalId : externalIds) {
            if (this.profiles.containsKey(externalId)) {
                found.put(externalId, this.profiles.get(externalId));
            }
        }
        return found;
    }

    /**
     * Copies the chosen fields' values onto the held profile, as a real source
     * would write them to its records.
     * @param desired The values to write
     * @param fields The fields to write
     */
    public void save(RetiFloClientProfile desired, Set<String> fields) {
        this.savedFields.add(fields);
        if (this.failAfterWriting) {
            insert new RetiFlo_Api_Log__c(Method__c = 'TEST', Path__c = '/written-before-the-failure');
            throw RetiFloSyncException.of(RetiFloSyncException.CODE_SOURCE, 'The source failed after writing a record.');
        }
        RetiFloClientProfile held = this.profiles.get(desired.externalId);
        if (fields.contains(RetiFloClientProfile.PRIMARY_FIRST_NAME)) {
            held.primary.firstName = desired.primary.firstName;
        }
        if (fields.contains(RetiFloClientProfile.PRIMARY_LAST_NAME)) {
            held.primary.lastName = desired.primary.lastName;
        }
        if (fields.contains(RetiFloClientProfile.HAS_PARTNER)) {
            held.partner = desired.partner;
        }
        if (fields.contains(RetiFloClientProfile.FILING_STATUS)) {
            held.filingStatus = desired.filingStatus;
        }
    }
}
