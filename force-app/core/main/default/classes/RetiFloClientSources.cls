/**
 * The registry of client sources. Reads RetiFlo_Client_Source__mdt, builds each
 * active record's Apex class, and keeps those whose model the org supports.
 */
public with sharing class RetiFloClientSources {
    @TestVisible
    private static Map<String, RetiFloClientSource> testSources;
    private static Map<String, RetiFloClientSource> cached;

    /**
     * @return the usable sources by developer name, in their configured order
     * @throws RetiFloSyncException when a registered class is missing or is not a RetiFloClientSource
     */
    public static Map<String, RetiFloClientSource> active() {
        if (testSources != null) {
            return testSources;
        }
        if (cached == null) {
            cached = new Map<String, RetiFloClientSource>();
            List<RetiFlo_Client_Source__mdt> registered = RetiFlo_Client_Source__mdt.getAll().values();
            registered.sort(new ByOrder());
            for (RetiFlo_Client_Source__mdt registration : registered) {
                if (registration.Active__c != true) {
                    continue;
                }
                RetiFloClientSource source = build(registration);
                if (source.isAvailable()) {
                    cached.put(registration.DeveloperName, source);
                }
            }
        }
        return cached;
    }

    /**
     * @param sourceName Developer name of a registered source
     * @return its label for a person; the name itself when it has no registration record
     */
    public static String labelOf(String sourceName) {
        RetiFlo_Client_Source__mdt registration = String.isBlank(sourceName)
            ? null
            : RetiFlo_Client_Source__mdt.getInstance(sourceName);
        return registration?.MasterLabel ?? sourceName;
    }

    /**
     * @param sourceName Developer name of a registered source
     * @return the source
     * @throws RetiFloSyncException when no usable source has that name
     */
    public static RetiFloClientSource named(String sourceName) {
        RetiFloClientSource source = active().get(sourceName);
        if (source == null) {
            throw RetiFloSyncException.of(
                RetiFloSyncException.CODE_SOURCE,
                'There is no active client source named "' + sourceName + '".'
            );
        }
        return source;
    }

    /**
     * Lists one source's clients.
     * @param sourceName Developer name of the source
     * @param maxRows The most profiles to return
     * @return the profiles, each stamped with the source's name
     */
    public static List<RetiFloClientProfile> listProfiles(String sourceName, Integer maxRows) {
        List<RetiFloClientProfile> profiles = named(sourceName).listProfiles(maxRows);
        for (RetiFloClientProfile profile : profiles) {
            profile.sourceName = sourceName;
        }
        return profiles;
    }

    /**
     * Finds the Salesforce side of these clients, whichever source holds each.
     * @param externalIds The CRM ids to look for
     * @return the profiles found, by externalId, each stamped with its source's name
     */
    public static Map<String, RetiFloClientProfile> findProfiles(Set<String> externalIds) {
        Map<String, RetiFloClientProfile> found = new Map<String, RetiFloClientProfile>();
        Set<String> remaining = new Set<String>();
        for (String externalId : externalIds ?? new Set<String>()) {
            if (String.isNotBlank(externalId)) {
                remaining.add(externalId);
            }
        }
        Map<String, RetiFloClientSource> sources = active();
        for (String sourceName : sources.keySet()) {
            if (remaining.isEmpty()) {
                break;
            }
            Map<String, RetiFloClientProfile> profiles = sources.get(sourceName).getProfiles(remaining);
            for (String externalId : profiles.keySet()) {
                RetiFloClientProfile profile = profiles.get(externalId);
                profile.sourceName = sourceName;
                found.put(externalId, profile);
            }
            remaining.removeAll(profiles.keySet());
        }
        return found;
    }

    /**
     * Finds the Salesforce side of one client.
     * @param externalId The CRM id
     * @return its profile
     * @throws RetiFloSyncException when no active source holds a client with that id
     */
    public static RetiFloClientProfile requireProfile(String externalId) {
        RetiFloClientProfile profile = findProfiles(new Set<String>{ externalId }).get(externalId);
        if (profile == null) {
            throw RetiFloSyncException.of(
                RetiFloSyncException.CODE_NOT_A_CLIENT,
                'No Salesforce client was found for the id "' + externalId + '".'
            );
        }
        return profile;
    }

    @TestVisible
    private static RetiFloClientSource build(RetiFlo_Client_Source__mdt registration) {
        Type sourceType = String.isBlank(registration.Apex_Class__c) ? null : Type.forName(registration.Apex_Class__c);
        Object instance = sourceType?.newInstance();
        if (!(instance instanceof RetiFloClientSource)) {
            throw RetiFloSyncException.of(
                RetiFloSyncException.CODE_SOURCE,
                'Client source "' +
                    registration.DeveloperName +
                    '" names the class "' +
                    registration.Apex_Class__c +
                    '", which does not exist or does not implement RetiFloClientSource.'
            );
        }
        return (RetiFloClientSource) instance;
    }

    @TestVisible
    private class ByOrder implements Comparator<RetiFlo_Client_Source__mdt> {
        public Integer compare(RetiFlo_Client_Source__mdt first, RetiFlo_Client_Source__mdt second) {
            Decimal firstOrder = first.Sort_Order__c ?? 0;
            Decimal secondOrder = second.Sort_Order__c ?? 0;
            if (firstOrder == secondOrder) {
                return first.DeveloperName.compareTo(second.DeveloperName);
            }
            return firstOrder < secondOrder ? -1 : 1;
        }
    }
}
