BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardSsmsLatest' -Tag 'Unit' {
    BeforeEach {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock { $script:SqlWizardSsmsLatest = $null }
    }

    It 'Reads the version of the release channel, also from a byte answer' {
        Mock -ModuleName $script:moduleName -CommandName Invoke-WebRequest -MockWith {
            [pscustomobject]@{ Content = [System.Text.Encoding]::UTF8.GetBytes('{"info":{"productDisplayVersion":"22.13.2","buildVersion":"22.13.12514.329"}}') }
        }

        $latest = InModuleScope -ModuleName $script:moduleName -ScriptBlock { Get-SqlWizardSsmsLatest }

        $latest.Version | Should -Be '22.13.2'
        $latest.BuildVersion | Should -Be '22.13.12514.329'
        $latest.Error | Should -BeNullOrEmpty
        Should -Invoke -ModuleName $script:moduleName -CommandName Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -eq 'https://aka.ms/ssms/22/release/channel' }
    }

    It 'Keeps an answer for an hour and asks again with -Force' {
        Mock -ModuleName $script:moduleName -CommandName Invoke-WebRequest -MockWith {
            [pscustomobject]@{ Content = '{"info":{"productDisplayVersion":"22.13.2","buildVersion":"22.13.12514.329"}}' }
        }

        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $null = Get-SqlWizardSsmsLatest
            $null = Get-SqlWizardSsmsLatest
        }
        Should -Invoke -ModuleName $script:moduleName -CommandName Invoke-WebRequest -Times 1 -Exactly

        InModuleScope -ModuleName $script:moduleName -ScriptBlock { $null = Get-SqlWizardSsmsLatest -Force }
        Should -Invoke -ModuleName $script:moduleName -CommandName Invoke-WebRequest -Times 2 -Exactly
    }

    It 'Reports why Microsoft gave no answer, for <Case>' -ForEach @(
        @{ Case = 'no connection'; Answer = $null; Message = '*could not read the SSMS release channel*No such host*' }
        @{ Case = 'a manifest without a version'; Answer = '{"info":{}}'; Message = '*names no version*' }
    ) {
        Mock -ModuleName $script:moduleName -CommandName Invoke-WebRequest -MockWith {
            if (-not $Answer) {
                throw 'No such host is known.'
            }
            [pscustomobject]@{ Content = $Answer }
        }

        $latest = InModuleScope -ModuleName $script:moduleName -ScriptBlock { Get-SqlWizardSsmsLatest }

        $latest.Version | Should -BeNullOrEmpty
        $latest.Error | Should -BeLike $Message
    }
}
