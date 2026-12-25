BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'ConvertTo-SqlWizardPolicyRule' -Tag 'Unit' {
    It 'Gives a lock the value the profile sets, sorts the rules, and keeps a reason' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $rules = @(ConvertTo-SqlWizardPolicyRule -Policy @(
                    @{ setting = 'tcpPort'; type = 'Lock'; value = 1433 }
                    @{ setting = 'maxDop'; type = 'Range'; min = ' 1 '; max = '8'; reason = ' Standard 4.2 ' }
                ) -Settings @{ tcpPort = 5000 })

            $rules.Count | Should -Be 2
            $rules[0]['setting'] | Should -Be 'maxDop'
            $rules[0]['min'] | Should -Be 1
            $rules[0]['min'] | Should -BeOfType ([long])
            $rules[0]['max'] | Should -Be 8
            $rules[0]['reason'] | Should -Be 'Standard 4.2'
            $rules[1]['value'] | Should -Be 5000
            $rules[1].Contains('reason') | Should -BeFalse
        }
    }

    It 'Writes Forbidden values with the casing of the choices and without duplicates' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $rule = ConvertTo-SqlWizardPolicyRule -Policy @(@{ setting = 'authenticationMode'; type = 'Forbidden'; values = @('mixed', 'Mixed', ' ') }) -Settings @{}
            $rule['values'] | Should -Be @('Mixed')
        }
    }

    It 'Drops a lock whose setting is not set only with -DropUnsetLock' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $policy = @(@{ setting = 'tcpPort'; type = 'Lock'; value = 5000 }, @{ setting = 'tlsThumbprint'; type = 'Required' })
            @(ConvertTo-SqlWizardPolicyRule -Policy $policy -Settings @{} -DropUnsetLock).Count | Should -Be 1
            $kept = @(ConvertTo-SqlWizardPolicyRule -Policy $policy -Settings @{})
            $kept.Count | Should -Be 2
            ($kept | Where-Object -FilterScript { $_['type'] -eq 'Lock' })['value'] | Should -BeNullOrEmpty
        }
    }
}
