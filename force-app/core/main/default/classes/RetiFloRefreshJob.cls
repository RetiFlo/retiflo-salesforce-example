/**
 * One step of a refresh that runs without the screen: reads one page of
 * RetiFlo's clients into the stored copy, then queues the next page, or ends
 * the refresh after the last. RetiFloScheduledRefresh starts it on a schedule;
 * System.enqueueJob(new RetiFloRefreshJob()) starts it from anywhere else.
 *
 * It does what the screen's "Refresh from RetiFlo" does and nothing more: it
 * never changes a client in Salesforce or in RetiFlo.
 *
 * Each page is read in a job of its own, because a transaction cannot call
 * RetiFlo again once it has saved a page. Copies that the pages did not return
 * are marked Gone only after the last page succeeded; a run that fails
 * part-way marks nothing and leaves the failure in the API log.
 */
public with sharing class RetiFloRefreshJob implements Queueable, Database.AllowsCallouts {
    /** In a test, the job that would have been queued next; a test cannot chain jobs. */
    @TestVisible
    private static RetiFloRefreshJob nextJob;

    @TestVisible
    private String cursor;
    @TestVisible
    private Datetime refreshStartedAt;

    /** A refresh from the first page. */
    @SuppressWarnings('PMD.EmptyStatementBlock')
    public RetiFloRefreshJob() {
    }

    @TestVisible
    private RetiFloRefreshJob(String cursor, Datetime refreshStartedAt) {
        this.cursor = cursor;
        this.refreshStartedAt = refreshStartedAt;
    }

    /**
     * Reads one page, then queues the next, or ends the refresh after the last.
     * @param context The job's context; not used
     */
    public void execute(QueueableContext context) {
        RetiFloSyncService service = new RetiFloSyncService();
        RetiFloSyncService.Outcome page = service.refreshPage(this.cursor, this.refreshStartedAt);
        if (page.success != true) {
            return;
        }
        if (page.nextCursor == null) {
            service.finishRefresh(page.refreshStartedAt);
            return;
        }
        RetiFloRefreshJob next = new RetiFloRefreshJob(page.nextCursor, page.refreshStartedAt);
        if (Test.isRunningTest()) {
            nextJob = next;
        } else {
            System.enqueueJob(next);
        }
    }
}
