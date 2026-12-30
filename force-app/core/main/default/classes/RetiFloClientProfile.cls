/**
 * One client's identity in a form that is the same whichever way a firm holds
 * its clients in Salesforce, and the same for the copy RetiFlo returns. Client
 * sources turn Salesforce records into a profile; everything else (requests,
 * comparison, the stored copy) works on profiles only.
 */
public with sharing class RetiFloClientProfile {
    public static final String PRIMARY_FIRST_NAME = 'primary.firstName';
    public static final String PRIMARY_LAST_NAME = 'primary.lastName';
    public static final String PRIMARY_EMAIL = 'primary.email';
    public static final String PRIMARY_DATE_OF_BIRTH = 'primary.dateOfBirth';
    public static final String PRIMARY_STATE = 'primary.state';
    public static final String HAS_PARTNER = 'hasPartner';
    public static final String PARTNER_FIRST_NAME = 'partner.firstName';
    public static final String PARTNER_LAST_NAME = 'partner.lastName';
    public static final String PARTNER_DATE_OF_BIRTH = 'partner.dateOfBirth';
    public static final String FILING_STATUS = 'filingStatus';
    public static final String ADVISOR_EMAIL = 'advisorEmail';

    /** Every comparable field, in the order a person reads them. */
    public static final List<String> FIELDS = new List<String>{
        PRIMARY_FIRST_NAME,
        PRIMARY_LAST_NAME,
        PRIMARY_EMAIL,
        PRIMARY_DATE_OF_BIRTH,
        PRIMARY_STATE,
        HAS_PARTNER,
        PARTNER_FIRST_NAME,
        PARTNER_LAST_NAME,
        PARTNER_DATE_OF_BIRTH,
        FILING_STATUS,
        ADVISOR_EMAIL
    };

    /** The primary person's fields; RetiFlo takes them whole in a change. */
    public static final Set<String> PRIMARY_FIELDS = new Set<String>{
        PRIMARY_FIRST_NAME,
        PRIMARY_LAST_NAME,
        PRIMARY_EMAIL,
        PRIMARY_DATE_OF_BIRTH,
        PRIMARY_STATE
    };

    /** The partner's fields; RetiFlo takes them whole, with hasPartner, in a change. */
    public static final Set<String> PARTNER_FIELDS = new Set<String>{
        PARTNER_FIRST_NAME,
        PARTNER_LAST_NAME,
        PARTNER_DATE_OF_BIRTH
    };

    /** A label for each field, for a person. */
    public static final Map<String, String> LABELS = new Map<String, String>{
        PRIMARY_FIRST_NAME => 'First name',
        PRIMARY_LAST_NAME => 'Last name',
        PRIMARY_EMAIL => 'Email',
        PRIMARY_DATE_OF_BIRTH => 'Date of birth',
        PRIMARY_STATE => 'State',
        HAS_PARTNER => 'Has a partner',
        PARTNER_FIRST_NAME => 'Partner first name',
        PARTNER_LAST_NAME => 'Partner last name',
        PARTNER_DATE_OF_BIRTH => 'Partner date of birth',
        FILING_STATUS => 'Filing status',
        ADVISOR_EMAIL => 'Advisor email'
    };

    private static final Set<String> FILINGS_NEEDING_PARTNER = new Set<String>{
        'married_filing_jointly',
        'married_filing_separately'
    };
    private static final String FILING_WITHOUT_PARTNER = 'qualifying_surviving_spouse';

    /** The CRM's id for the client: the id of the Salesforce record that stands for it. */
    public String externalId;
    /** Developer name of the client source that produced this profile. */
    public String sourceName;
    /** A name for lists. */
    public String displayName;
    /** The Account the profile was read from, when it was read from one. */
    public Id accountId;
    /** The Contact the profile was read from, when it was read from one. */
    public Id contactId;
    /** The primary person; null only on RetiFlo's side once the engagement has ended. */
    public RetiFloModels.Person primary;
    /** The partner, or null when there is none. */
    public RetiFloModels.Person partner;
    public String filingStatus;
    /** The advisor's RetiFlo sign-in email as explicitly recorded. */
    public String advisorEmail;
    /** The advisor email a create falls back on when none is recorded (the record owner's). */
    public String defaultAdvisorEmail;

    /**
     * @return true when the profile carries an identity to compare or send
     */
    public Boolean isIdentityReadable() {
        return this.primary != null;
    }

    /**
     * The advisor this client has as far as RetiFlo is concerned: the one
     * recorded, else the record's owner. A create sends this, so the comparison
     * uses it too; otherwise a client with no recorded advisor would differ
     * from RetiFlo the moment it was created.
     * @return the recorded advisor email, else the default one; null when there is neither
     */
    public String effectiveAdvisorEmail() {
        String advisor = String.isBlank(this.advisorEmail) ? this.defaultAdvisorEmail : this.advisorEmail;
        return String.isBlank(advisor) ? null : advisor;
    }

    /**
     * @param person A person, or null
     * @return "First Last", or null when there is no person
     */
    public static String nameOf(RetiFloModels.Person person) {
        if (person == null) {
            return null;
        }
        return (text(person.firstName) + ' ' + text(person.lastName)).trim();
    }

    /**
     * Gives every comparable field as normalised text: trimmed, email in lower
     * case, state in upper case, dates as YYYY-MM-DD, a missing value as ''.
     * Two profiles agree on a field when these texts are equal.
     * @return the normalised value of each field in FIELDS
     */
    public Map<String, String> toValues() {
        return new Map<String, String>{
            PRIMARY_FIRST_NAME => text(this.primary?.firstName),
            PRIMARY_LAST_NAME => text(this.primary?.lastName),
            PRIMARY_EMAIL => text(this.primary?.email).toLowerCase(),
            PRIMARY_DATE_OF_BIRTH => dateText(this.primary?.dateOfBirth),
            PRIMARY_STATE => text(this.primary?.state).toUpperCase(),
            HAS_PARTNER => String.valueOf(this.partner != null),
            PARTNER_FIRST_NAME => text(this.partner?.firstName),
            PARTNER_LAST_NAME => text(this.partner?.lastName),
            PARTNER_DATE_OF_BIRTH => dateText(this.partner?.dateOfBirth),
            FILING_STATUS => text(this.filingStatus),
            ADVISOR_EMAIL => text(effectiveAdvisorEmail()).toLowerCase()
        };
    }

    /**
     * Checks what can be checked without calling RetiFlo, so an obviously
     * incomplete client is flagged before a call is spent on it. RetiFlo
     * remains the judge of everything else.
     * @return one sentence per problem; empty when none was found
     */
    public List<String> validate() {
        List<String> problems = new List<String>();
        if (this.primary == null) {
            problems.add('There is no primary person.');
            return problems;
        }
        if (String.isBlank(this.primary.firstName) || String.isBlank(this.primary.lastName)) {
            problems.add('The primary person needs a first and a last name.');
        }
        checkDateOfBirth(this.primary.dateOfBirth, 'The primary person', problems);
        if (!Pattern.matches('[A-Za-z]{2}', text(this.primary.state))) {
            problems.add('The state must be a two-letter code.');
        }
        if (this.partner != null) {
            if (String.isBlank(this.partner.firstName)) {
                problems.add('The partner needs a first name.');
            }
            checkDateOfBirth(this.partner.dateOfBirth, 'The partner', problems);
        }
        checkFilingStatus(problems);
        return problems;
    }

    private void checkFilingStatus(List<String> problems) {
        if (String.isBlank(this.filingStatus)) {
            problems.add('The filing status is missing.');
        } else if (this.partner == null && FILINGS_NEEDING_PARTNER.contains(this.filingStatus)) {
            problems.add('A married filing status needs a partner.');
        } else if (this.partner != null && this.filingStatus == FILING_WITHOUT_PARTNER) {
            problems.add('A surviving spouse filing status cannot have a partner.');
        }
    }

    private static void checkDateOfBirth(Date dateOfBirth, String who, List<String> problems) {
        if (dateOfBirth == null) {
            problems.add(who + ' needs a date of birth.');
        } else if (dateOfBirth > Date.today()) {
            problems.add(who + ' has a date of birth in the future.');
        }
    }

    private static String text(String value) {
        return value == null ? '' : value.trim();
    }

    private static String dateText(Date value) {
        return value == null ? '' : String.valueOf(value);
    }
}
