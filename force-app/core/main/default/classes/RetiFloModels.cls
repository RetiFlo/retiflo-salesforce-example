/**
 * Request and response shapes of the RetiFlo CRM API, version 1, as its contract
 * (docs/api/crm-v1.openapi.yaml in the RetiFlo repository) names them. Field names
 * match the JSON exactly so that JSON.serialize and JSON.deserialize need no mapping.
 * Requests are serialized with nulls suppressed: the API refuses a field it was not
 * expecting, so a value left null is simply not sent.
 */
@SuppressWarnings('PMD.ExcessivePublicCount, PMD.TooManyFields')
public with sharing class RetiFloModels {
    /** The contract version; sent in the address and repeated in every request body. */
    public static final String API_VERSION = '1';

    public static final String MODE_CREATED = 'created';
    public static final String MODE_HANDS_OFF = 'hands_off';
    public static final String MODE_INVITE = 'invite';

    /** Statuses in which RetiFlo still lets the CRM change a client's identity. */
    public static final Set<String> STATUSES_IDENTITY_EDITABLE = new Set<String>{
        'created',
        'invited',
        'expired',
        'provisioned'
    };

    /** One person of a household. A partner carries no email and no state. */
    public class Person {
        public String firstName;
        public String lastName;
        public String email;
        public Date dateOfBirth;
        public String state;
    }

    /** Body of a create (POST /clients) or a change (PATCH /clients/{externalId}). */
    public class ClientRequest {
        public String apiVersion = RetiFloModels.API_VERSION;
        public String externalId;
        public String mode;
        public String advisorEmail;
        public Person primary;
        public String filingStatus;
        public Boolean hasPartner;
        public Person partner;
    }

    /** A fact the caller should act on although the call succeeded. */
    public class Warning {
        public String code;
        public String message;
        public String field;
    }

    /** A client as RetiFlo holds it. The identity reads null once the engagement has ended. */
    public class Client {
        public String apiVersion;
        public String externalId;
        public String clientId;
        public String status;
        public String mode;
        public String advisorEmail;
        public List<Warning> warnings;
        public Person primary;
        public String filingStatus;
        public Person partner;
        public Boolean hasPartner;
        public Datetime createdAt;
        public Datetime invitationSentAt;
        public Datetime invitationExpiresAt;
        public Datetime acceptedAt;
        public Datetime endedAt;
        public Boolean idempotentReplay;
        public String outcome;

        /**
         * @return true while RetiFlo returns the identity, so there is something to compare
         */
        public Boolean isIdentityReadable() {
            return this.primary != null;
        }
    }

    /** One page of GET /clients. */
    public class ClientPage {
        public String apiVersion;
        public List<Client> clients;
        public String nextCursor;
    }

    /** The limits RetiFlo has in force for the credential and its firm. */
    public class RateLimits {
        public Integer requestsPerMinute;
        public Integer createsPerDay;
        public Integer rotationGraceHours;
    }

    /** The firm a credential belongs to. */
    public class Firm {
        public String name;
        /** Who can open a client: assigned (only the advisors assigned to them) or all (every advisor of the firm). */
        public String advisorAccess;
    }

    /** The credential a call was made with. */
    public class Credential {
        public String name;
        public List<String> scopes;
        public Datetime issuedAt;
        public Datetime rotatesAt;
    }

    /** Answer of GET /whoami, the connection test. */
    public class WhoAmI {
        public String apiVersion;
        public RateLimits limits;
        public Firm firm;
        public Credential credential;
    }

    /** Body of a refusal. Branch on code, never on message. */
    public class Problem {
        public String apiVersion;
        public String code;
        public String message;
        public String field;
        public Integer retryAfterSeconds;
    }
}
