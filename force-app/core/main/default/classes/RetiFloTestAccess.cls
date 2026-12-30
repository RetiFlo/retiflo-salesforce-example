/**
 * Gives the user running a test the project's permission sets, so the tests
 * pass for whoever deploys them: the code enforces the running user's object
 * and field access, and a deploying user rarely has these permission sets yet.
 * Call a grant method from @TestSetup, then run each test as me().
 */
@IsTest
public class RetiFloTestAccess {
    public static final String CORE = 'RetiFlo_Sync_User';
    public static final String SAMPLE_SOURCES = 'RetiFlo_Sync_Sample_Sources';
    public static final String HOUSEHOLD_SOURCE = 'RetiFlo_Sync_Household_Source';

    /**
     * A permission set granted in @TestSetup takes effect for the running user
     * only once their context is entered again, so each test wraps its body in
     * System.runAs(RetiFloTestAccess.me()).
     * @return the running user, for System.runAs
     */
    public static User me() {
        return new User(Id = UserInfo.getUserId());
    }

    /**
     * Grants the core permission set to the running user.
     */
    public static void grantCore() {
        grant(new List<String>{ CORE });
    }

    /**
     * Grants the core permission set and the sample client sources' ones to the running user.
     * Each sample source is deployed on its own, so a set that is not in the org is skipped.
     */
    public static void grantAll() {
        grant(new List<String>{ CORE, SAMPLE_SOURCES, HOUSEHOLD_SOURCE });
    }

    /**
     * Assigns permission sets to the running user. Names that do not exist in
     * the org, and sets the user already has, are skipped.
     * @param permissionSetNames API names of the permission sets
     */
    public static void grant(List<String> permissionSetNames) {
        Id userId = UserInfo.getUserId();
        Set<Id> alreadyHeld = new Set<Id>();
        for (PermissionSetAssignment held : [
            SELECT PermissionSetId
            FROM PermissionSetAssignment
            WHERE AssigneeId = :userId AND PermissionSet.Name IN :permissionSetNames
        ]) {
            alreadyHeld.add(held.PermissionSetId);
        }
        List<PermissionSetAssignment> toAssign = new List<PermissionSetAssignment>();
        for (PermissionSet permissionSet : [SELECT Id FROM PermissionSet WHERE Name IN :permissionSetNames]) {
            if (!alreadyHeld.contains(permissionSet.Id)) {
                toAssign.add(new PermissionSetAssignment(AssigneeId = userId, PermissionSetId = permissionSet.Id));
            }
        }
        if (toAssign.isEmpty()) {
            return;
        }
        // Assignments are setup records; inserting them inside runAs keeps them apart from the test's own data.
        System.runAs(new User(Id = userId)) {
            insert toAssign;
        }
    }
}
