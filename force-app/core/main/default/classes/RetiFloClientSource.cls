/**
 * One way a firm holds its clients in Salesforce: plain Contacts, Person
 * Accounts, households, or a model of the firm's own. An implementation reads
 * its records into profiles and writes corrected values back. It is registered
 * with a RetiFlo_Client_Source__mdt record naming the class; the rest of the
 * code never names an implementation.
 *
 * The CRM's id for a client (externalId) is the id of the Salesforce record
 * that stands for it in this model.
 */
public interface RetiFloClientSource {
    /**
     * @return false when the org lacks what this model needs (Person Accounts not enabled, for example)
     */
    Boolean isAvailable();

    /**
     * Lists this model's clients.
     * @param maxRows The most profiles to return
     * @return the profiles, in a stable order by name
     */
    List<RetiFloClientProfile> listProfiles(Integer maxRows);

    /**
     * Reads the clients with these ids. An id that is not one of this model's
     * records is skipped without error, so every source can be asked about
     * every id.
     * @param externalIds The CRM ids to look for
     * @return the profiles found, by externalId
     */
    Map<String, RetiFloClientProfile> getProfiles(Set<String> externalIds);

    /**
     * Writes values into the Salesforce records behind a client.
     * @param desired A profile carrying the client's externalId and the values to write
     * @param fields The fields to write, from RetiFloClientProfile.FIELDS; others are left alone
     */
    void save(RetiFloClientProfile desired, Set<String> fields);
}
