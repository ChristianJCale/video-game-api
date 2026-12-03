# Design Decisions: Final Project

Recorded Nov 16, 2026. Last updated Dec 3, 2026. Final project due Dec 4, 2026 (target submission Dec 3).
No decisions are still marked **proposed**. The tables below show the current state; the dated updates at the end record how each decision was made and what was built.

## Core architecture

| Area | Decision | Reason |
|---|---|---|
| Storage | Azure SQL Database | Recommended by the requirements; gives database performance metrics for the dashboard |
| SQL access | Function App managed identity (Entra auth), no database password | Removes a secret; fits the Key Vault and least-privilege story. Verified on Azure Nov 22 |
| Record ID | UUID primary key, preserved from the midterm | Stable identifier; professor feedback |
| Compute | Existing midterm Function App (Flex Consumption) and resource group | Fewer moving parts |
| Secrets | Azure Key Vault (`kv-videogames-cc-001`, secret `api-key`), Azure RBAC | Easier to explain least privilege than access policies |
| Key retrieval (API) | `DefaultAzureCredential` with a 60-second cache | Rotated key takes effect without redeploying |
| Key retrieval (workflow) | Logic App system-assigned managed identity, "Key Vault Secrets User" role | Required; least privilege |

## API

| Area | Decision |
|---|---|
| Endpoints | `GET/POST /api/games`, `GET/PUT/DELETE /api/games/{id}`, `PATCH /api/games/validate` |
| Auth header | `x-api-key` on every endpoint |
| Date handling | `releaseDate` validated as a real `YYYY-MM-DD` date |
| Error responses | 401 missing or wrong key; 404 unknown or non-UUID id; 503 database unavailable; generic 500 for anything else |

### Schema

`id` (UUID, PK), `title`, `developer`, `releaseDate`, `price` (decimal), `upcoming` (bool, default false), `isFree` (bool, default false), `validatedOn` (nullable UTC timestamp), `imageUrl` (nullable)

### Validation rules

1. `releaseDate` after today (UTC) sets `upcoming = true`.
2. `price == 0` sets `isFree = true`.

- Flags are set both ways (true when the condition holds, false otherwise) so they cannot go stale.
- `updatedCount` counts only games whose stored flag values actually changed, so a second run returns 0.
- `validatedOn` is set on every game evaluated.
- Response: `{ "updatedCount": n, "timestamp": "<UTC ISO 8601 with Z>" }`

## Automation and monitoring

| Area | Decision |
|---|---|
| Logic App trigger | Manual ("When an HTTP request is received", started with Run trigger) |
| Logic App plan | Consumption (confirmed Nov 25). Standard has a fixed hosting cost and nothing in the requirements needs it |
| Workflow | Trigger, Key Vault "Get secret", HTTP `PATCH /api/games/validate` with the secret as `x-api-key`, then two parallel branches: a success email, and a failure email followed by a Terminate action |
| Notification | Office 365 Outlook "Send an email (V2)" using the school account. Success email carries `updatedCount` and `timestamp`; failure email carries the run ID and UTC time, never the HTTP response |
| Failure handling | The failure branch runs after the HTTP action has failed or timed out, and ends with Terminate (status Failed, code `ValidationFailed`) so a handled failure still counts as a failed run |
| Secrets in run history | Secure Inputs and Secure Outputs on the Get secret and HTTP actions |
| Custom events | `ValidationTriggered`, `ValidationCompleted`, `GameCreated`, `GameMarkedUpcoming`, `GameMarkedFree` (replace `GameArchived`) |
| Event granularity | One event per game per flag that turns on, with game ID and rule name as properties |
| Logging | Structured key-value properties via `logging`, sent to Application Insights |
| Alert | Failed requests above a threshold in a 5-minute window: more than 3 failed requests, checked every minute over a 5-minute lookback. Emails the school address through action group `ag-videogames-email` (see Nov 28) |

## Dashboard: `FinalProject-ChristianCale`

A new dashboard separate from the earlier `Cloud Cost Monitor` dashboard, which belongs to a previous lab and points at resources that no longer exist.

| Category | Tile |
|---|---|
| API Health | Request volume, failures, and response time |
| Storage | Azure SQL free amount remaining (min), the free monthly vCore-second allowance |
| Security | Key Vault service API hits |
| Automation | Logic App runs succeeded vs. failed |
| Cost | Cost analysis view scoped to `rg-videogames-dev` |
| Custom | KQL chart of validation runs per day (series `Runs`) |

The dashboard time range is **Past 30 days**, so the Nov 22 onward test activity stays visible (see Dec 3). The cost tile shows the current month, and the KQL tile has its own query time range. The dashboard is published to `rg-videogames-dev` and shared read-only (see Nov 28).

## Governance features (for the report)

1. API key management: rotation without editing the workflow. Tested Nov 27 (see below).
2. Diagnostic logging: tracing a failed validation run. Tested Nov 27 with a forced failure (see below).

## Extras

| Extra | Status | Decided |
|---|---|---|
| OpenAPI spec | Committed; includes `PATCH /games/validate` and the 503 response | Nov 16 |
| Azure Policy (audit-only: required tags, allowed regions) | **Built**: three assignments on `rg-videogames-dev`, enforcement off (see Dec 2) | Nov 16 |
| Frontend with game images (`imageUrl` only) | **Kept**: built and tested Nov 29, runs locally | Nov 22 |
| Cost Management budget and tile | **Committed** | Nov 25 |
| Defender for Cloud | **Kept** (free tier only). Dropped on Nov 25 because no recommendations had appeared; revisited Dec 3 when one showed up (see Dec 3) | Nov 25, revisited Dec 3 |

Hard cutoff for any unfinished extra: Nov 29.

## Repository and deliverables

- Same GitHub repo, work on the `final-project` branch, merged before submission. The midterm is preserved at tag `midterm-submission`.
- Azure DevOps used for work items; commits reference them as `AB#<id>`.
- Deployment artifacts: the SQL scripts (`sql/schema.sql`, `sql/grant_managed_identity.sql`), the function configuration files (`host.json`, `requirements.txt`, `.funcignore`) and the documented publish command. Bicep files were planned on Nov 16 and cut on Nov 30 (see Nov 30).
- Report written in Google Docs, exported to Word or PDF for submission.
- Slides due the same day as the project.

## Update: Nov 22, 2026

### Implemented
- Azure SQL with managed-identity access (no database password), verified on Azure.
- UUIDs stored as UNIQUEIDENTIFIER and returned lowercase. `GET /api/games/{id}` added.

### Behavior decisions
- A non-UUID id returns 404, the same as an unknown id (midterm contract preserved).
- Database unreachable returns 503; any other unexpected error returns a generic 500 (details only in logs).
- PUT: `imageUrl` is optional (omit = keep, null = clear). `upcoming`, `isFree` and `validatedOn` are server-managed.
- Validation: strict YYYY-MM-DD dates; price at most 2 decimal places and at most 99,999,999.99.

### Extras
- Frontend: GO as a scoped stretch (imageUrl only, no Blob uploads), build window Nov 29, hard cutoff Nov 29.
- Azure Policy: audit-only assignments for required tags and allowed regions.

## Update: Nov 24, 2026

### Confirmed
- Flags are set both ways, so `upcoming` and `isFree` cannot go stale.
- Custom events `GameMarkedUpcoming` and `GameMarkedFree` replace `GameArchived`.

### Implemented: `PATCH /api/games/validate`
- One atomic `UPDATE ... OUTPUT` statement evaluates every game; the OUTPUT clause returns old and new flag values so changes are detected without a second query.
- "Today" is the UTC date. A game released today is not upcoming.
- `updatedCount` counts games, not flags: a game that gains both flags in one run counts once.
- `validatedOn` is `DATETIME2(0)`, so the run time is truncated to whole seconds, and the stored value equals the `timestamp` in the response.
- Flags only refresh when validation runs. Editing a price or release date with PUT leaves the old flags until the next run.
- Auth runs first; an unauthenticated request never reaches the database.

### Telemetry
- Application Insights through OpenTelemetry (`telemetryMode: OpenTelemetry` in host.json, `azure-monitor-opentelemetry`, and the events extension). The `logging.applicationInsights` block was removed from host.json because it does not apply in this mode.
- Custom events: `ValidationTriggered`, `ValidationCompleted` (evaluated, updatedCount, timestamp), `GameCreated`, and one `GameMarkedUpcoming` or `GameMarkedFree` per game when a flag turns on (properties: gameId, rule).
- A flag turning off is logged (`game_flag_changed ... flagValue=False`) but does not raise an event.
- Structured logs: `validation_triggered`, `game_flag_changed`, `validation_completed`, `game_created`, written as key=value text with the same keys as custom dimensions.
- Database calls run inside a client span (`db.system = mssql`) so they can appear as SQL dependencies.
- Failure evidence comes from the failed request (503 or 500) plus the logged exception; no separate failure event.

## Update: Nov 25, 2026 (decision day)

### Correction
- The Key Vault name in the original decision table was wrong. The vault is `kv-videogames-cc-001`, matching the README and the Function App's `KEY_VAULT_URL` setting.

### Implemented: database connection reliability
- A paused serverless database rejects the first connection with error 40613 ("not currently available"). The original retry only caught `pyodbc.OperationalError`, but this error arrives as the base `pyodbc.Error`, so nothing retried and the API returned a 500.
- `db.py` now catches `pyodbc.Error` and retries when the error is an `OperationalError` or its message carries a known transient code (40613, 40197, 40501, 49918, 49919, 49920): up to 4 attempts, 15 seconds apart. Other errors are raised straight away.
- `repository._transaction` now turns any connection failure into `DatabaseUnavailableError`, so the API answers 503 instead of 500. A firewall block (40615) also returns 503; the log shows which cause it was.
- Known limit: a cold first request can take several minutes in the worst case. Wake the database before demos and Logic App runs.

### Implemented: deployment
- The first deploy of the validate code from the VS Code zip left the host unable to read `host.json` ("Permission denied" at `/home/site/wwwroot/host.json`), so every request returned 503 "Function host is not running". The deploy log had warned "Zip permission validation failed".
- Fixed by making the files readable (`chmod 644`) and publishing with `func azure functionapp publish func-videogames-dev-001`, which also prints the full build log.
- `.funcignore` was updated to keep `__pycache__/`, `*.pyc`, `scripts/` and `validate_tests.sh` out of the deploy package. The Nov 30 check found `scripts/` was not actually listed yet; it was added in the Dec 2 commit.
- `scripts/validate_tests.sh` (18 checks) tests `PATCH /games/validate` against the deployed API, next to `scripts/azure_crud_tests.sh`.

### Implemented: Logic App (Consumption plan, confirmed)
- Name `logic-videogames-validate-001`, in `rg-videogames-dev`, tagged like the other resources.
- System-assigned managed identity with the **Key Vault Secrets User** role on `kv-videogames-cc-001`.
- Workflow: manual HTTP trigger, then Key Vault **Get secret** (`api-key`, managed identity connection), then **HTTP** `PATCH` to `/api/games/validate` with header `x-api-key` set to the secret's Value, then **Send an email (V2)** with `updatedCount` and `timestamp` from the response.
- Secure Inputs and Secure Outputs are on for Get secret and HTTP, so the key never appears in run history.
- Email connector: **Office 365 Outlook**, not Outlook.com. The Outlook.com connector signs in at `login.live.com`, which only accepts personal Microsoft accounts and rejects the school address.
- Draft test runs succeeded (3:56 PM and 3:58 PM); the workflow was published at 4:01 PM.
- The trigger's callback URL is treated as a secret and kept out of screenshots and the repository.
- Known limit: outbound HTTP calls from a Consumption Logic App time out at about 2 minutes, which a cold database can exceed. The database is woken first.

### Decision: Cost Management committed
- Budget on `rg-videogames-dev`, monthly, with an email alert to the school address at 80% of actual cost. Email recipients only; no action group.
- A cost analysis view scoped to `rg-videogames-dev` is pinned to the dashboard.
- The existing subscription-level `CostLabBudget1` is left alone. It is a leftover from an earlier lab: it covers the whole subscription, has no alert recipients, and its 80% alert points at an action group that does not exist.
- Cost data lags 8 to 24 hours, so the tile may look empty at first.

### Decision: Defender for Cloud dropped (reversed Dec 3, see below)
- Checked in Environment settings: the free **Foundational CSPM** plan is on and covers the subscription. Defender CSPM, Servers, App Service and the other paid plans are off and stay off.
- Recommendations showed no findings (0 critical, high, medium and low) at the time of the check, and no filters were hiding results.

### Dashboard
- New dashboard `FinalProject-ChristianCale`. The older `Cloud Cost Monitor` dashboard is left unchanged and not used.
- Tiles are pinned from each resource's own Metrics or Logs page so each keeps the right scope.

## Update: Nov 27, 2026

### Implemented: Logic App failure path
- The failure email is a parallel branch after the HTTP action, not a step after the success email, so each outcome has its own path.
- Run after is set to **has failed** and **has timed out** only. It never runs when the HTTP call succeeds.
- Email subject `Video Game API validation FAILED`. The body holds the run ID (`workflow()['run']['name']`), the UTC time (`utcNow()`) and a pointer to the run history and Application Insights. It does not include the HTTP response: Secure Outputs hides it, and a failed call should not be mailed around.
- A **Terminate** action follows the failure email (status Failed, code `ValidationFailed`, message `PATCH /games/validate failed`). Without it the run ends as Succeeded because the failure was handled, and the dashboard's "Runs Failed" tile would miss it.
- The HTTP action retries 5xx responses by default, so the failure email arrives a few minutes after the failure, not immediately.

### Tested: key rotation (governance feature 1)
- Rotated the `api-key` secret in Key Vault by creating a new secret version. No code, app setting or Logic App change, and no redeploy.
- After the 60-second cache window, the old key was rejected with 401 and the new key was accepted with 200.
- The published Logic App ran again with no edits and still reached the API, because Get secret reads the current secret version on every run.
- The `api_key_refreshed secretVersion=...` log line in Application Insights shows the version change. It logs the version ID, never the value.
- The person rotating the key needs a data-plane role that can write secrets (Key Vault Secrets Officer). The Function App and Logic App identities keep read-only Secrets User.
- Neither key was printed: values were held in shell variables and `az ... --query id` was used instead of echoing the secret.

### Tested: forced failure (governance feature 2)
- Method: set the Function App's `SQL_DATABASE` setting to a database name that does not exist, then call `PATCH /games/validate` directly and through the Logic App.
- Chosen over a wrong API key because a bad key only produces a 401 with nothing behind it. A bad database name produces a 503, a logged exception and a failed SQL dependency, so one failure can be traced end to end.
- Restored `SQL_DATABASE=sqldb-videogames` straight afterwards, confirmed with a `GET /games` returning 200, and ran the Logic App once more for a green published run.
- Changing app settings with `az` is done with `-o none`: without it the command prints every app setting, including the storage connection string.

### Evidence captured in Application Insights
- **Live Metrics** while `validate_tests.sh` ran, showing request rate and sample telemetry.
- **Custom event:** `customEvents` rows for `ValidationTriggered`, `ValidationCompleted` and the per-game `GameMarked...` events, with their custom dimensions.
- **Failed request:** `requests` filtered to `success == false`, then the whole operation joined by `operation_Id` across requests, dependencies, exceptions and traces, which traces one failed validation run from request to database error.
- **SQL dependency:** `dependencies` rows for the `azure-sql` client span (`db.system = mssql`), successful during normal runs and failed during the forced failure.
- **Logic App:** the failed run (HTTP red, failure email green, Terminate shows Failed), the failure email, and a later green published run.

### Still open
- Pin the remaining dashboard tiles and the cost view to `FinalProject-ChristianCale`; confirm the resource-group budget has its email recipient.
- Confirm the README covers `PATCH /games/validate`, the new fields, the 503 response and telemetry.
- Frontend stretch: build window Nov 29, hard cutoff Nov 29.
- Open a pull request from `final-project` before Dec 3 and merge it, so the linked work items close.
- Report and slides.

## Update: Nov 28, 2026

Dashboard, failed-requests alert and budget day. All three were built and tested.

### Implemented: dashboard `FinalProject-ChristianCale`
- This is the first build. The Storage tile, the Custom tile and the 3-day time range below were changed later; the current state is in the Dashboard table above and the Dec 3 update.
- Each tile is pinned from its own resource page, with the time range set to the last 3 days so the Nov 25 to 27 activity and the alert test are visible.
- **API Health:** Application Insights metrics *Server requests*, *Failed requests* and *Server response time*.
- **Storage:** `sqldb-videogames`, *CPU percentage* (average). The database was woken first with `GET /games`, because a paused serverless database reports no data.
- **Security:** `kv-videogames-cc-001`, *Total Service API Hits* (count).
- **Automation:** `logic-videogames-validate-001`, *Runs Succeeded* and *Runs Failed* (count) on one tile.
- **Custom:** one KQL chart over the last 3 days that combines custom events (by name) with failed requests, stacked by hour.
- **Cost:** cost analysis scoped to `rg-videogames-dev`. Cost data lags 8 to 24 hours, so this tile fills in late.
- **Sharing:** the dashboard is published to `rg-videogames-dev` and shared read-only. The instructor gets Reader on the published dashboard and on the resource group, because tile data comes from the underlying resources. Fallback if the instructor cannot sign in to the tenant: screenshots plus the exported dashboard JSON.

### Implemented and tested: failed-requests alert
- Action group `ag-videogames-email` (display name `VGAlerts`) sends email to the school address, in `rg-videogames-dev`, with the same tags as the other resources.
- Rule `alert-videogames-failed-requests` on Application Insights: more than 3 failed requests, evaluated every 1 minute over a 5-minute lookback, severity 2. Rule type: **metric alert** on the *Failed requests* signal. The log-search fallback was not needed: the bad-key test fired the alert, so 401s are recorded as failed requests.
- Trigger: eight requests with a wrong key against `GET /games`. A wrong key is rejected by the auth check with a 401 and never reaches the database, so the test is fast and avoids a cold-start wait. (The Nov 27 forced failure with a bad database name remains the method for tracing a failure end to end.)
- Result: the alert fired and the alert email arrived. Screenshots captured of the rule settings, the Fired alert and the email.

### Implemented: budget
- `budget-videogames-dev` on `rg-videogames-dev`: monthly, starting Nov 1, **$15** amount, alert at 80% of **actual** cost (**$12**) to the school address, no action group.
- The alert is not expected to fire at this spend, so the evidence is a screenshot of the budget settings with its recipient. This also closes the Nov 27 item about the budget's email recipient.
- `CostLabBudget1` is still left alone (see Nov 25).

### Still open
- Confirm the README covers `PATCH /games/validate`, the new fields, the 503 response and telemetry.
- Frontend stretch: build window Nov 29, hard cutoff Nov 29.
- Nov 30: README and API reference, `local.settings.example.json`, Bicep files (check with what-if), architecture diagram, secrets scan, Azure Policy compliance screenshot.
- Open a pull request from `final-project` before Dec 3 and merge it, so the linked work items close.
- Report and slides.

## Update: Nov 29, 2026 (hard cutoff day)

### Decision: frontend kept
- All eight frontend tests passed against the Azure URL, so under the cutoff rule it stays in the project.

### Implemented: frontend (`frontend/index.html`)
- One self-contained page. The API key is pasted into the page and kept in memory only; it is never stored and is gone when the tab closes.
- Lists games as cards with cover images (`imageUrl` only, no Blob uploads), with an add, edit and delete dialog and **Upcoming** and **Free** badges. A missing or broken image falls back to a coloured tile with the game's initials.
- Runs locally with `python3 -m http.server 8000` at `http://localhost:8000`. It is **not hosted**: a hosted page would add a storage resource, more tags and region-policy checks, for little gain. Because the address is the same on every machine, it also works on the instructor's computer.
- `frontend/` is meant to be listed in `.funcignore` so it is not part of the deploy package. The Nov 30 check found it was not yet listed; it was added in the Dec 2 commit.

### Implemented: CORS
- A browser page can only call the API if the API allows the page's address. The Function App allows exactly `http://localhost:8000`, with no wildcard.
- The change was made on the live app, so it is recorded in the README's deployment section (with the `az functionapp cors add` command).

### Tested: frontend
1. A wrong key shows a rejected-key message.
2. The real key loads the games.
3. Add a game with an image.
4. Add a game without an image (coloured tile).
5. Add a game with a broken image address (falls back to the coloured tile).
6. Edit a game (price change, then clearing the image).
7. Delete a game, with a confirmation prompt.
8. Validation badges: a game with a future date and a game priced at 0 show no badges until a validation run, then **Upcoming** and **Free** appear after reloading. This is also the before-and-after story for the slides.

## Update: Nov 30, 2026

### Drafted
- **README** rewritten to cover `PATCH /games/validate`, the server-managed fields, the 503 response, telemetry, the Logic App, governance, tests, deployment and the frontend.
- **`docs/api-reference.md`**: one section per endpoint, with field rules and error messages taken from the code.
- **`local.settings.example.json`** with placeholders only; the README tells the reader to copy it and fill in three values.
- **`sql/grant_managed_identity.sql`** records the database-user step for the Function App's managed identity, which is T-SQL, not an Azure resource setting.
- **Architecture diagram** drawn (Mermaid version in the README, image for the report), redrawn with a label on every connection, as the report requires.


### Repository check
- The repository root is the `dev` folder. The layout matches the README: `docs/`, `frontend/`, `scripts/` and `sql/`. The decisions log is at `docs/decisions.md`.
- There is **no `.github` folder**, so the project has no GitHub Actions workflow. It is deployed with `func azure functionapp publish`, and the deployment artifacts are the ones listed under Repository and deliverables.
- `.gitignore` already ignores `local.settings.json` (confirmed with `git check-ignore`), along with `.venv`, `.python_packages`, `.DS_Store` and `__pycache__`.
- `.funcignore` did not yet exclude `scripts/`, `frontend/`, `docs/` or `sql/`, so the README's statement about it was not true. These entries are added (see Still open).
- A scan of the current files found no keys, passwords, connection strings, email addresses or subscription IDs. The frontend keeps the key in memory only. The history scan is still open.

### Still open
- Move `api-reference.md` into `docs/` and `grant_managed_identity.sql` into `sql/`. `local.settings.example.json` stays in the root. Commit them with the new README and `docs/decisions.md`.
- Add `scripts`, `frontend`, `docs`, `sql`, `__pycache__` and `.DS_Store` to `.funcignore`. No redeploy is needed: it only affects the next publish.
- Secrets scan of the git history, including the `midterm-submission` tag, which used an `API_KEY` setting: `git log --all --oneline -S'API_KEY'` and a count of `x-api-key` lines with a literal value. Rotate the Key Vault secret if the count is above 0.
- Azure Policy compliance screenshot.
- Save the architecture diagram for the report.
- Open a pull request from `final-project` before Dec 3 and merge it, so the linked work items close.
- Dec 1: report (no new features). Dec 2: slides and redacted screenshots. Dec 3: submission checklist.

## Update: Dec 2, 2026

### Implemented: Azure Policy evidence (extra)
- Three assignments at `rg-videogames-dev` scope: **Require environment tag**, **Require project tag** and **Allowed locations - Central US**. Together they are the "required tags and allowed regions" extra.
- Compliance page, scope set to the resource group. All three show **Non-compliant** and nothing was blocked: 4 resources lack the `environment` tag, 3 lack `project`, and 1 resource is outside Central US. Last evaluated 12/1/26, 2:46 PM.
- The one resource outside Central US is the action group `ag-videogames-email`, which is in West US. The alert rule and the smart-detection action group are compliant.
- **Enforcement:** all three assignments are set to **DoNotEnforce**. Allowed locations has the allowed list `["centralus"]`; its detail page still lists the effect as Deny, because that is the policy's default effect. With enforcement off, violations are reported and nothing is blocked, which is why the West US action group could be created.
- Wording for the report: the policies are audit-only **because enforcement is turned off**, not because the effect is Audit.
- Evidence captured: the compliance overview filtered to `rg-videogames` (top bar cropped), the Allowed locations drill-down naming `ag-videogames-email` with the reason, and the assignment's Basics page showing DoNotEnforce.
- Azure Policy is an extra. The two governance features for the report remain API key management and diagnostic logging (Nov 27).

### Implemented: repository and secrets check
- The documentation commit is on `final-project` and pushed. It was first pushed as `ab78f9d` and then amended to carry `AB#13`, so its hash changed. It adds `docs/api-reference.md`, `sql/grant_managed_identity.sql` and `local.settings.example.json`, and updates the README, `docs/decisions.md` and `.funcignore`.
- Work item 13 covers the README, API reference and settings example.
- The history before that commit has four commits: `7da1e61` (initial), `26341d6` (the `midterm-submission` tag, also `main`), `9dbc3b5` (API key read from Key Vault) and `f49024f` (README documents `PATCH /games/validate`, `AB#7`).
- History scan: `git log --all -p | grep -cE 'x-api-key: [A-Za-z0-9]{12,}'` printed **0**. No `x-api-key` line with a real-looking value appears in any commit, including the midterm tag.
- The pattern misses short test keys and other formats, so the two midterm commits were also checked by hand with `git grep -nI 'API_KEY' 7da1e61 26341d6`. No real key value was found. Nothing needs rotating.
- The architecture diagram is saved as an image for the report.

### Implemented: README final pass
- The Governance section now names the three Policy assignments and says enforcement is off.
- The repository layout now lists `requirements.txt` and `local.settings.example.json`.

## Update: Dec 3, 2026

Dashboard reconciled with what is pinned, then the README and this log were checked against the code.

### Changed: dashboard `FinalProject-ChristianCale`
- **Time range:** the dashboard filter is now **Past 30 days** (it was 3 days). A 3-day range no longer reaches the Nov 25 to 27 test activity, and the requirements ask for a range that includes it.
- **Storage:** `sqldb-videogames` *Free amount remaining* (min) replaces *CPU percentage*. It is the free vCore-second allowance left for the month; the chart starts at 100k and the tile shows 79.42k.
- **Custom:** the KQL tile on `appi-videogames-dev` now charts validation runs per day (series `Runs`, Nov 25 to 28) instead of the hourly stacked chart of custom events and failed requests.
- **Layout:** the tiles are arranged in two rows so one screenshot shows the dashboard name and all five required categories, plus the cost tile.
- **Current tiles:** API Health (*Server requests*, *Failed requests*, *Server response time* for `appi-videogames-dev`), Storage (above), Security (`kv-videogames-cc-001` *Total Service API Hits*), Automation (`logic-videogames-validate-001` *Runs Succeeded* and *Runs Failed*), Custom (above), and Cost (accumulated cost for `rg-videogames-dev` with the $15 budget line).

### Checked: README and decisions against the code
- Matches the code: the 60-second key cache, the endpoints, status codes and error messages, the field rules, both validation rules and the `updatedCount` definition, the custom events and log line names, the `azure-sql` dependency span, the 18 checks in `validate_tests.sh`, the frontend behavior and the settings names.
- Corrected in the README: the dashboard bullet (storage metric, time range, custom tile); the architecture diagram (the budget emails directly, not through the action group; the dashboard is fed by SQL, Key Vault and the Logic App as well as Application Insights; every connection now has a label); and the deployment steps, which now include running `sql/schema.sql`.
- Corrected in this log: the Dashboard table and time range, the event granularity wording, the `db.py` retry description, the `.funcignore` statements on Nov 25 and Nov 29, and a missing Nov 30 entry for the Bicep decision.
- Not checkable from the code files: Azure resource settings (roles, firewall, CORS, Logic App, alert, budget, policy), `.funcignore`, `.gitignore`, git history and commit hashes.

## Update: Dec 3, 2026 (afternoon)

Final check of the report against this log and the README. Decisions that changed or were confirmed:

### Changed: Defender for Cloud is back in as an extra
- On Nov 25 the check showed no recommendations, so the extra was dropped under the cutoff rule. A recommendation has since appeared, so it is documented in the report (section 7.4).
- Recommendation: **Key vaults should have deletion protection enabled**, on `kv-videogames-cc-001`. The portal shows risk level "Not evaluated" and status "Unassigned", scope Azure for Students.
- Still the free Foundational CSPM plan only. No paid Defender plan is turned on.
- **Not remediated, on purpose:** the fix is purge protection, which cannot be undone once enabled, and a deleted vault's name stays reserved for the retention period (the same reason it was skipped when the vault was created on Nov 23). The report records the recommendation as the evidence.

### Confirmed
- Azure DevOps project `video-game-api-final`. Work items are on the Sprint 2 taskboard (Nov 23 to Nov 29) and the stories shown are in the Closed state. Commits reference them as `AB#<id>`; the documentation commit uses `AB#13`.
- The pull request from `final-project` has been merged, so the repository's default branch holds the final code and the review link in the report points to it.
- The instructor has Reader on the published dashboard and on `rg-videogames-dev` (see Nov 28). The report now says so.
- Report time convention: times are local (US Eastern) unless marked UTC. The CRUD and persistence tests are stamped UTC in the report (Nov 23, 02:08 UTC), which is the evening of Nov 22 local time, matching the Nov 22 entry above.
- The Live Metrics capture was checked against its date and time zone, and the report's label matches it.

### Report wording corrections
- The overview now says no API key or database password is stored in code or app settings. The Function App's storage connection string is an app setting.

### Still open
- Export the report to Word or PDF, and check the submission checklist.
- Slides.
