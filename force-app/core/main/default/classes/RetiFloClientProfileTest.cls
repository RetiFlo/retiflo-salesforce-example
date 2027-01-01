/**
 * Tests the neutral client profile: normalisation, the checks made before a
 * call, the comparison of the two sides, and the registry of client sources.
 */
@IsTest
private class RetiFloClientProfileTest {
    @TestSetup
    static void grantAccess() {
        RetiFloTestAccess.grantCore();
    }

    private static final String EXTERNAL_ID = 'EXT-1';

    private static RetiFloClientProfile couple() {
        return new RetiFloFakeClientSource().addCouple(EXTERNAL_ID);
    }

    @IsTest
    static void shouldNormaliseValues_WhenCaseAndSpacingDiffer() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloClientProfile profile = couple();
            profile.primary.email = ' Chris@Example.COM ';
            profile.primary.state = 'ia';
            profile.primary.firstName = ' Chris ';

            // When
            Map<String, String> values = profile.toValues();

            // Then
            Assert.areEqual('chris@example.com', values.get(RetiFloClientProfile.PRIMARY_EMAIL), 'Email is trimmed and lower case');
            Assert.areEqual('IA', values.get(RetiFloClientProfile.PRIMARY_STATE), 'State is upper case');
            Assert.areEqual('Chris', values.get(RetiFloClientProfile.PRIMARY_FIRST_NAME), 'Names are trimmed');
            Assert.areEqual('1968-04-12', values.get(RetiFloClientProfile.PRIMARY_DATE_OF_BIRTH), 'Dates read YYYY-MM-DD');
            Assert.areEqual('true', values.get(RetiFloClientProfile.HAS_PARTNER), 'A partner shows as true');
            Assert.areEqual(RetiFloClientProfile.FIELDS.size(), values.size(), 'Every field has a value');
        }
    }

    @IsTest
    static void shouldGiveEmptyText_WhenIdentityIsMissing() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloClientProfile profile = new RetiFloClientProfile();

            // When
            Map<String, String> values = profile.toValues();

            // Then
            Assert.areEqual('', values.get(RetiFloClientProfile.PRIMARY_LAST_NAME), 'A missing value reads as empty text');
            Assert.areEqual('false', values.get(RetiFloClientProfile.HAS_PARTNER), 'No partner shows as false');
            Assert.isFalse(profile.isIdentityReadable(), 'A profile without a primary person has no identity');
        }
    }

    @IsTest
    static void shouldFindNoProblems_WhenCoupleIsComplete() {
        System.runAs(RetiFloTestAccess.me()) {
            Assert.areEqual(0, couple().validate().size(), 'A complete couple passes the checks');
        }
    }

    @IsTest
    static void shouldReportEachGap_WhenDetailsAreMissing() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloClientProfile profile = couple();
            profile.primary.lastName = null;
            profile.primary.dateOfBirth = null;
            profile.primary.state = 'Iowa';
            profile.partner.firstName = ' ';
            profile.partner.dateOfBirth = Date.today().addDays(1);
            profile.filingStatus = null;

            // When
            List<String> problems = profile.validate();

            // Then
            Assert.areEqual(6, problems.size(), 'Each gap is reported once: ' + problems);
        }
    }

    @IsTest
    static void shouldReportContradiction_WhenMarriedFilingHasNoPartner() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloClientProfile profile = couple();
            profile.partner = null;

            // When
            List<String> problems = profile.validate();

            // Then
            Assert.areEqual(1, problems.size(), 'Only the contradiction is reported');
            Assert.isTrue(problems[0].contains('needs a partner'), 'The message names the missing partner');
        }
    }

    @IsTest
    static void shouldReportContradiction_WhenSurvivingSpouseHasPartner() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloClientProfile profile = couple();
            profile.filingStatus = 'qualifying_surviving_spouse';

            // When
            List<String> problems = profile.validate();

            // Then
            Assert.areEqual(1, problems.size(), 'Only the contradiction is reported');
            Assert.isTrue(problems[0].contains('cannot have a partner'), 'The message names the unexpected partner');
        }
    }

    @IsTest
    static void shouldReportNoPrimary_WhenProfileIsEmpty() {
        System.runAs(RetiFloTestAccess.me()) {
            List<String> problems = new RetiFloClientProfile().validate();
            Assert.areEqual(1, problems.size(), 'Only the missing primary person is reported');
        }
    }

    @IsTest
    static void shouldFindNoDifference_WhenOnlyCaseOfEmailDiffers() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloClientProfile ours = couple();
            RetiFloClientProfile theirs = couple();
            theirs.primary.email = 'CHRIS@EXAMPLE.COM';

            // When
            List<RetiFloClientDifference> differences = RetiFloClientDifference.compare(ours, theirs);

            // Then
            Assert.areEqual(0, differences.size(), 'Email case is not a difference');
        }
    }

    @IsTest
    static void shouldFindDifference_WhenOnlyCaseOfNameDiffers() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloClientProfile ours = couple();
            RetiFloClientProfile theirs = couple();
            theirs.primary.lastName = 'ANDREWS';

            // When
            List<RetiFloClientDifference> differences = RetiFloClientDifference.compare(ours, theirs);

            // Then
            Assert.areEqual(1, differences.size(), 'Name case is a difference');
            Assert.areEqual(RetiFloClientProfile.PRIMARY_LAST_NAME, differences[0].field, 'The field is named');
            Assert.areEqual('Last name', differences[0].label, 'The field is labelled');
            Assert.areEqual('Andrews', differences[0].salesforceValue, 'The Salesforce value is carried');
            Assert.areEqual('ANDREWS', differences[0].retifloValue, 'The RetiFlo value is carried');
        }
    }

    @IsTest
    static void shouldReportOnlyHasPartner_WhenOneSideHasNoPartner() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloClientProfile ours = couple();
            RetiFloClientProfile theirs = couple();
            theirs.partner = null;

            // When
            List<RetiFloClientDifference> differences = RetiFloClientDifference.compare(ours, theirs);

            // Then
            Assert.areEqual(1, differences.size(), 'Partner details are not compared when one side has none');
            Assert.areEqual(RetiFloClientProfile.HAS_PARTNER, differences[0].field, 'The difference is on has-partner');
            Assert.isTrue(differences[0].salesforceDetail.startsWith(RetiFloClientProfile.nameOf(ours.partner)), 'The partner Salesforce holds is named');
            Assert.isNull(differences[0].retifloDetail, 'The side with no partner has nothing to name');
        }
    }

    @IsTest
    static void shouldNotCompareLastName_WhenRetiFloHoldsNoneForPartner() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloClientProfile ours = couple();
            RetiFloClientProfile theirs = couple();
            theirs.partner.lastName = null;

            // When
            List<RetiFloClientDifference> differences = RetiFloClientDifference.compare(ours, theirs);

            // Then
            Assert.areEqual(0, differences.size(), 'A last name RetiFlo does not hold is not a difference');
        }
    }

    @IsTest
    static void shouldFindNothing_WhenRetiFloReturnsNoIdentity() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloClientProfile theirs = new RetiFloClientProfile();

            // When
            List<RetiFloClientDifference> differences = RetiFloClientDifference.compare(couple(), theirs);

            // Then
            Assert.areEqual(0, differences.size(), 'Nothing is compared without an identity');
        }
    }

    @IsTest
    static void shouldStampSourceName_WhenFindingProfiles() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFloFakeClientSource source = new RetiFloFakeClientSource().use();
            source.addCouple(EXTERNAL_ID);

            // When
            Map<String, RetiFloClientProfile> found = RetiFloClientSources.findProfiles(new Set<String>{ EXTERNAL_ID, 'EXT-unknown', '' });
            List<RetiFloClientProfile> listed = RetiFloClientSources.listProfiles(RetiFloFakeClientSource.NAME, 10);

            // Then
            Assert.areEqual(1, found.size(), 'Only the known id is found');
            Assert.areEqual(RetiFloFakeClientSource.NAME, found.get(EXTERNAL_ID).sourceName, 'The source is stamped on a found profile');
            Assert.areEqual(1, listed.size(), 'The source lists its client');
            Assert.areEqual(RetiFloFakeClientSource.NAME, listed[0].sourceName, 'The source is stamped on a listed profile');
        }
    }

    @IsTest
    static void shouldThrow_WhenSourceNameIsUnknown() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            new RetiFloFakeClientSource().use();

            // When/Then
            try {
                RetiFloClientSources.named('Nope');
                Assert.fail('Expected RetiFloSyncException to be thrown');
            } catch (RetiFloSyncException e) {
                Assert.areEqual(RetiFloSyncException.CODE_SOURCE, e.code, 'The code names a source problem');
            }
        }
    }

    @IsTest
    static void shouldThrow_WhenRegisteredClassDoesNotExist() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFlo_Client_Source__mdt registration = new RetiFlo_Client_Source__mdt(
                DeveloperName = 'Broken',
                Apex_Class__c = 'NoSuchClassAnywhere'
            );

            // When/Then
            try {
                RetiFloClientSources.build(registration);
                Assert.fail('Expected RetiFloSyncException to be thrown');
            } catch (RetiFloSyncException e) {
                Assert.isTrue(e.getMessage().contains('NoSuchClassAnywhere'), 'The message names the class');
            }
        }
    }

    @IsTest
    static void shouldBuildSource_WhenRegisteredClassImplementsInterface() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            RetiFlo_Client_Source__mdt registration = new RetiFlo_Client_Source__mdt(
                DeveloperName = 'Fake',
                Apex_Class__c = 'RetiFloFakeClientSource'
            );

            // When
            RetiFloClientSource source = RetiFloClientSources.build(registration);

            // Then
            Assert.isInstanceOfType(source, RetiFloFakeClientSource.class, 'The named class is built');
        }
    }

    @IsTest
    static void shouldOrderBySortOrderThenName_WhenSortingRegistrations() {
        System.runAs(RetiFloTestAccess.me()) {
            // Given
            List<RetiFlo_Client_Source__mdt> registrations = new List<RetiFlo_Client_Source__mdt>{
                new RetiFlo_Client_Source__mdt(DeveloperName = 'Zed', Sort_Order__c = 20),
                new RetiFlo_Client_Source__mdt(DeveloperName = 'Beta', Sort_Order__c = 10),
                new RetiFlo_Client_Source__mdt(DeveloperName = 'Alpha', Sort_Order__c = 10)
            };

            // When
            registrations.sort(new RetiFloClientSources.ByOrder());

            // Then
            Assert.areEqual('Alpha', registrations[0].DeveloperName, 'Equal orders sort by name');
            Assert.areEqual('Beta', registrations[1].DeveloperName, 'Equal orders sort by name');
            Assert.areEqual('Zed', registrations[2].DeveloperName, 'The higher order sorts last');
        }
    }

    @IsTest
    static void shouldReturnRegisteredSources_WhenNoTestSourceIsInstalled() {
        System.runAs(RetiFloTestAccess.me()) {
            Assert.isNotNull(RetiFloClientSources.active(), 'The registry reads the org\'s registrations without failing');
        }
    }
}
