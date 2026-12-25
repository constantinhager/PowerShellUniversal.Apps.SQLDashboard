BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}
Describe 'Test-SqlWizardProfileSetting' -Tag 'Unit' {
    It 'Accepts <Case>' -ForEach @(
        @{ Case = 'no settings'; Settings = @{} }
        @{ Case = 'a valid subset of the answers'; Settings = @{ tcpPort = 1433; edition = 'Enterprise'; maxDop = [long]4; checkAllocationUnit = $true } }
        @{ Case = 'a gMSA account'; Settings = @{ engineAccount = @{ type = 'Gmsa'; name = 'CONTOSO\sqlprod$' } } }
        @{ Case = 'sysadmin groups'; Settings = @{ sysadminGroups = @('CONTOSO\SQL-Admins') } }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Settings = $Settings } -ScriptBlock {
            param ($Settings)
            Test-SqlWizardProfileSetting -Settings $Settings | Should -BeNullOrEmpty
        }
    }

    It 'Accepts a complete set of answers after a round trip through JSON' {
        $json = ConvertTo-Json -InputObject (New-SqlWizardTestAnswers) -Depth 8 -Compress
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Json = $json } -ScriptBlock {
            param ($Json)
            Test-SqlWizardProfileSetting -Settings (ConvertFrom-Json -InputObject $Json -AsHashtable) | Should -BeNullOrEmpty
        }
    }

    It 'Refuses <Case> and names the field <Field>' -ForEach @(
        @{ Case = 'an unknown setting'; Settings = @{ colour = 'blue' }; Field = 'colour' }
        @{ Case = 'a retired answer'; Settings = @{ ssmsPath = '\\fs\media\SSMS' }; Field = 'ssmsPath' }
        @{ Case = 'a number given as text'; Settings = @{ maxDop = 'eight' }; Field = 'maxDop' }
        @{ Case = 'a port out of range'; Settings = @{ tcpPort = 70000 }; Field = 'tcpPort' }
        @{ Case = 'a bad gMSA name'; Settings = @{ engineAccount = @{ type = 'Gmsa'; name = 'sqlprod' } }; Field = 'engineAccount.name' }
        @{ Case = 'features without the engine'; Settings = @{ features = @('FullText') }; Field = 'features' }
        @{ Case = 'a bad sysadmin group'; Settings = @{ sysadminGroups = @('not a group') }; Field = 'sysadminGroups[1]' }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Settings = $Settings; Field = $Field } -ScriptBlock {
            param ($Settings, $Field)
            $errors = @(Test-SqlWizardProfileSetting -Settings $Settings)
            $errors.Count | Should -BeGreaterThan 0
            $errors[0].PSObject.TypeNames | Should -Contain 'SqlWizard.ValidationError'
            $errors.Field | Should -Contain $Field
        }
    }

    It 'Does not report answers the profile leaves to the definition' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $errors = @(Test-SqlWizardProfileSetting -Settings @{ tcpPort = 1433 })
            $errors | Should -BeNullOrEmpty
        }
    }
}