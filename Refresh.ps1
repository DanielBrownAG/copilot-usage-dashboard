#requires -Version 5.1
param([switch]$HistoryRefresh, [switch]$NoOpen)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if ($PSVersionTable.PSVersion -lt [version]'7.2') {
    function Find-DashboardPowerShell {
        $paths = @(
            "$env:ProgramFiles\PowerShell\7\pwsh.exe"
            "$env:LOCALAPPDATA\Microsoft\WindowsApps\pwsh.exe"
            (Get-Command pwsh.exe -All -ErrorAction SilentlyContinue).Source
        )
        foreach ($path in $paths) {
            if (!$path -or !(Test-Path -LiteralPath $path -PathType Leaf)) { continue }
            & $path -NoProfile -Command 'exit [int]($PSVersionTable.PSVersion -lt [version]''7.2'')'
            if ($LASTEXITCODE -eq 0) { return $path }
        }
    }
    $shell = Find-DashboardPowerShell
    if (!$shell) {
        Write-Host 'Installing PowerShell 7...'
        if (Get-Command winget.exe -ErrorAction SilentlyContinue) {
            & winget.exe install --id Microsoft.PowerShell --exact --source winget --accept-source-agreements --accept-package-agreements
        } else {
            # Windows without App Installer can install the official signed MSIX directly.
            $release = Invoke-RestMethod 'https://api.github.com/repos/PowerShell/PowerShell/releases/latest'
            $bundle = $release.assets | Where-Object name -Match '^PowerShell-7\.\d+\.\d+\.msixbundle$' | Select-Object -First 1
            if (!$bundle) { throw 'No PowerShell 7 MSIX found. Install PowerShell from https://aka.ms/powershell' }
            $package = Join-Path $env:TEMP ([guid]::NewGuid().ToString() + '.msixbundle')
            try {
                Invoke-WebRequest -UseBasicParsing -Uri $bundle.browser_download_url -OutFile $package
                if ($bundle.digest -notmatch '^sha256:([a-f0-9]{64})$' -or (Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash -ne $Matches[1]) {
                    throw 'PowerShell download could not be verified. Install it from https://aka.ms/powershell'
                }
                Add-AppxPackage -Path $package
            } finally {
                if (Test-Path -LiteralPath $package) { Remove-Item -LiteralPath $package }
            }
        }
        $shell = Find-DashboardPowerShell
        if (!$shell) { throw 'PowerShell 7.2 or newer was not detected. Check the installation and reopen the dashboard.' }
    }
    $flags = @()
    if ($HistoryRefresh) { $flags += '-HistoryRefresh' }
    if ($NoOpen) { $flags += '-NoOpen' }
    & $shell -NoProfile -File $PSCommandPath @flags
    exit $LASTEXITCODE
}

$module = 'Microsoft.Graph.Authentication'
if (!(Get-Module -ListAvailable -Name $module)) {
    Write-Host 'Installing Microsoft Graph Authentication for your account...'
    Install-Module -Name $module -Repository PSGallery -Scope CurrentUser -Force -ErrorAction Stop
}
Import-Module -Name $module -ErrorAction Stop
Write-Host 'Choose your Microsoft 365 account in the browser...'
$template = Join-Path $PSScriptRoot 'Dashboard-Template.html'
$output = Join-Path $PSScriptRoot 'Dashboard.html'
$html = Get-Content -LiteralPath $template -Raw
if (!$html.Contains('/*DATA*/null')) { throw 'Missing dashboard data placeholder in template.' }
$base = 'https://graph.microsoft.com/v1.0/'
$scopes = @('LicenseAssignment.Read.All','Reports.Read.All')
# Use the Microsoft Graph PowerShell public client and its bundled MSAL library.
$dependencies = Join-Path (Get-Module Microsoft.Graph.Authentication).ModuleBase 'Dependencies'
Add-Type -Path (Join-Path $dependencies 'Microsoft.IdentityModel.Abstractions.dll')
Add-Type -Path (Join-Path $dependencies 'Core/Microsoft.Identity.Client.dll')
$client = [Microsoft.Identity.Client.PublicClientApplicationBuilder]::Create('14d82eec-204b-4c2f-b7e8-296a70dab67e').WithAuthority('https://login.microsoftonline.com/organizations').WithRedirectUri('http://localhost').Build()
$request = $client.AcquireTokenInteractive([string[]]$scopes).WithUseEmbeddedWebView($false).WithPrompt([Microsoft.Identity.Client.Prompt]::SelectAccount)
$result = $request.ExecuteAsync().GetAwaiter().GetResult()
$tenant = $result.TenantId
$account = $result.Account.Username
Connect-MgGraph -AccessToken (ConvertTo-SecureString $result.AccessToken -AsPlainText -Force) -NoWelcome
Remove-Variable result,request,client
if (!$tenant) { throw 'Microsoft 365 sign-in did not return a tenant ID.' }
$label = if ($account -match '@([^@]+)$') { $Matches[1] } else { $tenant }
$historyPath = Join-Path $PSScriptRoot 'History.json'
$history = @{ tenantId=$tenant; trend=@{}; daily=@{}; snapshots=@{}; imports=@{} }
if (Test-Path -LiteralPath $historyPath) {
    $history = Get-Content -LiteralPath $historyPath -Raw | ConvertFrom-Json -AsHashtable
    if ($history.tenantId -ne $tenant) { throw 'This history belongs to another organisation. Use a fresh copy of the source files in a separate folder.' }
    if (!$history.snapshots) { throw 'Check History.json before refreshing.' }
}
function Request-GraphData($path) {
    $uri = if ($path.StartsWith($base)) { $path } else { $base + $path }
    $options = @{Uri=$uri; Method='GET'; Headers=@{Accept='application/json'}}
    Invoke-MgGraphRequest @options -OutputType PSObject
}
function Get-GraphRows($path) {
    do {
        $page = Request-GraphData $path
        if ($null -eq $page.value) { throw 'Missing collection in Graph response.' }
        $page.value
        $path = $page.'@odata.nextLink'
    } while ($path)
}
$data = @{tenant=$label; refreshed=[datetime]::UtcNow.ToString('o'); errors=@{}}
function Get-Section($key, $permission, [scriptblock]$fetch) {
    try { $data[$key] = @(& $fetch) }
    catch {
        $reason = $_.Exception.Message.Split([char]10)[0]
        $data.errors[$key] = if ($reason -match '403|Forbidden|Unauthorized') {
            "Access denied. Check $permission."
        } else { 'Report request failed. Check access and retry.' }
        Write-Warning "$key - $($data.errors[$key])"
    }
}
Write-Host 'Refreshing Copilot licences and usage...'
Get-Section licences $scopes[0] {
    Get-GraphRows 'subscribedSkus' | Where-Object {
        $_.servicePlans.servicePlanName -contains 'M365_COPILOT_APPS'
    } | ForEach-Object {
        @{id=$_.skuId; name=$_.skuPartNumber; assigned=$_.consumedUnits; seats=$_.prepaidUnits.enabled; status=$_.capabilityStatus}
    }
}
if (!$data.errors.licences) {
    Get-Section holders 'directory user read access' {
        foreach ($sku in $data.licences) {
            $path = "users?`$filter=assignedLicenses/any(a:a/skuId eq $($sku.id))&`$select=displayName,userPrincipalName"
            $accounts = @(Get-GraphRows $path)
            if ($accounts.Count -ne $sku.assigned) { throw 'Licence totals and directory assignments differ. Refresh again later.' }
            $accounts | Select-Object displayName,userPrincipalName
        }
    }
}
function Get-CopilotReport($name, $days) {
    if ($name -eq 'UsageUserDetailByDate') {
        $uri = "https://graph.microsoft.com/beta/copilot/reports/getMicrosoft365CopilotUsageUserDetailByDate(date=$days)"
    } else {
        $uri = "${base}copilot/reports/getMicrosoft365Copilot${name}(period='D$days',version='v2')"
    }
    $response = Invoke-MgGraphRequest -Uri $uri -OutputType HttpResponseMessage
    try {
        $csv = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult().TrimStart([char]0xfeff)
        if (!$csv.StartsWith('Report Refresh Date,')) { throw 'Unexpected Copilot CSV header.' }
        $csv | ConvertFrom-Csv
    } finally { $response.Dispose() }
}
function Save-ReportFile($destination, $text) {
    $temp = Join-Path $PSScriptRoot ([IO.Path]::GetRandomFileName())
    try {
        [IO.File]::WriteAllText($temp, $text)
        [IO.File]::Move($temp, $destination, $true)
    } finally { [IO.File]::Delete($temp) }
}
function Read-Count($value) {
    if ($value -match '^\d+$') { return [int]$value }
}
$trend = @(Get-CopilotReport UserCountTrend 180)
if (!$trend.Count) { throw 'Missing usage trend. Previous dashboard preserved.' }
foreach ($row in $trend) {
    $date = $row.'Report Date'
    if ($date -notmatch '^\d{4}-\d{2}-\d{2}$' -or $row.'Any App Active Users' -notmatch '^\d+$') { throw 'Invalid daily report.' }
    $apps = @{}
    foreach ($key in $row.PSObject.Properties.Name -like '* Active Users') {
        $app = $key -replace ' Active Users$',''
        $apps[$app] = @{active=Read-Count $row.$key; enabled=Read-Count $row."$app Enabled Users"}
    }
    $history.trend[$date] = @{date=$date; active=$apps.'Any App'.active; enabled=$apps.'Any App'.enabled; prompts=Read-Count $row.'Prompts Submitted'; apps=$apps}
}
$end = ($trend.'Report Date' | Sort-Object)[-1]
$data.end = $end
$data.summary = @{}
foreach ($days in 7,28,90,180) {
    Get-Section "users$days" $scopes[1] {
        foreach ($row in (Get-CopilotReport UsageUserDetail $days)) {
            if ($row.'Report Refresh Date' -ne $end) { throw 'Usage report date differs from trend. Retry later.' }
            $user = @{
                userPrincipalName=$row.'User Principal Name'; displayName=$row.'Display Name'; lastActivityDate=$row.'Last Activity Date'
                prompts=Read-Count $row.'Prompts submitted for All Apps'
                work=Read-Count $row.'Prompts submitted for Copilot Chat (work)'
                web=Read-Count $row.'Prompts submitted for Copilot Chat (web)'
                activeDays=Read-Count $row.'Active Usage Days for All Apps'
                last=@{}
            }
            foreach ($column in $row.PSObject.Properties) {
                if ($column.Name -like '* Last Activity Date') {
                    $app = $column.Name -replace ' Last Activity Date$','' -replace ' Copilot$',''
                    $user.last[$app] = $column.Value
                }
            }
            $user
        }
    }
    try {
        $s = Get-CopilotReport UserCountSummary $days
        if ($s.'Report Refresh Date' -ne $end) { throw 'Date mismatch' }
        $data.summary["$days"] = @{active=Read-Count $s.'Any App Active Users'; enabled=Read-Count $s.'Any App Enabled Users'; prompts=Read-Count $s.'Total Prompts Submitted'}
    } catch { $data.errors["summary$days"]='Summary unavailable.' }
}
if (!$data.users28 -and $data.errors.users28) { throw 'User report unavailable. Previous dashboard preserved.' }
Write-Host 'Updating local history...'
$missing = @()
foreach ($offset in 0..6) {
    $date = ([datetime]::ParseExact($end,'yyyy-MM-dd',$null)).AddDays(-$offset).ToString('yyyy-MM-dd')
    if (!$HistoryRefresh -and $offset -gt 0 -and $history.daily.ContainsKey($date)) { continue }
    try {
        $rows = @(Get-CopilotReport UsageUserDetailByDate $date)
        if (!$rows.Count) { throw 'Empty response' }
        $entries = @(foreach ($row in $rows) {
            if ($row.'Report Selected Date' -ne $date -or !$row.'User Principal Name') { throw 'Unexpected daily report' }
            $used = @(foreach ($col in $row.PSObject.Properties) {
                if ($col.Name -like 'Active in *' -and $col.Value -match '^(true|yes|1)$') { $col.Name.Substring(10) }
            })
            @{userPrincipalName=$row.'User Principal Name'; displayName=$row.'Display Name'; apps=$used; active=$row.'Is User Active' -match '^(true|yes|1)$'
              prompts=Read-Count $row.'Prompts submitted for All Apps'; work=Read-Count $row.'Prompts submitted for Copilot Chat (work)'; web=Read-Count $row.'Prompts submitted for Copilot Chat (web)'}
        })
        $history.daily[$date] = $entries
    } catch { $missing += $date }
}
if ($missing.Count) { $data.errors.daily = 'Daily report unavailable or cached for ' + ($missing -join ', ') }
# Preserve a successful same-date report if one Graph section is temporarily unavailable.
$prior = $history.snapshots[$end]
if ($prior) {
    foreach ($key in 'licences','holders','users7','users28','users90','users180') {
        if ($data.errors[$key] -and $prior.ContainsKey($key)) {
            $data[$key] = $prior[$key]
            $data.errors[$key] += ' Showing saved data for this report date.'
        }
    }
    foreach ($key in '7','28','90','180') {
        if (!$data.summary[$key] -and $prior.summary[$key]) {
            $data.summary[$key] = $prior.summary[$key]
            $data.errors["summary$key"] += ' Showing saved data for this report date.'
        }
    }
}
$history.snapshots[$end] = $data
if ($HistoryRefresh) {
    foreach ($file in Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.csv' -File) {
        if ($file.BaseName -notmatch '^(Chat|Agents)([-_ ].*)?$') { continue }
        $kind = $Matches[1]
        try {
            $hash = (Get-FileHash -LiteralPath $file.FullName).Hash
            if ($history.imports.ContainsKey($hash)) { continue }
            $rows = @(Import-Csv -LiteralPath $file.FullName -Encoding utf8)
            $columns = $rows[0].PSObject.Properties.Name -join ' '
            if (!$rows.Count -or ($kind -eq 'Agents' -and $columns -notmatch 'Agent|App Name') -or ($kind -eq 'Chat' -and $columns -notmatch 'Prompt|Active Days|Activity Date|Active User')) { throw 'Unsupported columns' }
            $history.imports[$hash] = @{file=$file.Name; kind=$kind; imported=$data.refreshed; rows=$rows}
        } catch { $data.errors[$file.Name]='Check the CSV headers and comma delimiter.' }
    }
}
$priceFile = Join-Path $PSScriptRoot 'MonthlySeatCost.txt'
$price = if (Test-Path -LiteralPath $priceFile) { [IO.File]::ReadAllText($priceFile).Trim() } else { '' }
if ($price -and $price -notmatch '^\d+(\.\d{1,4})?$') { throw 'Enter a monthly AUD amount in MonthlySeatCost.txt or leave blank.' }
$history.price = $price
try {
    . (Join-Path $PSScriptRoot 'Agents.ps1')
    Update-AgentReports $history $tenant $account -Recheck:$HistoryRefresh
} catch {
    $data.errors.agents='Agent refresh failed. Check the saved agent snapshot date.'
    Write-Warning $data.errors.agents
}
$json = ConvertTo-Json $history -Depth 15 -Compress -EscapeHandling EscapeHtml
Save-ReportFile $historyPath $json
Save-ReportFile $output ($html.Replace('/*DATA*/null',$json))
if ($NoOpen) { Write-Host "Saved $output" }
else {
    Write-Host 'Opening dashboard...'
    Start-Process -FilePath $output
}