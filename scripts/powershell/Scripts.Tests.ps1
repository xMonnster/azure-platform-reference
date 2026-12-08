BeforeAll {
    . "$PSScriptRoot/Invoke-UserOffboarding.ps1" -UserPrincipalName 'x@example.com' -Ticket 'T-0'
    . "$PSScriptRoot/Get-ExpiringAppCredentials.ps1"
}

Describe 'Get-OffboardingPlan' {
    BeforeAll {
        $user = [pscustomobject]@{
            Id = 'u1'; UserPrincipalName = 'jan@example.com'; AccountEnabled = $true
            AssignedLicenses = @([pscustomobject]@{ SkuId = 'sku-e3' })
        }
        $groups = @(
            [pscustomobject]@{ Id = 'g1'; DisplayName = 'sg-app-developers'; GroupTypes = @() }
            [pscustomobject]@{ Id = 'g2'; DisplayName = 'All Employees'; GroupTypes = @('DynamicMembership') }
        )
        $devices = @(
            [pscustomobject]@{ Id = 'd1'; DeviceName = 'LAPTOP-01'; ManagedDeviceOwnerType = 'company' }
            [pscustomobject]@{ Id = 'd2'; DeviceName = 'Private-Phone'; ManagedDeviceOwnerType = 'personal' }
        )
    }

    It 'disables, revokes, removes static groups and licenses, retires corporate devices' {
        $plan = Get-OffboardingPlan -User $user -Groups $groups -Devices $devices
        $plan.Action | Should -Be @('DisableAccount', 'RevokeSessions', 'RemoveFromGroup', 'RemoveLicense', 'RetireDevice')
    }

    It 'never touches dynamic groups or personal devices' {
        $plan = Get-OffboardingPlan -User $user -Groups $groups -Devices $devices
        $plan.Target | Should -Not -Contain 'g2'
        $plan.Target | Should -Not -Contain 'd2'
    }

    It 'skips disable for an already disabled account but still revokes sessions' {
        $disabled = $user.PSObject.Copy(); $disabled.AccountEnabled = $false
        $plan = Get-OffboardingPlan -User $disabled
        $plan.Action | Should -Not -Contain 'DisableAccount'
        $plan.Action | Should -Contain 'RevokeSessions'
    }
}

Describe 'Expiring app credentials' {
    BeforeAll { $now = [datetime]'2026-06-01' }

    It 'classifies <end> as <expected>' -ForEach @(
        @{ end = '2026-05-20'; expected = 'Expired' }
        @{ end = '2026-06-15'; expected = 'Expiring' }
        @{ end = '2026-12-31'; expected = 'OK' }
    ) {
        Get-CredentialStatus -EndDate ([datetime]$end) -Now $now -Days 30 | Should -Be $expected
    }

    It 'reports only credentials that need action' {
        $apps = @([pscustomobject]@{
            DisplayName = 'erp-integration'; AppId = 'a1'
            PasswordCredentials = @(
                [pscustomobject]@{ DisplayName = 'old'; EndDateTime = [datetime]'2026-05-01' }
                [pscustomobject]@{ DisplayName = 'new'; EndDateTime = [datetime]'2027-05-01' }
            )
            KeyCredentials = @()
        })
        $report = @(ConvertTo-CredentialReport -Applications $apps -Now $now -Days 30)
        $report.Count | Should -Be 1
        $report[0].Status | Should -Be 'Expired'
    }
}
