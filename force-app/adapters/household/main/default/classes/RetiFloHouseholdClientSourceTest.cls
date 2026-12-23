/**
 * Tests the sample client source for FSC households. Each test does nothing in
 * an org without the FSC household model, where the source reports itself
 * unavailable. Members are Person Accounts where the org has them, plain
 * Contacts otherwise.
 */
@IsTest
private class RetiFloHouseholdClientSourceTest {
    private static final String HOUSEHOLD_NAME = 'Andrews Household';
    private static final Boolean HAS_PERSON_ACCOUNTS = Schema.SObjectType.Account.fields.getMap().containsKey('ispersonaccount');

    private static Boolean unavailable() {
        return !new RetiFloHouseholdClientSource().isAvailable();
    }

    /** Creates a person the way the org holds people, and returns their Contact id. */
    private static Id createPerson(String firstName, String lastName, Date dateOfBirth) {
        if (HAS_PERSON_ACCOUNTS) {
            return (Id) RetiFloSampleTestData.createPersonAccount(firstName, lastName, dateOfBirth).get('PersonContactId');
        }
        Contact person = new Contact(
            AccountId = RetiFloSampleTestData.createAccount(firstName + ' ' + lastName).Id,
            FirstName = firstName,
            LastName = lastName,
            Email = (firstName + '.' + lastName).toLowerCase() + '@example.com',
            Birthdate = dateOfBirth
        );
        RetiFloSampleTestData.setState(person, 'IA');
        insert person;
        return person.Id;
    }

    /** The other sample sources are deployed separately, so they are reached by name and may be absent. */
    private static Integer countListedBy(String sourceName) {
        RetiFloClientSource source = RetiFloClientSources.active().get(sourceName);
        return source == null ? 0 : source.listProfiles(100).size();
    }

    @TestSetup
    static void setupTestData() {
        RetiFloTestAccess.grantAll();
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            Account household = RetiFloSampleTestData.createHousehold(HOUSEHOLD_NAME);
            household.RetiFlo_Filing_Status__c = 'married_filing_jointly';
            household.RetiFlo_Advisor_Email__c = 'jay@smithassoc.example';
            update household;
            RetiFloSampleTestData.addMember(household.Id, createPerson('Chris', 'Andrews', Date.newInstance(1968, 4, 12)), true, null);
            RetiFloSampleTestData.addMember(household.Id, createPerson('Layne', 'Andrews', Date.newInstance(1970, 9, 30)), false, 'Spouse');
            // A child: a member, but neither the primary person nor the partner.
            RetiFloSampleTestData.addMember(household.Id, createPerson('Robin', 'Andrews', Date.newInstance(2005, 6, 1)), false, 'Other');
        }
    }

    private static Account household() {
        return [SELECT Id, RetiFlo_Filing_Status__c, RetiFlo_Advisor_Email__c FROM Account WHERE Name = :HOUSEHOLD_NAME];
    }

    private static Contact contactNamed(String firstName) {
        return [SELECT Id, FirstName, LastName, Email, Birthdate FROM Contact WHERE FirstName = :firstName AND LastName = 'Andrews'];
    }

    private static RetiFloClientProfile desiredFor(Id accountId) {
        RetiFloClientProfile desired = new RetiFloClientProfile();
        desired.externalId = accountId;
        desired.primary = new RetiFloModels.Person();
        return desired;
    }

    private static RetiFloClientProfile read(Id householdId) {
        return new RetiFloHouseholdClientSource().getProfiles(new Set<String>{ householdId }).get(householdId);
    }

    @IsTest
    static void shouldAnswerAvailability_WhenAsked() {
        System.runAs(RetiFloTestAccess.me()) {
            Type groupType = Type.forName('PartyRelationshipGroup');
            Boolean canUseModel = groupType != null && ((SObject) groupType.newInstance()).getSObjectType().getDescribe().isAccessible();
            Assert.areEqual(
                canUseModel,
                new RetiFloHouseholdClientSource().isAvailable(),
                'Available exactly where the household model is and the user can read it'
            );
        }
    }

    @IsTest
    static void shouldReadPrimaryAndPartner_WhenHouseholdHasAChildToo() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }

            // When
            Test.startTest();
            List<RetiFloClientProfile> profiles = new RetiFloHouseholdClientSource().listProfiles(100);
            Test.stopTest();

            // Then
            Assert.areEqual(1, profiles.size(), 'The household is one client');
            RetiFloClientProfile profile = profiles[0];
            Account household = household();
            Assert.areEqual(String.valueOf(household.Id), profile.externalId, 'The household Account id is the CRM id');
            Assert.areEqual(household.Id, profile.accountId, 'The household Account is linked');
            Assert.areEqual(contactNamed('Chris').Id, profile.contactId, 'The primary member\'s Contact is linked');
            Assert.areEqual('Andrews Household (Chris Andrews)', profile.displayName, 'Listed by household name, then the primary person');
            Assert.areEqual('Chris', profile.primary.firstName, 'The flagged member is the primary person');
            Assert.areEqual('chris.andrews@example.com', profile.primary.email, 'The primary person\'s email is read');
            Assert.areEqual('IA', profile.primary.state, 'The primary person\'s state is read');
            Assert.areEqual('Layne', profile.partner.firstName, 'The member with a spouse role is the partner, not the child');
            Assert.isNull(profile.partner.email, 'A partner carries no email');
            Assert.areEqual('married_filing_jointly', profile.filingStatus, 'The filing status is read from the household');
            Assert.areEqual('jay@smithassoc.example', profile.advisorEmail, 'The advisor is read from the household');
            Assert.areEqual(UserInfo.getUserEmail(), profile.defaultAdvisorEmail, 'The owner\'s email is the fallback advisor');
            Assert.areEqual(0, profile.validate().size(), 'The household is complete');
        }
    }

    @IsTest
    static void shouldNotListMembersAsClientsOfTheirOwn_WhenPersonSourcesList() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }

            // When
            Test.startTest();
            Integer asPersonAccounts = countListedBy('PersonAccount');
            Integer asContacts = countListedBy('Contact');
            Test.stopTest();

            // Then
            Assert.areEqual(3, RetiFloHouseholdMembers.contactIds().size(), 'The household has three members');
            Assert.areEqual(0, asPersonAccounts, 'Household members are not listed as Person Account clients');
            Assert.areEqual(0, asContacts, 'Household members are not listed as Contact clients');
        }
    }

    @IsTest
    static void shouldFlagHousehold_WhenItHasNoPrimaryMember() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            // Given
            Account empty = RetiFloSampleTestData.createHousehold('Empty Household');

            // When
            RetiFloClientProfile profile = read(empty.Id);

            // Then
            Assert.isNull(profile.primary, 'There is no primary person');
            Assert.areEqual('Empty Household', profile.displayName, 'Listed by household name alone');
            Assert.areEqual(1, profile.validate().size(), 'The missing primary person is flagged');
        }
    }

    @IsTest
    static void shouldSkipAccountsThatAreNotHouseholds_WhenGettingProfiles() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            // Given
            Account household = household();
            Account business = RetiFloSampleTestData.createAccount('A business');
            Contact member = contactNamed('Chris');
            Set<String> ids = new Set<String>{ household.Id, business.Id, member.Id, 'not-an-id' };

            // When
            Test.startTest();
            Map<String, RetiFloClientProfile> profiles = new RetiFloHouseholdClientSource().getProfiles(ids);
            Test.stopTest();

            // Then
            Assert.areEqual(1, profiles.size(), 'Only the household is answered');
            Assert.isTrue(profiles.containsKey(household.Id), 'The profile is keyed by the id as given');
        }
    }

    @IsTest
    static void shouldWriteHouseholdAndPrimaryDetails_WhenSaving() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            // Given
            Account household = household();
            RetiFloClientProfile desired = desiredFor(household.Id);
            desired.primary.firstName = 'Christopher';
            desired.primary.lastName = 'Changed';
            desired.primary.email = 'new@example.com';
            desired.primary.dateOfBirth = Date.newInstance(1968, 4, 13);
            desired.filingStatus = 'married_filing_separately';
            desired.advisorEmail = 'ruby@smithassoc.example';
            Set<String> fields = new Set<String>{
                RetiFloClientProfile.PRIMARY_FIRST_NAME,
                RetiFloClientProfile.PRIMARY_EMAIL,
                RetiFloClientProfile.PRIMARY_DATE_OF_BIRTH,
                RetiFloClientProfile.FILING_STATUS,
                RetiFloClientProfile.ADVISOR_EMAIL
            };

            // When
            Test.startTest();
            new RetiFloHouseholdClientSource().save(desired, fields);
            Test.stopTest();

            // Then
            RetiFloClientProfile saved = read(household.Id);
            Assert.areEqual('Christopher', saved.primary.firstName, 'The chosen first name is written to the primary member');
            Assert.areEqual('Andrews', saved.primary.lastName, 'The unchosen last name is left alone');
            Assert.areEqual('new@example.com', saved.primary.email, 'The chosen email is written');
            Assert.areEqual(Date.newInstance(1968, 4, 13), saved.primary.dateOfBirth, 'The chosen date of birth is written');
            Assert.areEqual('married_filing_separately', saved.filingStatus, 'The filing status is written to the household');
            Assert.areEqual('ruby@smithassoc.example', saved.advisorEmail, 'The advisor is written to the household');
            Assert.areEqual('Layne', saved.partner.firstName, 'The partner is left alone');
        }
    }

    @IsTest
    static void shouldUpdateExistingPartner_WhenPartnerFieldIsChosen() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            // Given
            Account household = household();
            RetiFloClientProfile desired = desiredFor(household.Id);
            desired.partner = new RetiFloModels.Person();
            desired.partner.firstName = 'Lane';
            desired.partner.dateOfBirth = Date.newInstance(1971, 1, 1);

            // When
            Test.startTest();
            new RetiFloHouseholdClientSource().save(desired, new Set<String>{ RetiFloClientProfile.PARTNER_DATE_OF_BIRTH });
            Test.stopTest();

            // Then
            Contact partner = contactNamed('Layne');
            Assert.areEqual(Date.newInstance(1971, 1, 1), partner.Birthdate, 'The chosen partner field is written');
            Assert.areEqual(Date.newInstance(2005, 6, 1), contactNamed('Robin').Birthdate, 'The child is left alone');
        }
    }

    @IsTest
    static void shouldAddPartnerToHousehold_WhenRetiFloHasOneAndSalesforceHasNone() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            // Given
            Account single = RetiFloSampleTestData.createHousehold('Ortiz Household');
            RetiFloSampleTestData.addMember(single.Id, createPerson('Dana', 'Ortiz', Date.newInstance(1961, 1, 5)), true, null);
            RetiFloClientProfile desired = desiredFor(single.Id);
            desired.partner = new RetiFloModels.Person();
            desired.partner.firstName = 'Pat';
            desired.partner.dateOfBirth = Date.newInstance(1962, 2, 2);

            // When
            Test.startTest();
            new RetiFloHouseholdClientSource().save(desired, new Set<String>{ RetiFloClientProfile.HAS_PARTNER });
            Test.stopTest();

            // Then
            RetiFloClientProfile saved = read(single.Id);
            Assert.areEqual('Pat', saved.partner.firstName, 'A partner is created and made a member with a spouse role');
            Assert.areEqual('Ortiz', saved.partner.lastName, 'A missing last name falls back on the primary\'s');
            Assert.areEqual(Date.newInstance(1962, 2, 2), saved.partner.dateOfBirth, 'The partner\'s date of birth is written');
        }
    }

    @IsTest
    static void shouldKeepMemberButDropPartnerRole_WhenRetiFloHasNoPartner() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            // Given
            Account household = household();
            Id partnerContactId = contactNamed('Layne').Id;

            // When
            Test.startTest();
            new RetiFloHouseholdClientSource().save(desiredFor(household.Id), new Set<String>{ RetiFloClientProfile.HAS_PARTNER });
            Test.stopTest();

            // Then
            Assert.isNull(read(household.Id).partner, 'The household no longer has a partner');
            Id householdId = household.Id;
            Assert.areEqual(
                1,
                Database.countQuery(
                    'SELECT COUNT() FROM AccountContactRelation WHERE AccountId = :householdId AND ContactId = :partnerContactId AND IsActive = true'
                ),
                'The person is still a member of the household'
            );
        }
    }

    @IsTest
    static void shouldThrow_WhenWritingAPersonDetailToAHouseholdWithNoPrimary() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            // Given
            RetiFloClientProfile desired = desiredFor(RetiFloSampleTestData.createHousehold('Empty Household').Id);
            desired.primary.firstName = 'Nobody';

            // When/Then
            Test.startTest();
            try {
                new RetiFloHouseholdClientSource().save(desired, new Set<String>{ RetiFloClientProfile.PRIMARY_FIRST_NAME });
                Assert.fail('Expected RetiFloSyncException to be thrown');
            } catch (RetiFloSyncException e) {
                Assert.areEqual(RetiFloSyncException.CODE_INCOMPLETE, e.code, 'The missing primary member is reported');
            }
            Test.stopTest();
        }
    }

    @IsTest
    static void shouldThrow_WhenSavingToAnAccountThatIsNotAHousehold() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            // Given
            RetiFloClientProfile desired = desiredFor(RetiFloSampleTestData.createAccount('A business').Id);

            // When/Then
            Test.startTest();
            try {
                new RetiFloHouseholdClientSource().save(desired, new Set<String>{ RetiFloClientProfile.FILING_STATUS });
                Assert.fail('Expected RetiFloSyncException to be thrown');
            } catch (RetiFloSyncException e) {
                Assert.areEqual(RetiFloSyncException.CODE_NOT_A_CLIENT, e.code, 'The id is reported as not a client');
            }
            Test.stopTest();
        }
    }

    @IsTest
    static void shouldBeRegisteredAndFoundThroughTheRegistry_WhenAskedByHouseholdId() {
        System.runAs(RetiFloTestAccess.me()) {
            if (unavailable()) {
                return;
            }
            // Given
            Account household = household();

            // When
            RetiFloClientProfile found = RetiFloClientSources.requireProfile(household.Id);

            // Then
            Assert.areEqual('Household', found.sourceName, 'A household id is answered by the household source, not the Person Account one');
            Assert.areEqual('Households', RetiFloClientSources.labelOf('Household'), 'Labelled for a person');
        }
    }
}
