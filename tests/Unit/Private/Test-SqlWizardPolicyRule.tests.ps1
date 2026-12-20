BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Test-SqlWizardPolicyRule' -Tag 'Unit' {
    It 'Accepts valid rules of every type' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $rules = @(
                @{ setting = 'collation'; type = 'Lock' }
                @{ setting = 'maxDop'; type = 'Range'; min = 1; max = '8' }
                @{ setting = 'memoryLeftMB'; type = 'Range'; min = 4096 }
                @{ setting = 'tlsThumbprint'; type = 'Required'; reason = 'Prod servers use TLS.' }
                [pscustomobject]@{ setting = 'authenticationMode'; type = 'Forbidden'; values = @('Mixed') }
                @{ setting = 'engineAccount'; type = 'Forbidden'; values = @('Virtual') }
            )
            @(Test-SqlWizardPolicyRule -Policy $rules -Settings @{ collation = 'Latin1_General_CI_AS' }).Count | Should -Be 0
        }
    }

    It 'Refuses <Case>' -ForEach @(
        @{ Case = 'an unknown setting'; Rule = @{ setting = 'colour'; type = 'Required' }; Message = '*not a setting*' }
        @{ Case = 'a type the setting does not allow'; Rule = @{ setting = 'installSsms'; type = 'Range'; min = 1 }; Message = '*allows the rules Lock*' }
        @{ Case = 'a lock on a setting the profile does not set'; Rule = @{ setting = 'tcpPort'; type = 'Lock' }; Message = '*set TCP port first*' }
        @{ Case = 'a range without bounds'; Rule = @{ setting = 'maxDop'; type = 'Range' }; Message = '*needs a minimum, a maximum, or both*' }
        @{ Case = 'a range that is not a whole number'; Rule = @{ setting = 'maxDop'; type = 'Range'; min = '1.5' }; Message = '*whole numbers*' }
        @{ Case = 'a range with its minimum above its maximum'; Rule = @{ setting = 'maxDop'; type = 'Range'; min = 8; max = 1 }; Message = '*minimum 8 above its maximum 1*' }
        @{ Case = 'a Forbidden rule without values'; Rule = @{ setting = 'authenticationMode'; type = 'Forbidden'; values = @() }; Message = '*at least one value*' }
        @{ Case = 'a Forbidden value that is not a choice'; Rule = @{ setting = 'edition'; type = 'Forbidden'; values = @('Datacenter') }; Message = '*no choice Datacenter*' }
        @{ Case = 'a reason over 300 characters'; Rule = @{ setting = 'tlsThumbprint'; type = 'Required'; reason = ('x' * 301) }; Message = '*longer than 300 characters*' }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Rule = $Rule; Message = $Message } -ScriptBlock {
            param ($Rule, $Message)
            $errors = @(Test-SqlWizardPolicyRule -Policy @($Rule) -Settings @{})
            $errors.Count | Should -Be 1
            $errors[0].Field | Should -Be $Rule.setting
            $errors[0].Message | Should -BeLike $Message
        }
    }

    It 'Refuses a second rule of the same type on one setting' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $errors = @(Test-SqlWizardPolicyRule -Policy @(@{ setting = 'maxDop'; type = 'Range'; min = 1 }, @{ setting = 'maxDop'; type = 'Range'; max = 8 }) -Settings @{})
            $errors.Count | Should -Be 1
            $errors[0].Message | Should -BeLike '*second Range rule*'
        }
    }

    It 'Accepts no rules' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            @(Test-SqlWizardPolicyRule -Policy @() -Settings @{}).Count | Should -Be 0
        }
    }
}
