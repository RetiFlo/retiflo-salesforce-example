# RetiFlo CRM example for Salesforce

RetiFlo is a retirement planning web app with an API for CRM systems. This project is a working example of a Salesforce CRM that uses that API.

Its RetiFlo Sync screen lists a firm's Salesforce clients. From it, a user can create clients in RetiFlo, see which details differ between the two systems, choose the correct value and apply it to the system that is out of date. A user can also send invitations, withdraw clients, and link clients that were added in RetiFlo to Salesforce records. Salesforce makes every call, and each one is logged.

## What it is not

This is sample code for a Salesforce admin or developer to deploy, try and adapt. It is not an installable package, and it is not supported production code. It has passed automated tests against mocked responses. Only part of it has been run against a live RetiFlo: the connection test, creating clients, refreshing and linking. Try it in a scratch org or sandbox, not in production.

## Documentation

1. [Trial setup](docs/trial-setup.md): get the code, deploy the project, connect it to RetiFlo and load sample clients.
2. [Walkthrough](docs/walkthrough.md): try each feature, step by step.
3. [Adapting to your client model](docs/adapting-to-your-client-model.md): use it with the way your firm holds clients.

## Folder layout

| Folder | Contents |
| --- | --- |
| `force-app/core` | The API client, sync logic, screen, app, stored copies, API log, a refresh that can be scheduled, and credentials setup |
| `force-app/adapters/shared` | Contact fields and helper classes used by the samples |
| `force-app/adapters/contact` | Sample for clients held as Contacts |
| `force-app/adapters/person-account` | Sample for clients held as Person Accounts |
| `force-app/adapters/household` | Sample for Financial Services Cloud households (standard data model) |
| `config` | Scratch org definitions |
| `scripts/apex` | Scripts that create fictitious sample clients |
| `docs` | The documents listed above |

Deploy `core`, `shared` and the folder for your own model. The RetiFlo API key is entered in Salesforce Setup and must never be stored in this project.

## License

Released under the [MIT License](LICENSE). You may copy, change and use this code, including in your own products.
