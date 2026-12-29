# Optional Power Platform reports. Never persist tokens or report download links.
function Get-AgentHeaders([string]$resource) {
    $token = & az account get-access-token --tenant $tenantId --resource $resource --query accessToken -o tsv --only-show-errors 2>$null
    if ($LASTEXITCODE -or !$token) { throw 'SignIn' }
    return @{Authorization="Bearer $token"}
}

function Get-AgentFailure($failure) {
    $status = [int]$failure.Exception.Response.StatusCode
    switch ($status) {
        401 { return 'Sign in again with Azure CLI.' }
        403 { return 'Access denied. Check your reporting role.' }
        429 { return 'Microsoft throttled the request. Retry later.' }
    }
    switch ($failure.Exception.Message) {
        'SignIn' { return 'Azure CLI could not get access. Check your sign-in.' }
        'Pending' { return 'Microsoft is still preparing the report. Try again later.' }
        'Format' { return 'Unexpected report format.' }
        'Endpoint' { return 'Unsupported service address.' }
        default { if ($status) { return "Request failed (HTTP $status)." }; return 'Report unavailable. Check connectivity and permissions.' }
    }
}

function Get-AgentInventory($headers) {
    $uri = "$service/environmentmanagement/environments?api-version=2024-10-01"
    do {
        if (!$uri.StartsWith("$service/")) { throw 'Endpoint' }
        $page = Invoke-RestMethod -Uri $uri -Headers $headers -TimeoutSec 45
        if ($null -eq $page.value) { throw 'Format' }
        foreach ($envRow in $page.value) {
            if ($envRow.tenantId -ne $tenantId) { continue }
            $item = @{id=$envRow.id; name=$envRow.displayName; type=$envRow.type; bots=@(); status='Available'}
            if (!$envRow.dataverseId) { $item.status='No Dataverse database' }
            elseif ($envRow.state -ne 'Enabled') { $item.status='Environment disabled' }
            else {
                try {
                    $org = ([uri]$envRow.url).GetLeftPart('Authority')
                    if ($org -notmatch '^https://[a-z0-9-]+\.crm[0-9]*\.dynamics\.com$') { throw 'Endpoint' }
                    $auth = Get-AgentHeaders $org
                    $next = $org + '/api/data/v9.2/bots?$select=botid,name,ismanaged,statecode,createdon,modifiedon,publishedon'
                    $item.bots = @(do {
                        if (!$next.StartsWith("$org/")) { throw 'Endpoint' }
                        $bots = Invoke-RestMethod -Uri $next -Headers $auth -TimeoutSec 45
                        if ($null -eq $bots.value) { throw 'Format' }
                        $bots.value | Select-Object botid,name,ismanaged,statecode,createdon,modifiedon,publishedon
                        $next = $bots.'@odata.nextLink'
                    } while ($next))
                } catch { $item.status=Get-AgentFailure $_ }
            }
            $item
        }
        $uri = $page.'@odata.nextLink'
        if (!$uri) { $uri = $page.nextLink }
    } while ($uri)
}

function Convert-AgentCredits($text) {
    if ($text -is [byte[]]) { $text=[Text.Encoding]::UTF8.GetString($text) }
    $text=$text.TrimStart([char]0xfeff).Trim()
    if (!$text.StartsWith('[')) { throw 'Format' }
    foreach ($row in ($text | ConvertFrom-Json)) {
        if ($null -eq $row.BilledCredits -or $null -eq $row.NonBilledCredits) { throw 'Format' }
        $date = $null
        foreach ($key in 'Date','UsageDate','ConsumptionDate','BillingDate','ReportDate','StartDate','DateUTC','UsageDateUTC') {
            if ($row.$key) {
                $value=$row.$key
                if ($value -is [datetime]) { $date=$value.ToString('yyyy-MM-dd') }
                elseif ($value -match '^(\d{4}-\d{2}-\d{2})') { $date=$Matches[1] }
                if ($date) { break }
            }
        }
        @{date=$date; id=$row.ResourceID; name=$row.ResourceName; environment=$row.EnvironmentName; environmentId=$row.EnvironmentID
          feature=$row.Feature; billed=[decimal]$row.BilledCredits; nonBilled=[decimal]$row.NonBilledCredits}
    }
}

function Get-AgentCredits($headers, $from, $to) {
    $body=@{startDate=$from;endDate=$to;granularity='Daily';format='json'} | ConvertTo-Json
    $endpoint="$service/copilotstudio/licensing/reports/FeatureDetailsPerResource?api-version=2024-10-01"
    $r=Invoke-WebRequest -Method Post -Uri $endpoint -Body $body -ContentType 'application/json' -Headers $headers -TimeoutSec 45
    if ($r.StatusCode -ne 202) { throw 'Format' }
    $operation=$r.Headers.Location[0]
    if (!$operation.StartsWith("$service/")) { throw 'Endpoint' }
    $deadline=[datetime]::UtcNow.AddMinutes(4)
    do {
        $delay=[Math]::Max(5,[int]($r.Headers.'Retry-After' | Select-Object -First 1))
        if ([datetime]::UtcNow.AddSeconds($delay) -gt $deadline) { throw 'Pending' }
        Write-Host "Waiting for the Copilot Credit report ($delay seconds)..."
        Start-Sleep -Seconds $delay
        $r=Invoke-WebRequest -Uri $operation -Headers $headers -TimeoutSec 45
        $status=($r.Content | ConvertFrom-Json).status
    } while ($status -eq 'Running')
    if ($status -ne 'Succeeded') { throw 'Generation failed' }
    $url=$r.Headers.Location[0]
    if (!$url.StartsWith("$service/")) { throw 'Endpoint' }
    $download=Invoke-WebRequest -Uri $url -Headers $headers -TimeoutSec 60
    Convert-AgentCredits $download.Content
}

function Update-AgentReports($store, $tenantId, $username, [switch]$Recheck) {
    $ErrorActionPreference='Stop'
    if (!$tenantId -or $store.tenantId -ne $tenantId) { throw 'Tenant mismatch.' }
    $service='https://api.powerplatform.com'
    $now=[datetime]::UtcNow
    $day=$now.ToString('yyyy-MM-dd')
    if (!$store.ContainsKey('agents')) { $store.agents=@{} }
    $headers=$null
    $previous=$store.agents[$day]
    $report=@{checked=$now.ToString('o'); from=$now.AddDays(-28).ToString('yyyy-MM-dd'); to=$now.AddDays(-1).ToString('yyyy-MM-dd')}
    try {
        if (!(Get-Command az -ErrorAction SilentlyContinue)) { throw 'NoCLI' }
        $session=(& az account show --only-show-errors -o json 2>$null | ConvertFrom-Json)
        if ($LASTEXITCODE -or !$username -or $session.tenantId -ne $tenantId -or $session.user.name -ne $username -or $session.user.type -ne 'user') { throw 'Account' }
        $headers=Get-AgentHeaders $service
    } catch {
        $reason=switch ($_.Exception.Message) {
            'NoCLI' { 'Install Azure CLI and sign in with az login --allow-no-subscriptions.' }
            'Account' { 'Run az login --allow-no-subscriptions with the same Microsoft 365 account and tenant.' }
            default { Get-AgentFailure $_ }
        }
        $report.inventoryStatus=$report.creditStatus=$reason
    }
    if ($headers) {
        Write-Host 'Checking Power Platform environments and agents...'
        try {
            $report.environments=@(Get-AgentInventory $headers)
            $report.inventoryStatus=if (!$report.environments.Count) {'No visible environments'} elseif (@($report.environments | Where-Object status -ne 'Available').Count) {'Check environment access below'} else {'Available'}
        } catch { $report.inventoryStatus=Get-AgentFailure $_ }
        if ($previous.creditStatus -eq 'Available' -and !$Recheck) {
            $report.credits=$previous.credits
            $report.creditStatus='Available'
        } else {
            try {
                $report.credits=@(Get-AgentCredits $headers $report.from $report.to)
                $report.creditStatus='Available'
            } catch { $report.creditStatus=Get-AgentFailure $_ }
        }
    }
    foreach ($k in 'environments','credits') {
        if (!$report.ContainsKey($k) -and $previous -and $previous.ContainsKey($k)) {
            $report[$k]=$previous[$k]
            $report[$k+'Cached']=$true
        }
    }
    $store.agents[$day]=$report
}
