# Trial setup

This guide takes you from nothing to a Salesforce org with the RetiFlo Sync screen open and connected to RetiFlo. When you finish, continue with the [walkthrough](walkthrough.md).

RetiFlo is a retirement planning web app. This project is sample code that shows a CRM built in Salesforce calling RetiFlo's CRM API. Salesforce makes every call. RetiFlo never calls Salesforce.

Follow the steps in order. Run every command from the project's root folder, the one that contains `sfdx-project.json`. Replace anything in angle brackets, such as `<your-org-alias>`, with your own value.

## 1. Check what you need and get the code

- **Git**, to download the project. Check it with `git --version`. Without Git, you can download a ZIP file instead, as described below.
- **Salesforce CLI**, the `sf` command. Check it with `sf --version`.
- **An org to deploy to.** Either of these works:
  - A Dev Hub, which is an org allowed to create scratch orgs (temporary, empty Salesforce orgs).
  - An existing sandbox or developer org in which you can deploy metadata and use Setup.
- **An org release that supports API version 68.0**, the version this project is written for.
- **The RetiFlo host URL.** RetiFlo's production host is `https://app.retiflo.com`. If you were given a different host for the trial, use that one.
- **An active RetiFlo firm.** The firm's RetiFlo subscription must be in force. Otherwise RetiFlo refuses every call, including the connection test.
- **The firm's lead advisor in RetiFlo**, to issue the firm's API key. Other advisors at the firm cannot do it. If that is not you, arrange for the lead advisor to be available for step 7. Do not issue the key yet, because RetiFlo shows it only once.

Do not run the trial in a production org. The screen lists every client it finds in the org, including real ones, and can send them to RetiFlo.

### Get the code

1. In a terminal, go to the folder where you keep your projects and download the project.

   ```bash
   git clone https://github.com/RetiFlo/retiflo-salesforce-example.git
   ```

   Without Git, open `https://github.com/RetiFlo/retiflo-salesforce-example` in a browser, choose **Code**, then **Download ZIP**, and unzip the file.

2. Move into the project's root folder. Every later command is run from here.

   ```bash
   cd retiflo-salesforce-example
   ```

   If you downloaded the ZIP file, the folder is named `retiflo-salesforce-example-main`.

You do not need to run `npm install` to try the screen. It is only needed to run the project's own JavaScript tests.

## 2. Choose your client model

A client model is the way your firm holds its clients in Salesforce. The project has one sample "client source" (an Apex class that reads and writes clients) for each of three models. You deploy the core folder, the shared folder and the folder for your model.

| Your clients are held as | Folders to deploy | Scratch org definition |
| --- | --- | --- |
| Contacts | `core`, `adapters/shared`, `adapters/contact` | `config/plain-scratch-def.json` |
| Person Accounts | `core`, `adapters/shared`, `adapters/person-account` | `config/fsc-scratch-def.json` |
| Financial Services Cloud households | `core`, `adapters/shared`, `adapters/household` | `config/fsc-scratch-def.json` |

Financial Services Cloud (FSC) comes in two forms. The household sample is for the standard ("core") FSC data model. It does not work with the FSC managed package, whose fields begin with `FinServ__`. See [Adapting to your client model](adapting-to-your-client-model.md).

If you only want to see the screen work, choose Contacts. It needs the least setup, and the walkthrough uses it as the main example.

You can deploy more than one model to the same org. The screen then offers each one in a filter.

## 3. Get an org

Use option A or option B.

### Option A: create a scratch org

1. Log in to your Dev Hub. A browser window opens for the login.

   ```bash
   sf org login web --alias <your-dev-hub-alias>
   ```

2. Create the scratch org.

   For Contacts:

   ```bash
   sf org create scratch --definition-file config/plain-scratch-def.json --alias <your-org-alias> --duration-days 30 --target-dev-hub <your-dev-hub-alias>
   ```

   For Person Accounts or households:

   ```bash
   sf org create scratch --definition-file config/fsc-scratch-def.json --alias <your-org-alias> --duration-days 30 --target-dev-hub <your-dev-hub-alias>
   ```

   Expected result: the command reports that the scratch org was created.

The FSC definition asks for Person Accounts and Financial Services Cloud licenses. If your Dev Hub is not allowed to create orgs with those features, the command fails. Use an existing org that has them instead.

### Option B: use an existing org

1. Check that the org has what your model needs:
   - Contacts: nothing extra.
   - Person Accounts: Person Accounts are enabled.
   - Households: the standard FSC data model. The sample households also need Person Accounts.
2. Log in to the org, giving its login URL.

   ```bash
   sf org login web --alias <your-org-alias> --instance-url <your-org-login-url>
   ```

## 4. Deploy the project

Run the one command for your model.

Contacts:

```bash
sf project deploy start --source-dir force-app/core --source-dir force-app/adapters/shared --source-dir force-app/adapters/contact --target-org <your-org-alias>
```

Person Accounts:

```bash
sf project deploy start --source-dir force-app/core --source-dir force-app/adapters/shared --source-dir force-app/adapters/person-account --target-org <your-org-alias>
```

Households:

```bash
sf project deploy start --source-dir force-app/core --source-dir force-app/adapters/shared --source-dir force-app/adapters/household --target-org <your-org-alias>
```

All three models, in an org created from the FSC definition:

```bash
sf project deploy start --source-dir force-app --target-org <your-org-alias>
```

Expected result: the command ends with a succeeded status and lists the deployed components.

If you deploy `force-app/core` again later, the RetiFlo host goes back to `https://app.retiflo.com`. Repeat step 6 if you use another host.

## 5. Assign permission sets

Do this before you load the sample clients. The new fields are not visible to you, or to the scripts you run, until the permission sets are assigned.

| Permission set | What it gives | Needed for |
| --- | --- | --- |
| `RetiFlo_Sync_User` | The app, its tabs, the stored copies, the API log, and use of the firm key | Everyone |
| `RetiFlo_Sync_Sample_Sources` | The three RetiFlo fields on Contact, which also appear on Person Accounts | Contacts, Person Accounts |
| `RetiFlo_Sync_Household_Source` | The two RetiFlo fields on Account | Households |
| `FinancialServicesCloudExtension` | Access to the FSC household objects. This is Salesforce's own permission set, not part of this project | Households |

These commands assign the permission sets to the user you logged in with.

Contacts or Person Accounts:

```bash
sf org assign permset --name RetiFlo_Sync_User --name RetiFlo_Sync_Sample_Sources --target-org <your-org-alias>
```

Households:

```bash
sf org assign permset --name RetiFlo_Sync_User --name RetiFlo_Sync_Household_Source --name FinancialServicesCloudExtension --target-org <your-org-alias>
```

If you deployed all three models, run both commands. If the second one reports that `RetiFlo_Sync_User` is already assigned, check that the other two were assigned.

Expected result: the command lists each permission set as assigned.

To let a colleague use the screen, assign the same permission sets to them in Setup. These permission sets do not give access to Contacts or Accounts themselves. That access must come from the colleague's profile or another permission set.

## 6. Set the RetiFlo host

The address of RetiFlo is held in a Named Credential, a Salesforce Setup record that stores where to call. It is delivered pointing at `https://app.retiflo.com`. If that is your host, go to step 7.

1. Open the org.

   ```bash
   sf org open --target-org <your-org-alias>
   ```

2. Open **Setup**.
3. In Quick Find, enter `Named Credentials` and open **Named Credentials**.
4. On the **Named Credentials** tab, open **RetiFlo**.
5. Select **Edit**.
6. Replace the URL with `<your-retiflo-host-url>`: only `https://` and the host name, in the same form as `https://app.retiflo.com`. Do not add a path or a final slash. The code adds `/api/crm/v1`, which is the same on every RetiFlo host.
7. Save.

## 7. Issue the firm key and enter it

The key is held in an External Credential, a Setup record that stores how to authenticate. It has one principal (the identity used for the calls) named `Firm_Key`, which every user of the screen shares. The key goes into a parameter of that principal named `ApiKey`.

RetiFlo shows the key only once, so get the Salesforce page ready first. Enter the key in Setup only. Never put it in a file in this project.

### Get Salesforce ready

1. In Setup, open **Named Credentials** again.
2. Select the **External Credentials** tab.
3. Open **RetiFlo**.
4. In the **Principals** section, find `Firm_Key` and choose **Edit** from its actions menu.
5. Add an authentication parameter.
6. For the name, enter `ApiKey` exactly, with a capital A and a capital K.
7. Leave this page open, with the value empty.

Setup labels can differ slightly between Salesforce releases.

### Issue the key in RetiFlo

1. In another browser tab, sign in to RetiFlo as the firm's lead advisor.
2. Open the firm's Billing screen, at `<your-retiflo-host-url>/advisor/firm/billing`.
3. Find the section titled **Systems that add clients for you**.
4. Select **Issue a key**.
5. In **What will use it**, enter a name of up to 80 characters that identifies this Salesforce org. RetiFlo refuses a name that another working key of the firm already uses.
6. Select **Issue the key**.

   Expected result: RetiFlo shows the key, which begins with `rfk_`, and says that it won't be shown again.

7. Select **Copy**. Do not select **Done** or leave the page yet, because the key then disappears for good.

There are no scopes to choose. A scope is a permission attached to a key, and every key gets both that RetiFlo has: `clients:read` and `clients:write`.

### Enter the key in Salesforce

1. Return to the Salesforce page you left open.
2. Paste the key as the value, in the form `rfk_<your key>`. Do not type `Bearer` in front of it: the External Credential adds that.
3. Save.
4. Return to RetiFlo and select **Done**.

Expected result: the section in RetiFlo lists the key with its name, when and by whom it was issued, **Last used** as `Never`, and **State** as `Working`. The list appears only once the firm has issued a key.

### If you need to replace or end the key

Both actions are in the **⋯** menu on the key's row in RetiFlo.

- **Rotate** replaces a key that is lost or due for a change. RetiFlo shows the new key once. Paste it over the old value in Salesforce. The old key keeps working for a grace period, typically 24 hours, and **State** shows when it stops. Rotating again within that period ends the older key at once.
- **Revoke** ends a key immediately. Its row stays in the list as a record.

A key does not expire by age. It works until the lead advisor rotates or revokes it. RetiFlo sends no email or notice when a rotated key is about to stop, so the RetiFlo Sync screen warns you instead. While Salesforce still holds a key that has been rotated, **Test connection** adds a red line that begins `The key Salesforce holds was rotated in RetiFlo` and gives the time it stops working. The line goes away once you have entered the new key.

After you enter a rotated key, select **Test connection** to check it. If the red line is still there, the value you saved is the old key, not the new one. This happens when an earlier key is still on the clipboard or on a RetiFlo page left open from an earlier rotation. Rotate again, copy the key that RetiFlo shows, save it in Salesforce and test once more. Salesforce uses a saved value at once, so there is no need to wait.

## 8. Load the sample clients

Each script creates invented people with email addresses at `example.com`. Some records are wrong on purpose, so that you can see how problems are reported. Each script does nothing if its samples already exist, so it is safe to run twice.

### Choose the advisors first

RetiFlo needs an advisor of your firm for each client. The screen sends the client's **RetiFlo Advisor Email**. When a client has none, it sends the email of the Salesforce user who owns the record. If the email is not that of an advisor of your firm, RetiFlo still creates the client, but with no advisor, and the result on the screen carries a warning that begins `advisor_not_matched`.

Each script has two lines near the top that decide this. Set them before you run the script, and set them the same way in every script you run.

```apex
String ADVISOR_EMAIL = null;
String OWNER_USERNAME = null;
```

- `ADVISOR_EMAIL` is the email an advisor of your firm signs in to RetiFlo with, in single quotes.
- `OWNER_USERNAME` is the username, in single quotes, of a Salesforce user whose email is an advisor's RetiFlo sign-in email.

| You set | Result |
| --- | --- |
| Neither | No client has an advisor email, and you own every record |
| Only `ADVISOR_EMAIL` | Every client has that advisor email |
| Only `OWNER_USERNAME` | No client has an advisor email, and that user owns every client |
| Both | The clients alternate. One has the advisor email. The next has none and is owned by that user |

Setting both tries both ways of naming an advisor. With two advisors, put one in each line.

A scratch org starts with one user. To add a user for `OWNER_USERNAME`, run this with the advisor's email. The command prints the new username.

```bash
sf org create user --target-org <your-org-alias> Email=<advisor-email> LastName=<advisor-last-name>
```

### Run the scripts

Run the script for each model you deployed.

Contacts:

```bash
sf apex run --file scripts/apex/seed-clients.apex --target-org <your-org-alias>
```

Person Accounts:

```bash
sf apex run --file scripts/apex/seed-person-accounts.apex --target-org <your-org-alias>
```

Households:

```bash
sf apex run --file scripts/apex/seed-households.apex --target-org <your-org-alias>
```

| Script | What it creates | Wrong on purpose |
| --- | --- | --- |
| `seed-clients.apex` | An Account named `RetiFlo Sample Clients (Contacts)`, 11 client Contacts and 3 partner Contacts | Nodob Missing, Island Resident, Joint Nopartner, Longstate Spelled |
| `seed-person-accounts.apex` | 6 client Person Accounts and 3 partner Person Accounts | Future Born, Widowed Withpartner |
| `seed-households.apex` | 6 households with 10 members, each member a Person Account | Leaderless Household, Halfpair Household |

Expected result: the command reports that the script ran successfully. The debug log contains a line such as `Created 11 sample clients and 3 partners.`

## 9. Show the RetiFlo fields on the record page (optional)

The project adds fields to Contact and Account but does not change your page layouts for them, so you will not see the new fields when you open a client.

You can see and edit them without changing a layout. The **Contacts** tab has a list view named **RetiFlo Clients**, which also lists Person Accounts. If you deployed the household folder, the **Accounts** tab has one named **RetiFlo Households**. Both show the RetiFlo fields as columns.

You need the rest of this step only to show the fields on the record page itself.

1. In Setup, open **Object Manager**.
2. Open the object for your model: **Contact**, **Person Account**, or **Account** for households.
3. Open **Page Layouts**, then the layout your user sees.
4. Add the RetiFlo fields to the layout:
   - Contact and Person Account: **RetiFlo Filing Status**, **RetiFlo Advisor Email** and **RetiFlo Partner**.
   - Account, for households: **RetiFlo Filing Status** and **RetiFlo Advisor Email**.
5. Save.

If the fields still do not appear on a record, the org's Lightning record page may choose its own fields. Add them there with Lightning App Builder.

**RetiFlo Advisor Email** is the email the advisor signs in to RetiFlo with. When it is blank, a new client is sent with the email of the Salesforce record's owner instead.

## 10. Open the screen and test the connection

1. Open the org.

   ```bash
   sf org open --target-org <your-org-alias>
   ```

2. Open the App Launcher and search for `RetiFlo Sync`.
3. Open the **RetiFlo Sync** app. It has five tabs: RetiFlo Sync, Contacts, Accounts, RetiFlo Clients and RetiFlo API Logs.
4. Stay on the **RetiFlo Sync** tab. The sample clients are listed.
5. Select **Test connection**.

   Expected result: a green line in this form, with your own firm, key name and limits:

   ```text
   Connected to <firm> with key "<key name>" (clients:read, clients:write). Limits: <n> calls a minute, <n> creates a day.
   ```

6. Check that both `clients:read` and `clients:write` appear in the brackets.
7. Note the limits. RetiFlo sets them, and they can change. Typical values are 60 calls a minute for each key, and 500 creates a day for the whole firm across all its keys.
8. For a second confirmation, reload the Billing screen in RetiFlo and find your key under **Systems that add clients for you**. **Last used** is expected to no longer read `Never`. It updates at most once a minute.

Setup is complete. Continue with the [walkthrough](walkthrough.md).

## Troubleshooting

A failed test shows a red line that begins `Connection failed:`, followed by a code and a message. Codes such as `transport_error` come from this project. Codes such as `credential_invalid` come from RetiFlo.

| What you see | Likely cause | What to do |
| --- | --- | --- |
| `transport_error: RetiFlo could not be reached: ...` | The host is wrong or unreachable, the key has not been entered, or you lack `RetiFlo_Sync_User` | Read the rest of the message, then check steps 5, 6 and 7 |
| `http_error: RetiFlo answered HTTP <n> without a readable reason.` | The URL reaches something other than the RetiFlo API, or has an extra path | Check step 6 |
| `response_unreadable: RetiFlo answered HTTP <n> with a body that could not be read.` | The host answered with something other than the API, such as a web page | Check step 6 |
| `credential_missing` or `credential_invalid` | RetiFlo received no key, or one it does not accept | In Salesforce, check that the parameter name is `ApiKey` and that the value begins with `rfk_`, with no `Bearer` and no extra spaces. In RetiFlo, check that the key's **State** does not read `Revoked` and that a rotated key's grace period has not passed. If the key is lost, rotate it as described in step 7 |
| `scope_missing` | The key lacks a scope that the call needs. This is not expected, because every key gets both | Check the scopes that Test connection shows, then contact RetiFlo |
| `firm_inactive` | The firm's RetiFlo subscription is not in force, or the firm is closed | For an open firm, the lead advisor fixes its billing in RetiFlo. Then test again |
| `rate_limited` | The key made too many calls in the last minute | Wait a minute, then try again. When creating clients, the screen waits and tries once more by itself if RetiFlo asks for 90 seconds or less |
| **Systems that add clients for you** does not let you issue a key or see the firm's keys | You are not signed in to RetiFlo as the firm's lead advisor | Ask the lead advisor to issue the key |
| RetiFlo Sync is not in the App Launcher | `RetiFlo_Sync_User` is not assigned | Repeat step 5, then reload the browser page |
| A red error in place of the list, naming a field | The permission set for your model's fields is not assigned | Repeat step 5, then reload the page |
| A red error beginning `Client source` | A registered client source names a class that is not in the org | Deploy the model's folder, or correct the record. See [Adapting to your client model](adapting-to-your-client-model.md) |
| Households is not in the Client model list | `FinancialServicesCloudExtension` is not assigned, the household folder is not deployed, or the org lacks the standard FSC model | Check steps 3, 4 and 5, then reload the page |
| Household members are listed one by one as Person Accounts | The Households option is unavailable to you, so its members are not grouped | Fix the Households option as above |
| Person Accounts is not in the Client model list | Person Accounts are not enabled, or the folder is not deployed | Check steps 3 and 4 |
| `No clients to show.` | Only `core` was deployed, or the sample script was not run | Check steps 4 and 8 |
| The connection works for an administrator but not for another user | The user lacks `RetiFlo_Sync_User`, or lacks access to Salesforce's User External Credentials object (to be confirmed) | Check both |
