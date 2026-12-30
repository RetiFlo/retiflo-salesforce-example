# Adapting to your client model

The project reads clients through a **client source**: an Apex class that turns your Salesforce records into a common shape, called a profile, and writes corrected values back. The rest of the code works only with profiles. To support your own way of holding clients, you change or add a client source and leave `force-app/core` alone.

If you have not tried the sample yet, start with the [trial setup](trial-setup.md).

## How the three samples decide

| Question | Contacts | Person Accounts | Households |
| --- | --- | --- | --- |
| Class | `RetiFloContactClientSource` | `RetiFloPersonAccountClientSource` | `RetiFloHouseholdClientSource` |
| Which record's id is sent to RetiFlo | The Contact | The Person Account | The household Account |
| Primary person | The Contact | The Person Account | The active member with `IsPrimaryMember` set |
| Partner | The Contact in `RetiFlo_Partner__c` | The person in `RetiFlo_Partner__pc` | Another active member whose `Roles` include spouse, partner or domestic partner |
| Filing status | `RetiFlo_Filing_Status__c` on the Contact | `RetiFlo_Filing_Status__pc` | `RetiFlo_Filing_Status__c` on the household Account |
| Advisor | `RetiFlo_Advisor_Email__c` on the Contact | `RetiFlo_Advisor_Email__pc` | `RetiFlo_Advisor_Email__c` on the household Account |

Fields ending in `__pc` are Contact fields as they appear on a Person Account.

These rules apply to all three:

- **Advisor.** If the advisor field is blank, a create sends the record owner's email. A comparison does not use that fallback: a blank field counts as different from any advisor RetiFlo holds.
- **State.** The state comes from the person's mailing address. If State and Country picklists are on, the state code is used.
- **Filing status values.** The samples store and send `single`, `married_filing_jointly`, `married_filing_separately`, `head_of_household` or `qualifying_surviving_spouse`.

These rules decide who is listed:

- A Contact or Person Account that is only someone's partner is not listed as a client.
- In an org with FSC households, a member of a household is not listed separately while the Households source is available.
- A household is an Account that has a `PartyRelationshipGroup` record of type `Household`. Members who are neither the primary person nor the partner, such as children, are not sent.

These rules apply when RetiFlo's values are written to Salesforce:

- If RetiFlo has a partner and Salesforce does not, a new person record is created and connected.
- If RetiFlo has no partner and Salesforce does, the person stops being recorded as the partner. No person record is deleted, and a household member stays in the household.
- A blank last name is never written, because Salesforce requires one.

## Register a client source

A source is registered by a record of the custom metadata type **RetiFlo Client Source** (`RetiFlo_Client_Source__mdt`).

| Field | Purpose |
| --- | --- |
| Label | The name shown under **Client model** on the screen |
| Name (`DeveloperName`) | The source's internal name, stored with each copied client |
| Active (`Active__c`) | Whether the source is used |
| Apex Class (`Apex_Class__c`) | The class to use |
| Sort Order (`Sort_Order__c`) | The order on the screen, and the order in which sources are asked about an id. The samples use 10, 20 and 30 |

To add or change a registration in Setup:

1. In Quick Find, enter `Custom Metadata Types` and open **Custom Metadata Types**.
2. Next to **RetiFlo Client Source**, select **Manage Records**.
3. Create a record, or edit an existing one.
4. Save.
5. Reload the RetiFlo Sync page.

You can also keep the record in source. Copy `force-app/adapters/contact/main/default/customMetadata/RetiFlo_Client_Source.Contact.md-meta.xml`, rename it and change its values.

To hide a sample you do not use, clear **Active** on its record.

If an active record names a class that does not exist or is not a client source, the whole screen shows an error, not only that source. Deploy the class before you register it.

## Write your own client source

1. Copy the sample class closest to your model, and give the copy a new name.
2. Change what is read. In the Contact sample this is `query()` and `toProfile()`.
3. Change what is written, in `save()`.
4. Copy the sample's test class and change it to match.
5. Create a permission set that gives users access to any fields you read or write. The samples read and write with the user's own permissions, so a missing permission causes an error.
6. Deploy the class, its test and the permission set.
7. Register the class as described above.
8. Clear **Active** on the sample source that you replaced.

The class must implement the four methods of the `RetiFloClientSource` interface:

| Method | What it must do |
| --- | --- |
| `isAvailable()` | Return false if the org or the user lacks what the model needs. The source is then left out without an error |
| `listProfiles(maxRows)` | Return the clients to list, in a stable order by name, up to `maxRows` |
| `getProfiles(externalIds)` | Return the clients with these ids. Skip an id that is not yours without an error, because every source can be asked about every id |
| `save(desired, fields)` | Write only the named fields to the records behind the client |

Keep these points in mind:

- The id you use as `externalId` must stay the same for the life of the client. RetiFlo knows the client by it.
- Set `contactId` and `accountId` on the profile if you can. They link the stored copy to your records.
- If your firm already has a field for filing status or advisor, read that field instead of the sample field. Convert your filing status values to the five listed above, and convert them back in `save()`.
- If you replace the household source and register it under a name other than `Household`, change the `HOUSEHOLD_SOURCE` constant in `RetiFloHouseholdMembers` to match. Otherwise, household members may also be listed as separate clients.

## FSC managed package

This mapping has not been built or tested. It is a starting point for a firm whose Financial Services Cloud is the managed package, with fields that begin with `FinServ__`. It comes from the header of `RetiFloHouseholdClientSource`.

| Item | Standard FSC (the sample) | Managed package |
| --- | --- | --- |
| What marks a household | An Account with a `PartyRelationshipGroup` of type `Household` | An Account of the Household record type, with no group record |
| Primary member | `IsPrimaryMember` on `AccountContactRelation` | `FinServ__Primary__c` on `AccountContactRelation` |
| Everything else, including members and `Roles` | `AccountContactRelation` | The same shape |

To try it, copy the household class and change:

1. `PRIMARY_FLAG`, to `FinServ__Primary__c`.
2. `loadHouseholdIds()`, to select household Accounts by record type and return their own ids (to be confirmed: the record type's API name in your org).
3. `isAvailable()`, which now requires `PartyRelationshipGroup` and would report the source as unavailable.
4. `RetiFloHouseholdMembers.contactIds()`, in the shared folder, which also queries `PartyRelationshipGroup`.

Check that the values in your org's `Roles` field match those in `PARTNER_ROLES`, and change that constant if they do not.
