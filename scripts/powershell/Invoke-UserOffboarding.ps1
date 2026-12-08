<#
.SYNOPSIS
    Offboards a leaver in Entra ID / Microsoft 365 in a repeatable, auditable way.

.DESCRIPTION
    Steps (each one honours -WhatIf, so the plan can be reviewed before anything changes):
      1. Block sign-in and revoke all refresh tokens / sessions
      2. Remove the user from every security and M365 group (except dynamic groups)
      3. Remove directly assigned licenses (group-based licenses go away with step 2)
      4. Retire Intune-managed devices owned by the user (corporate data wipe)
      5. Write a JSON audit record (who, when, what) for the ticket

    Requires Microsoft.Graph PowerShell SDK and delegated or app permissions:
    User.ReadWrite.All, GroupMember.ReadWrite.All, Directory.ReadWrite.All,
    DeviceManagementManagedDevices.PrivilegedOperations.All

.EXAMPLE
    ./Invoke-UserOffboarding.ps1 -UserPrincipalName jan.kowalski@example.com -Ticket HR-1234 -WhatIf

.EXAMPLE
    ./Invoke-UserOffboarding.ps1 -UserPrincipalName jan.kowalski@example.com -Ticket HR-1234 -Confirm:$false
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[^@\s]+@[^@\s]+\.[^@\s]+$')]
    [string] $UserPrincipalName,

    [Parameter(Mandatory)]
    [string] $Ticket,

    [switch] $SkipDeviceRetire,

    [string] $AuditPath = "./offboarding-audit"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-OffboardingPlan {
    <#
        Pure function: builds the list of actions from Graph data. Kept separate from the
        side-effecting code so it can be unit-tested with Pester without a tenant.
    #>
    param(
        [Parameter(Mandatory)] $User,
        [object[]] $Groups = @(),
        [object[]] $Devices = @(),
        [switch] $SkipDeviceRetire
    )

    $actions = [System.Collections.Generic.List[object]]::new()
    if ($User.AccountEnabled) {
        $actions.Add([pscustomobject]@{ Action = 'DisableAccount'; Target = $User.Id; Name = $User.UserPrincipalName })
    }
    $actions.Add([pscustomobject]@{ Action = 'RevokeSessions'; Target = $User.Id; Name = $User.UserPrincipalName })

    foreach ($g in $Groups) {
        if ($g.GroupTypes -contains 'DynamicMembership') { continue } # membership is rule-based
        $actions.Add([pscustomobject]@{ Action = 'RemoveFromGroup'; Target = $g.Id; Name = $g.DisplayName })
    }

    foreach ($l in @($User.AssignedLicenses)) {
        if ($null -eq $l) { continue }
        $actions.Add([pscustomobject]@{ Action = 'RemoveLicense'; Target = $l.SkuId; Name = $l.SkuId })
    }

    if (-not $SkipDeviceRetire) {
        foreach ($d in $Devices) {
            if ($d.ManagedDeviceOwnerType -ne 'company') { continue } # never touch BYOD beyond MAM
            $actions.Add([pscustomobject]@{ Action = 'RetireDevice'; Target = $d.Id; Name = $d.DeviceName })
        }
    }
    return $actions
}

function Invoke-OffboardingAction {
    param([Parameter(Mandatory)] $Step, [Parameter(Mandatory)] $UserId)
    switch ($Step.Action) {
        'DisableAccount'  { Update-MgUser -UserId $UserId -AccountEnabled:$false }
        'RevokeSessions'  { Revoke-MgUserSignInSession -UserId $UserId | Out-Null }
        'RemoveFromGroup' { Remove-MgGroupMemberByRef -GroupId $Step.Target -DirectoryObjectId $UserId }
        'RemoveLicense'   { Set-MgUserLicense -UserId $UserId -AddLicenses @() -RemoveLicenses @($Step.Target) | Out-Null }
        'RetireDevice'    { Invoke-MgRetireDeviceManagementManagedDevice -ManagedDeviceId $Step.Target }
        default           { throw "Unknown action $($Step.Action)" }
    }
}

# Allow dot-sourcing from Pester without running the main block.
if ($MyInvocation.InvocationName -eq '.') { return }

if (-not (Get-MgContext)) {
    throw 'Not connected to Microsoft Graph. Run Connect-MgGraph first (or use a managed identity in automation).'
}

$user = Get-MgUser -UserId $UserPrincipalName -Property Id, UserPrincipalName, AccountEnabled, AssignedLicenses
$groups = Get-MgUserMemberOf -UserId $user.Id -All |
    Where-Object { $_.AdditionalProperties['@odata.type'] -eq '#microsoft.graph.group' } |
    ForEach-Object {
        [pscustomobject]@{
            Id          = $_.Id
            DisplayName = $_.AdditionalProperties['displayName']
            GroupTypes  = @($_.AdditionalProperties['groupTypes'])
        }
    }
$devices = Get-MgDeviceManagementManagedDevice -Filter "userPrincipalName eq '$($user.UserPrincipalName)'" -All

$plan = Get-OffboardingPlan -User $user -Groups $groups -Devices $devices -SkipDeviceRetire:$SkipDeviceRetire
$plan | Format-Table -AutoSize | Out-String | Write-Information -InformationAction Continue

$results = foreach ($step in $plan) {
    $status = 'Skipped (WhatIf)'
    if ($PSCmdlet.ShouldProcess("$($step.Name)", $step.Action)) {
        try {
            Invoke-OffboardingAction -Step $step -UserId $user.Id
            $status = 'Done'
        }
        catch {
            $status = "Failed: $($_.Exception.Message)"
            Write-Warning "$($step.Action) $($step.Name): $status"
        }
    }
    $step | Add-Member -NotePropertyName Status -NotePropertyValue $status -PassThru
}

New-Item -ItemType Directory -Path $AuditPath -Force | Out-Null
$audit = [ordered]@{
    ticket      = $Ticket
    user        = $user.UserPrincipalName
    executedBy  = (Get-MgContext).Account
    executedAt  = (Get-Date).ToString('o')
    whatIf      = [bool]$WhatIfPreference
    steps       = $results
}
$file = Join-Path $AuditPath ("{0}-{1:yyyyMMddHHmmss}.json" -f $Ticket, (Get-Date))
$audit | ConvertTo-Json -Depth 5 | Set-Content -Path $file -Encoding utf8
Write-Information "Audit record: $file" -InformationAction Continue

if ($results.Status -match '^Failed') { exit 1 }
