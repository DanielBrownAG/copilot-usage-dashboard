<p align="center">
  <img src="docs/copilot.svg" alt="Microsoft Copilot" width="48" height="48">
</p>

<h1 align="center">Microsoft 365 Copilot Usage Dashboard</h1>

<p align="center">
  Review licence adoption, prompt activity and agent consumption in a local dashboard for Windows.<br>
  An independent project by <strong>Archon Gnosis</strong>
</p>

<p align="center">
  <a href="https://github.com/DanielBrownAG/copilot-usage-dashboard/archive/refs/heads/main.zip"><strong>Download ZIP</strong></a> ·
  <a href="#quick-start">Quick start</a> ·
  <a href="#agents">Agents</a> ·
  <a href="#permissions">Permissions</a> ·
  <a href="#troubleshooting">Troubleshooting</a>
</p>

![Sample Copilot usage dashboard showing assigned licences, active users, adoption, daily usage and a breakdown of prompts](docs/usage.png)

The dashboard turns Microsoft Graph reports into a self-contained HTML file. Use it to see which licence holders are active, how usage changes over time and where Copilot Credits are consumed. You can reopen saved reports offline. No web server, Power BI workspace or Purview integration is required.

## Quick start

**Try the demo first.** [Download and extract the ZIP](https://github.com/DanielBrownAG/copilot-usage-dashboard/archive/refs/heads/main.zip), then open `Dashboard-Template.html` in your browser. The demo and all screenshots use fictional data. You can explore both tabs without signing in or installing anything.

> [!IMPORTANT]
> Keep live reports in a private, writable folder. Anyone who can read `Dashboard.html` or `History.json` can see saved names, email addresses, licence assignments, usage and agent data without signing in. Use a separate clean copy for each tenant.

### Run your first live report

1. On Windows, review the scripts and double-click **Open Dashboard.cmd** in the extracted folder.
2. Choose **1**. The launcher checks for PowerShell 7.2 or later and the `Microsoft.Graph.Authentication` module. It installs missing prerequisites when local policy permits.
3. Choose your Microsoft 365 work or school account in the browser. Review the requested permissions and complete sign-in.
4. The dashboard opens when the refresh finishes. Select **7**, **28**, **90** or **180 days** to change the usage period. Select a licence holder to see their saved daily history.

Internet access is required for setup and refreshes. PowerShell installation uses WinGet or a Microsoft PowerShell release package. The Graph module installs from PowerShell Gallery for the current user. [Agent reporting](#agents) has separate, optional requirements.

| Launcher option | When to use it |
| --- | --- |
| **1 · Refresh** | Update licences, usage and accessible agent inventory. Fill gaps in recent daily history and reuse a successful credit report from the same UTC day. |
| **2 · Recheck and import** | Recheck the last seven individual report days, request fresh credit data and import matching CSV exports. |
| **3 · Open saved dashboard** | Review the latest local snapshot without a new sign-in. |
| **4 · Preview** | Explore the dashboard with sample users, agents and credits. |

## Reading the usage dashboard

| Question | Where to look |
| --- | --- |
| Are assigned licences being used? | **Licence adoption** matches current holders to reported activity. The user table flags assigned users with zero or one active day for review. |
| Is usage growing? | **Prompt breakdown** compares totals with the preceding period when enough history is available. It separates Work chat, Web chat and other prompts. |
| Which apps are people using? | **Daily usage** and **Activity calendar** let you explore active and enabled users by application. Users can appear in several apps. |
| How often does someone use Copilot? | **Individual history** shows saved daily prompt counts and applications. Missing dates are excluded. |
| What does usage cost? | **Estimated costs** shows the estimated period cost, cost per prompt and cost per active user based on your seat price. |

**Refresh at least weekly** to minimise gaps in individual history. The dashboard can retrieve up to 180 days of aggregate trends, but Microsoft's [daily user report](https://learn.microsoft.com/en-us/microsoft-365/copilot/extensibility/api/admin-settings/reports/copilotreportroot-getmicrosoft365copilotusageuserdetailbydate) is a beta API with a short lookback window. The report date can lag behind the refresh date. Former licence holders can appear in recent usage reports.

<details>
<summary><strong>Set a default licence cost or import admin centre exports</strong></summary>

### Licence cost

Create `MonthlySeatCost.txt` beside the launcher. Enter the effective monthly price of one enabled seat in AUD, such as `25.00`, without a currency symbol. Refresh to apply it. A price entered directly in the dashboard lasts only for the current browser session.

The estimate uses enabled seats at refresh × monthly price × days × 12 / 365. It excludes agent credit charges.

### CSV imports

Save UTF-8, comma-separated exports from the [Microsoft 365 admin centre](https://admin.microsoft.com/#/reportsUsage) beside the launcher as `Chat.csv` or `Agents.csv`. Dated names such as `Agents-2026-01.csv` also work. Choose **2**, then open **Unlicensed Chat and agents** on the **Copilot usage** tab.

Each export retains its own reporting period. Import files only from the current tenant. The script cannot verify CSV ownership. Deleting the original CSV leaves previously imported rows in saved history.

</details>

## Agents

The **Agents** tab checks inventory and credit reporting separately. If a data source is unavailable, the access summary explains the limitation. Regular Copilot usage reporting can still run.

Install the [Azure CLI for Windows](https://learn.microsoft.com/en-us/cli/azure/install-azure-cli-windows), then run the following command in PowerShell.

```powershell
az login --allow-no-subscriptions
```

Choose the same work account and tenant you use for the dashboard. Run option **1** and open **Agents**.

![Sample agent inventory with environment access, publication history and managed status](docs/agents.png)

**Inventory** lists [Dataverse agent records](https://learn.microsoft.com/en-us/power-apps/developer/data-platform/reference/entities/bot) in environments you can read. Search by agent name, ID or environment. An active record or publication date alone cannot tell you whether anyone used an agent.

**Consumption** covers the last 28 complete UTC days. Group billed and non-billed credits by agent or resource, environment, feature or day. An empty credit report does not establish zero activity.

![Sample daily Copilot Credits chart and resource totals split into billed and non-billed credits](docs/credits.png)

The dashboard saves one agent snapshot per UTC refresh date. Each snapshot covers a rolling window, so adding totals from consecutive snapshots would double-count overlapping dates. Credit reports can take several minutes to generate.

## Permissions

| Data source | Access needed |
| --- | --- |
| Microsoft 365 usage | Delegated [`Reports.Read.All`](https://learn.microsoft.com/en-us/microsoft-365/copilot/extensibility/api/admin-settings/reports/copilotreportroot-getmicrosoft365copilotusageuserdetail) and a supported reporting role, such as Reports Reader. |
| Licence inventory | Delegated `LicenseAssignment.Read.All`. Matching holders also depends on directory access and visible report identities. |
| Agent inventory (optional) | A matching Azure CLI session, access to the Power Platform environments and permission to read Dataverse agent records. |
| Copilot Credits (optional) | The [Power Platform reporting preview](https://learn.microsoft.com/en-us/power-platform/admin/programmability-tutorial-download-copilot-credit-usage-reports) requires delegated access as a Power Platform Administrator, Dynamics 365 Administrator or Global Administrator. |

Your organisation may require administrator consent. The scripts use the public [Microsoft Graph Command Line Tools client ID](https://learn.microsoft.com/troubleshoot/azure/active-directory/verify-first-party-apps-sign-in) and request an account picker on each refresh. The dashboard does not save passwords or access tokens in report files. It does not retrieve conversation text or identify individual users of each agent.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Setup or script execution is blocked | Ask your administrator to review the scripts and approve the required software under your organisation's policy. |
| Usage appears incomplete | Check the report date, anonymisation settings and permission notices. Choose **2** to retry recent daily reports. |
| The saved history belongs to another tenant | Extract a fresh copy into a different private folder. Leave the existing history with its original tenant. |
| Agents are unavailable | Run `az account show` locally and check the active account and tenant. Check **Environment access** for individual Dataverse failures. |
| Credits are delayed or throttled | Wait before using option **2** again. Check the snapshot date and any cached-data notice. |

## Sharing and contributing

Distribute the [source ZIP](https://github.com/DanielBrownAG/copilot-usage-dashboard/archive/refs/heads/main.zip). A ZIP made from a live working folder can include private files even when Git ignores them. Before submitting changes, review `git diff --cached` and use the fictional preview for screenshots.

[Report a problem](https://github.com/DanielBrownAG/copilot-usage-dashboard/issues) with the launcher option, PowerShell version and a sanitised description. Omit tenant details, account identifiers, tokens and live reports.

---

Archon Gnosis maintains this independent project. Microsoft does not sponsor or endorse it. The Copilot icon comes from [Microsoft's documentation icon collection](https://learn.microsoft.com/en-us/fabric/get-started/icons). Microsoft retains the rights to its trademarks and icons.
