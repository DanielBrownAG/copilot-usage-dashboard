# Microsoft 365 Copilot usage dashboard by Archon Gnosis

A Windows PowerShell launcher builds a local HTML dashboard from Microsoft Graph reports. Explore adoption, prompts, Work and Web chat, application trends, licence assignments and individual activity over 7, 28, 90 or 180 days.

## Try it

1. Download the source ZIP and extract it into a private, writable folder on Windows.
2. Run **Open Dashboard.cmd**. Choose **4** for a preview with fictional accounts. You can also open `Dashboard-Template.html` directly.
3. Choose **1** for a live report. Select a work or school account in the browser and review Microsoft's permission prompt. The dashboard opens after the refresh.

Review the scripts before running them. The first refresh checks for PowerShell 7.2 or later and installs it if missing using WinGet or an official PowerShell MSIX bundle. It also installs Microsoft.Graph.Authentication from PowerShell Gallery for the current user if needed. Internet access is required. If organisational policies block installation or scripts, contact your administrator.

## Refresh options

| Option | Behaviour |
| --- | --- |
| 1 | Refresh licences, usage and agent inventory, and fill gaps in recent daily history. |
| 2 | Refresh the credit report, recheck the latest seven report days and import matching local CSV files. |
| 3 | Open the saved HTML without signing in. |
| 4 | Open the sample preview without signing in. |

Refresh at least weekly to minimise gaps. The [daily user report](https://learn.microsoft.com/microsoft-365/copilot/extensibility/api/admin-settings/reports/copilotreportroot-getmicrosoft365copilotusageuserdetailbydate) uses a beta API with a short lookback window. Aggregated activity can extend further back. Reports can lag, and some organisations conceal names.

For optional Chat and Agents imports, place UTF-8 comma-separated exports named `Chat.csv` or `Agents.csv` beside the launcher. Dated filenames such as `Chat-2026-01.csv` also work. Only import files from the same tenant. The script cannot verify CSV ownership. Removing the original CSV does not erase imported rows from history.

For cost estimates, create `MonthlySeatCost.txt` containing a monthly AUD price per enabled seat, for example `25.00`. Leave it absent for no default.

## Agents

Open **Agents** after a refresh to see Dataverse inventory and the last 28 complete UTC days of Copilot Credit consumption. Option 4 includes simulated agents and credits.

Agent reporting uses a separate [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli-windows) session. Sign in once with `az login --allow-no-subscriptions` using the same work account and tenant as the dashboard. The script checks the active CLI account before requesting data. If Azure CLI is absent or access is denied, the dashboard reports the limitation and keeps the regular Copilot reports available.

- **Inventory** checks visible Power Platform environments and queries the [Dataverse agent table](https://learn.microsoft.com/power-apps/developer/data-platform/reference/entities/bot) where permitted. The table lists record IDs, management status and publication dates. An active record or past publication does not establish usage.
- **Consumption** uses the [Power Platform credit reporting preview](https://learn.microsoft.com/power-platform/admin/programmability-tutorial-download-copilot-credit-usage-reports). It requires delegated administrator access. Use the grouping menu to compare agents or resources, environments, features and days. Empty results do not rule out agent use.
- **History** stores one snapshot per UTC refresh date in the same private `History.json`. Each snapshot has its own rolling credit window. Avoid adding overlapping windows together. Option 1 reuses a successful credit report from the same UTC day. Option 2 requests a fresh one. Microsoft can take several minutes to generate a report and may throttle repeated requests.

Coverage depends on environment access, Dataverse security roles and Microsoft reporting availability. This integration targets commercial cloud environments. It does not read conversation text or report individual users of each agent.

## Access and privacy

The script uses delegated Microsoft Graph permissions `Reports.Read.All` and `LicenseAssignment.Read.All`. Your organisation may require administrator consent and an appropriate reporting role. Directory access can affect licence-holder matching. The client ID in the script identifies [Microsoft Graph Command Line Tools](https://learn.microsoft.com/troubleshoot/azure/active-directory/verify-first-party-apps-sign-in). The dashboard uses the authentication module's bundled Microsoft sign-in library and does not save passwords or access tokens in its files.

**Keep the working folder private.** Anyone who can read `Dashboard.html` or `History.json` can see the saved data without signing in. Both files can contain historical names, email addresses, licences, usage, agent inventory, credit data and imported records. Use a separate clean folder for each organisation. Check shared drives, cloud sync and backups before running a live refresh.

## Publishing changes

The root .gitignore allows only the reviewed project files. Review `git status` and `git diff --cached` before committing. Never force-add reports, logs, CSVs, settings or screenshots of live data. Keep the template's `/*DATA*/null` placeholder intact. Distribute an archive of reviewed source files only. A manually zipped working folder can include ignored data.
