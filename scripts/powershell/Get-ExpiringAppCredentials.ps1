<#
.SYNOPSIS
    Finds app registration secrets and certificates that expire soon.

.DESCRIPTION
    Expired service principal credentials are one of the most common causes of
    "nothing changed but the integration broke" incidents. Run this daily from a
    pipeline (OIDC / managed identity, Application.Read.All) and alert on the output.

    Exit codes: 0 = nothing expiring, 1 = something expires within -Days, 2 = already expired.

.EXAMPLE
    ./Get-ExpiringAppCredentials.ps1 -Days 30 -CsvPath ./expiring.csv
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 365)]
    [int] $Days = 30,

    [string] $CsvPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-CredentialStatus {
    param(
        [Parameter(Mandatory)] [datetime] $EndDate,
        [Parameter(Mandatory)] [datetime] $Now,
        [Parameter(Mandatory)] [int] $Days
    )
    $left = [math]::Floor(($EndDate - $Now).TotalDays)
    if ($left -lt 0) { return 'Expired' }
    if ($left -le $Days) { return 'Expiring' }
    return 'OK'
}

function ConvertTo-CredentialReport {
    param([object[]] $Applications, [datetime] $Now, [int] $Days)
    foreach ($app in $Applications) {
        $creds = @($app.PasswordCredentials | ForEach-Object { [pscustomobject]@{ Type = 'Secret'; Cred = $_ } }) +
                 @($app.KeyCredentials | ForEach-Object { [pscustomobject]@{ Type = 'Certificate'; Cred = $_ } })
        foreach ($c in $creds) {
            if ($null -eq $c.Cred) { continue }
            $status = Get-CredentialStatus -EndDate $c.Cred.EndDateTime -Now $Now -Days $Days
            if ($status -eq 'OK') { continue }
            [pscustomobject]@{
                Application = $app.DisplayName
                AppId       = $app.AppId
                Type        = $c.Type
                Name        = $c.Cred.DisplayName
                Expires     = ([datetime]$c.Cred.EndDateTime).ToString('yyyy-MM-dd')
                DaysLeft    = [math]::Floor(([datetime]$c.Cred.EndDateTime - $Now).TotalDays)
                Status      = $status
            }
        }
    }
}

if ($MyInvocation.InvocationName -eq '.') { return }

if (-not (Get-MgContext)) { throw 'Run Connect-MgGraph first.' }

$apps = Get-MgApplication -All -Property DisplayName, AppId, PasswordCredentials, KeyCredentials
$report = @(ConvertTo-CredentialReport -Applications $apps -Now (Get-Date) -Days $Days | Sort-Object DaysLeft)

$report | Format-Table -AutoSize
if ($CsvPath) { $report | Export-Csv -Path $CsvPath -NoTypeInformation -Encoding utf8 }

if ($report.Status -contains 'Expired') { exit 2 }
if ($report.Count -gt 0) { exit 1 }
