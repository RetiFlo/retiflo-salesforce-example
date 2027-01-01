/**
 * Refreshes the copy of RetiFlo's clients on a schedule, so a firm can run the
 * refresh every night without anyone at the screen. It only starts
 * RetiFloRefreshJob, which reads the clients page by page.
 *
 * RetiFlo does not record when a client's status or advisor changed. Field
 * history on the copy does, as of the run that first saw the change, so a
 * nightly run dates each change to the day.
 *
 * Nothing in this project schedules it. To do so, use Setup (Apex Classes,
 * Schedule Apex) or System.schedule. It runs as the user who scheduled it,
 * who needs the RetiFlo Sync User permission set.
 */
public with sharing class RetiFloScheduledRefresh implements Schedulable {
    /**
     * Runs at the scheduled time: queues the first page.
     * @param context The schedule's context; not used
     */
    public void execute(SchedulableContext context) {
        System.enqueueJob(new RetiFloRefreshJob());
    }
}
