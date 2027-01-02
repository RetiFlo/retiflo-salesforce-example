# Walkthrough

This is a trial script for the RetiFlo Sync screen, using the sample clients. Finish the [trial setup](trial-setup.md) first.

**About the expected results.** The project has passed its automated tests against mocked (simulated) RetiFlo responses. Against a live RetiFlo, these steps have been run so far: testing the connection, creating clients, a refusal by RetiFlo, refreshing, and linking. The results for the other steps come from reading the code, so note anything that differs. Only one of RetiFlo's own refusal messages, the one for a state it does not serve, has been seen.

## Before you start

Use a RetiFlo firm that is meant for testing. This script creates clients in it and sends an invitation email.

The steps name the Contact samples. If you deployed another model, use the matching client:

| Used for | Contacts | Person Accounts | Households |
| --- | --- | --- | --- |
| Comparing | Dana Ortiz | Carol Whitfield | Brandt Household |
| Inviting and withdrawing | Walter Kowalski | Luis Mendoza | Dubois Household |
| Linking | Hannah Lindqvist | Aiko Tanaka | Osei-Mensah Household |
| Bad records | Nodob Missing, Island Resident, Joint Nopartner, Longstate Spelled | Future Born, Widowed Withpartner | Leaderless Household, Halfpair Household |

Sample email addresses end in `example.com`, so nobody receives mail sent to them. To see a real invitation, change the email on Walter Kowalski's record now to an address you can read. For a household, change it on the primary person's own record.

Do not create Hannah Lindqvist until step 11. She must not be in RetiFlo when you get there.

## 1. Test the connection

1. Open the **RetiFlo Sync** app and stay on the **RetiFlo Sync** tab.
2. Select **Test connection**.

**You should see** a green line that begins `Connected to`, with your firm's name, the key's name, its scopes and two limits: calls a minute and creates a day.

The line may end with `Advisor access:` and a sentence. RetiFlo sends this once it reports the firm's advisor access setting; until then the sentence is absent.

- `only the advisors assigned to a client can open it`: the advisor RetiFlo reports for a client is the one who works with that client.
- `every advisor of the firm can open every client`: the firm's lead has opened all clients to all advisors. RetiFlo still keeps and reports each client's assigned advisor, but that advisor is not the only one with access.

**Why:** this confirms the host and the key before you change anything. The calls limit applies to your key. The creates limit is shared by all of the firm's keys.

## 2. Read the list

1. Look at the line above the list.
2. Look at the columns.

**You should see**, with only the Contact samples in the org:

```text
11 listed, 0 in RetiFlo, 0 with differences, 3 with issues
```

The Person Account samples alone give 6 listed and 2 with issues. The household samples alone also give 6 listed and 2 with issues. Your counts are higher if the org holds other clients, or if RetiFlo clients have already been read.

| Column | What it shows |
| --- | --- |
| Client | The client's name. A household shows its own name, then the primary person's in brackets |
| Record | An **Open** link to the Salesforce record |
| Model | Which client source the client came from |
| Email, State, Date of birth | The primary person's details, from Salesforce |
| Partner | The partner's name, if there is one |
| Filing status | The tax filing status, from Salesforce |
| Advisor | The advisor email that a create sends to RetiFlo. `(record owner)` after it means the client has no advisor email, so the email of the Salesforce user who owns the record is used |
| RetiFlo status | `Not in RetiFlo`, or the client's status in RetiFlo, in words (see the table in step 4) |
| Sync | How the two systems compared when last checked |
| Issues and last result | Problems found in the Salesforce record, or the result of the last action on that row |

Partners are not listed as clients of their own. Renee Bell, for example, appears only in Marcus Bell's Partner column.

**Why:** the issues are found in Salesforce, before any call to RetiFlo. The screen checks for a first and last name, a date of birth that is not in the future, a two-letter state, a filing status, and a partner that fits the filing status.

## 3. Try the model filter

1. Open **Client model**.
2. Choose your model.
3. Choose **All models** again.

**You should see** an option for each model that is deployed and available: **Contacts**, **Person Accounts**, **Households**. Choosing one limits the Salesforce clients to that model. Clients that exist only in RetiFlo are listed whichever option you choose.

**Why:** a firm normally uses one model. The filter lets this sample show several side by side.

## 4. Create one client

1. Set **Create as** to **Held: record only, invite later**.
2. Leave **Send even if incomplete (let RetiFlo validate)** cleared.
3. Tick the row for Dana Ortiz. The blue button changes to **Create 1 in RetiFlo**.
4. Select **Create 1 in RetiFlo**.

**You should see:**

- A progress message, then a message titled `Create in RetiFlo` that says `1 created, 0 not created.`
- `Created; RetiFlo status: Created (held)` in the row's last column. It may be followed by a warning from RetiFlo, for example that the advisor's email was not recognized.
- `Created (held)` under RetiFlo status.
- `In sync` under Sync.

If Sync shows `Differences (1)` instead, RetiFlo recorded a different advisor from the one Salesforce sent. A client with no advisor email is sent with the email of the Salesforce record's owner, and RetiFlo may not know that person as an advisor of the firm. To avoid this, set `ADVISOR_EMAIL` in the sample script before you load the samples, as the [trial setup](trial-setup.md) describes. Step 8 shows how to settle a difference.

**Why:** the button tests the connection first and stops if the test fails. RetiFlo then stores Dana under the id of her Salesforce record, which is how the two systems recognize her from now on.

The three choices under **Create as** are:

| Choice | What it is for | RetiFlo status to expect |
| --- | --- | --- |
| Held: record only, invite later | Record the client without contacting them | `Created (held)` |
| Hands-off: advisor works the plan | The advisor works the plan, and the client can be invited to claim it later | `Provisioned (hands-off)` |
| Invite: email the client now | Create the client and email an invitation at once | `Invited` |

## 5. Create several clients

1. Keep **Create as** on **Held: record only, invite later**.
2. Tick Marcus Bell, Priya Nair and Walter Kowalski. For Person Accounts, tick Ngozi Okafor and Luis Mendoza. For households, tick Castellano Household and Dubois Household.
3. Select the create button.

**You should see** a progress bar while the clients are sent one at a time, then one message with the totals. Each row shows its own result.

**Why:** the screen spaces the calls to stay within your key's limit for each minute. At 60 calls a minute, that is about one client a second. If RetiFlo still answers `rate_limited`, the screen waits and tries that client once more. One refused client does not stop the rest. The run stops early only when continuing is pointless, such as an invalid key or the daily limit being reached.

## 6. Try the bad records

First, with the Salesforce checks on:

1. Leave **Send even if incomplete (let RetiFlo validate)** cleared.
2. Tick the bad records for your model.
3. Select the create button.

**You should see** each refused row show a code and a reason in red:

| Client | What happens |
| --- | --- |
| Nodob Missing | `salesforce_client_incomplete: The primary person needs a date of birth.` |
| Joint Nopartner | `salesforce_client_incomplete: A married filing status needs a partner.` |
| Longstate Spelled | `salesforce_client_incomplete: The state must be a two-letter code.` |
| Island Resident | Passes the Salesforce checks, because `PR` is a two-letter code. It is sent, and RetiFlo refuses it: `state_not_served (/primary/state): The state is not one RetiFlo serves: the fifty states and DC.` |
| Future Born | `salesforce_client_incomplete: The primary person has a date of birth in the future.` |
| Widowed Withpartner | `salesforce_client_incomplete: A surviving spouse filing status cannot have a partner.` |
| Leaderless Household | `salesforce_client_incomplete: There is no primary person.` |
| Halfpair Household | `salesforce_client_incomplete: A married filing status needs a partner.` |

**Why:** a record stopped by the Salesforce checks is never sent, so no create call is spent on it.

Now let RetiFlo judge them:

1. Tick **Send even if incomplete (let RetiFlo validate)**.
2. Tick the bad records again.
3. Select the create button.
4. Clear **Send even if incomplete (let RetiFlo validate)** when you have finished.

**You should see** refusals from RetiFlo itself, as a code, usually the field at fault in brackets, and a message. These have been recorded:

| Client | RetiFlo's refusal |
| --- | --- |
| Nodob Missing | `field_required (/primary/dateOfBirth): A required field is missing; nothing missing is filled in.` |
| Joint Nopartner | `filing_status_contradicts_partner (/filingStatus): The filing status contradicts hasPartner: a joint or separate return needs a partner, a surviving spouse's has none.` |
| Island Resident | `state_not_served (/primary/state): The state is not one RetiFlo serves: the fifty states and DC.` |
| Longstate Spelled | `field_invalid (/primary/state): A field is malformed: the wrong type, length or format, or a value the contract does not name.` |
| Future Born | `date_of_birth_invalid (/primary/dateOfBirth): dateOfBirth must be a real calendar date, YYYY-MM-DD, no later than today.` |
| Widowed Withpartner | The same `filing_status_contradicts_partner` refusal as Joint Nopartner |
| Leaderless Household | `field_required (/primary): A required field is missing; nothing missing is filled in.` |
| Halfpair Household | The same `filing_status_contradicts_partner` refusal as Joint Nopartner |

If RetiFlo accepts one of these records, note it, then withdraw the client as in step 10.

**Why:** the option is there for testing. It shows that RetiFlo makes its own checks and how its refusals look.

## 7. Refresh from RetiFlo

1. Select **Refresh from RetiFlo**.

**You should see** a running count, then a message titled `Refreshed from RetiFlo`, such as `4 clients read.` It also says how many clients RetiFlo no longer lists, if there are any. Clients that were added in RetiFlo and have no Salesforce record appear at the end of the list. Their **Advisor** is the one RetiFlo reports, and it can be blank. RetiFlo reports the advisor the firm's lead assigned to the client. It reports none when nobody was assigned, when the client is assigned only to an assistant, and after the client's engagement has ended. The lead's own access to every client does not count as an assignment.

**Why:** the screen compares Salesforce with a stored copy of RetiFlo's data, not with RetiFlo directly. Refreshing reads every client again and compares each one. If the refresh is interrupted, no client is marked as gone.

The **Sync** column shows one of these states:

| State | Meaning |
| --- | --- |
| (blank) | The client is not in RetiFlo |
| In sync | Every compared detail matched |
| Differences (n) | n details differ |
| RetiFlo only | RetiFlo has the client, but no Salesforce client was found for it |
| Not comparable | RetiFlo no longer returns the person's details, for example after the engagement ended |

A fifth state, `Gone`, means RetiFlo no longer lists the client. You see it only on the **RetiFlo Clients** tab. On this screen the client's row goes back to `Not in RetiFlo`.

The state is worked out when a client is created, read, refreshed or changed from this screen. Editing a record in Salesforce does not update it. Select **Refresh from RetiFlo** after such an edit.

## 8. Compare, and send Salesforce's value to RetiFlo

1. In Dana Ortiz's row, select **Open**. Her record opens in a new browser tab.
2. Change her birthdate to another date and save. For a household, change it on the primary person's own record.
3. Return to the RetiFlo Sync tab.
4. Open the row's actions menu, at the right-hand end of the row.
5. Choose **Compare and apply…**.

   **You should see** a window titled `Compare Dana Ortiz`. It reads her from RetiFlo again, then lists only the details that differ, with a Salesforce column and a RetiFlo column. Dates appear as `YYYY-MM-DD`. An empty value appears as `(blank)`.

6. Under **Primary person**, choose **Salesforce is right: send to RetiFlo**.

   **You should see** the note `RetiFlo takes the primary person whole: all five details are sent as Salesforce holds them.`

7. If there is an **Advisor** group, RetiFlo holds a different advisor from the one Salesforce would send. Choose **RetiFlo is right: write to Salesforce** to record RetiFlo's advisor on the Salesforce record.
8. Select **Apply choices**.

**You should see** the window close, `Choices applied` in the row's last column, and `In sync` under Sync. If something was refused, the window stays open and shows the reason in red.

**Why:** you decide which system is right, and only the system that is out of date is changed. The primary person is sent as a whole because the API accepts it only that way. The partner works the same way.

The window can show up to four groups: **Primary person**, **Partner**, **Filing status** and **Advisor**. You make one choice for each group, under **Which is right?**:

- **Leave as they are**
- **Salesforce is right: send to RetiFlo**
- **RetiFlo is right: write to Salesforce**

## 9. Compare, and write RetiFlo's value to Salesforce

1. Open Dana's Salesforce record again, change her birthdate to a wrong date and save.
2. Return to the RetiFlo Sync tab and choose **Compare and apply…** for her row.
3. Under **Primary person**, choose **RetiFlo is right: write to Salesforce**.
4. Select **Apply choices**.
5. Open her Salesforce record and reload it.

**You should see** the birthdate restored to RetiFlo's value, and `In sync` in the list.

**Why:** only the details that were listed as different are written to Salesforce. Her other details are left alone.

### When RetiFlo's copy can be changed

| RetiFlo status | Person, partner and filing status | Advisor |
| --- | --- | --- |
| Created (held), Invited, Invitation expired, Provisioned (hands-off) | Can be sent to RetiFlo | Can be sent |
| Active, Claimed, Ended | Cannot be sent. Can still be written to Salesforce while RetiFlo returns them | Offered. RetiFlo may refuse it |

Salesforce's advisor is the advisor email on the record, or the record owner's email when that is blank.

Once a client accepts, or claims a plan their advisor started, those details belong to the client. The window then leaves out the option to send and says: `RetiFlo cannot be changed here: the client has accepted, so these details are theirs.`

If you send a changed email for a client whose status is Invited or Provisioned (hands-off), the window warns: `Changing the email cancels the open invitation link. Send the invitation again afterwards.`

For a client whose Sync state is `Not comparable`, the window offers no choices. It says that RetiFlo no longer returns the client's details, so there is nothing to compare.

Values appear in words: a filing status as, for example, `Married filing jointly`, and whether there is a partner as `Yes` or `No`.

## 10. Invite a client, then withdraw them

Send the invitation:

1. Check that the email shown for Walter Kowalski is the one you want to use. RetiFlo sends to the address it holds. If you have changed the address since you created him, send the new one with **Compare and apply…** first.
2. Open his row's actions menu and choose **Send invitation…**.
3. Read the confirmation and confirm.

**You should see** a message titled `Invitation sent`, `Invitation sent; RetiFlo status: Invited` in the last column, and `Invited` under RetiFlo status. The menu item now reads **Send invitation again…**. If you used a real address, the email should arrive.

**Why:** a held client hears nothing until you do this. Sending again replaces any earlier link.

Do not accept the invitation yet. An accepted client cannot be withdrawn from this screen. To see an accepted client, use another client.

Withdraw the client:

1. Open Walter's actions menu and choose **Withdraw…**.
2. Read the confirmation and confirm.

**You should see** `Withdrawn; RetiFlo status: Withdrawn` in the last column, `Not in RetiFlo` under RetiFlo status, and a blank Sync.

**Why:** withdrawing removes the client from RetiFlo and cancels any invitation. The Salesforce record is not changed. It is offered only while the status is Created (held), Invited or Invitation expired. The screen lets you create the client again afterwards, and the result may then begin `Reopened`.

## 11. Link a client who was added in RetiFlo

A firm can add clients in the RetiFlo app as well as from Salesforce. RetiFlo does not know which Salesforce record those clients belong to until you link them.

1. In the RetiFlo app, open **Clients**, select **Add client**, and add a client named Hannah Lindqvist with the email `hannah.lindqvist@example.com`. For the other models, use Aiko Tanaka with `aiko.tanaka@example.com`, or Kwame Osei-Mensah with `kwame.osei-mensah@example.com`.
2. In Salesforce, set **Client model** to **All models**. Only clients in the current list are offered for linking.
3. Select **Refresh from RetiFlo**.

   **You should see** Hannah twice: her Salesforce row, marked `Not in RetiFlo`, and a row near the end marked `RetiFlo only`.

4. Open the actions menu of the `RetiFlo only` row and choose **Link to a Salesforce client…**.
5. Open **Salesforce client**. Clients with the same email come first and are marked `: same email`.
6. Choose Hannah Lindqvist and select **Link**.

**You should see** the `RetiFlo only` row disappear. Hannah's Salesforce row shows `Linked` with her status, and a Sync state.

**Why:** linking gives RetiFlo the id of the Salesforce record. It does not change the client's details in either system. If Sync shows differences, settle them with **Compare and apply…**. Expect a difference in **Advisor** when RetiFlo reports no advisor for the client and Salesforce has one. Step 7 lists when RetiFlo reports none.

## 12. Read one client again

1. Open the actions menu of any client that is in RetiFlo and has a Salesforce record.
2. Choose **Read again from RetiFlo**.

**You should see** `Read; RetiFlo status:` followed by the client's status in the last column.

**Why:** this updates one client without refreshing them all. It is a quick way to check whether someone has accepted.

## 13. See the API log and the stored copies

See the log:

1. Open the **RetiFlo API Logs** tab.
2. Choose the **All** list view.

**You should see** one record for each call: when it was made, the method, the path, the HTTP status, RetiFlo's problem code if it refused, how long it took, and the client's Salesforce id (**External Id**). An HTTP status of 0 means there was no answer. Creates stopped by the Salesforce checks in step 6 are not here, because no create call was made for them.

**Why:** the log helps you trace a problem. It never holds the content of a request or an answer.

See the stored copies:

1. Open the **RetiFlo Clients** tab.
2. Choose the **All** list view.

**You should see** one record for each client read from RetiFlo, with its status, sync state and number of differences. **Mode** says how a create from Salesforce made the client. It is blank for a client who was added in the RetiFlo app. Walter's shows `Withdrawn` and `Gone`. It is named `RetiFlo client` followed by part of its RetiFlo id, because RetiFlo no longer returns his details.

**Why:** these copies are what the screen compares with.

Open a record from either list to see all of its fields. A log record's **Message** holds RetiFlo's reason when it refused a call.

A stored copy also has a history list at the bottom of its page. It shows each change of **Status**, **Advisor Email**, **Advisor Access** and **Sync State**, with the date and time of the refresh that first read the change. Salesforce records no history line for the values a record is created with. **Advisor Access** is the firm's setting from step 1 as it was at the last refresh, so a report can tell whether the advisor named that day was the only one with access.

## 14. Run the refresh on a schedule (optional)

RetiFlo does not record the date a client's status or advisor changed. The history list in step 13 dates a change by the refresh that first read it, so a refresh that runs every night dates each change to the day. The project includes a class for this, `RetiFloScheduledRefresh`, and does not schedule it for you.

The scheduled refresh does what **Refresh from RetiFlo** does. It never changes a client in Salesforce or in RetiFlo.

1. In Setup, enter `Apex Classes` in Quick Find and open **Apex Classes**.
2. Select **Schedule Apex**.
3. Enter a job name, such as `RetiFlo nightly refresh`.
4. For **Apex Class**, choose `RetiFloScheduledRefresh`.
5. Choose the days and a start time outside working hours, then save.

To schedule it from a terminal instead, put this line in a file and run the file with `sf apex run --target-org <your-org-alias> --file <file>`. It runs the refresh at 2:00 AM every day, in the time zone of the user who runs the command:

```apex
System.schedule('RetiFlo nightly refresh', '0 0 2 * * ?', new RetiFloScheduledRefresh());
```

**You should see** the job in Setup under **Scheduled Jobs**. After it runs, the **RetiFlo API Logs** tab shows two `GET` calls for each page of clients, one to `/whoami` for the firm's advisor access setting and one to `/clients`, and the stored copies show a new **Last Fetched** time.

**Why:** the job runs as the user who scheduled it. That user needs the `RetiFlo Sync User` permission set. If RetiFlo refuses a call, the run stops and marks no client as gone; the refusal is in the API log, and the next run starts again from the first page.

The scheduled refresh has passed its automated tests and has been started by hand against a live RetiFlo with one page of clients. It has not yet been left to fire on a schedule, or run against more than one page.

To date changes of the advisor on the Salesforce side, the project also turns on field history for **RetiFlo Advisor Email** on Contacts and on household Accounts. To see it, add the history related list to your page layout.

## Things to know while you test

- The last column shows the results of your latest action. Rows that action did not touch show their current issues.
- **Reload list** reads the list again from Salesforce and clears earlier results. Use it after you edit a record in Salesforce. The Sync state changes only after a refresh or a comparison.
- RetiFlo does not require a partner's last name. When RetiFlo holds none, the partner's last name is not compared. If you write such a partner to Salesforce, the new record takes the primary person's last name.
- While an action is running, the buttons and the row menus do nothing. Wait for it to finish.
- If a result ends with a warning that begins `copy_not_saved`, RetiFlo did what you asked but Salesforce could not store its copy of the answer. Select **Refresh from RetiFlo** to read it again.

## Next step

To use the screen with your firm's own records, read [Adapting to your client model](adapting-to-your-client-model.md).
