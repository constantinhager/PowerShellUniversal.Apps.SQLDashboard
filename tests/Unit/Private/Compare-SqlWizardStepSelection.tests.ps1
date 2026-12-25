BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Compare-SqlWizardStepSelection' -Tag 'Unit' {
    BeforeAll {
        $script:choices = @(
            [pscustomobject]@{ BuiltIn = $true; Name = 'Instance'; Phase = 'Install'; PhaseIndex = 2; Order = 10 }
            [pscustomobject]@{ BuiltIn = $false; Selected = $true; Id = 'av2'; Name = 'AvExclusion'; Version = '1.1.0'; Phase = 'PreInstall'; PhaseIndex = 0; Order = 60; Mode = 'Execute'; OwnerTeam = 'SQL'; Parameters = @(@{ Name = 'ExtraPaths'; Type = 'string[]'; Required = $false }); Values = @{ ExtraPaths = [string[]]@('E:\FullText', 'F:\X') } }
            [pscustomobject]@{ BuiltIn = $false; Selected = $true; Id = 'cmdb'; Name = 'CmdbRegister'; Version = '2.0.0'; Phase = 'PostInstall'; PhaseIndex = 4; Order = 950; Mode = 'Handoff'; OwnerTeam = 'CMDB'; Parameters = @(@{ Name = 'CiName'; Type = 'string'; Required = $true }, @{ Name = 'Notify'; Type = 'bool'; Required = $false }); Values = @{ Notify = $true } }
            [pscustomobject]@{ BuiltIn = $false; Selected = $false; Id = 'other'; Name = 'Other'; Version = '1.0.0'; Phase = 'PostInstall'; PhaseIndex = 4; Order = 1 }
        )
        $script:previous = @(
            [pscustomobject]@{ StepVersionId = 'av1'; Name = 'AvExclusion'; Version = '1.0.0'; Phase = 'PreInstall'; Order = 60; OwnerTeam = 'SQL'; Mode = 'Execute'; Parameters = @{} }
            [pscustomobject]@{ StepVersionId = 'mark'; Name = 'MarkerFile'; Version = '1.0.0'; Phase = 'PostInstall'; Order = 900; OwnerTeam = 'SQL'; Mode = 'Execute'; Parameters = @{ Text = 'hi' } }
        )
    }

    It 'Lists added, changed, and removed steps in run order with their parameters' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Choices = $script:choices; Previous = $script:previous } -ScriptBlock {
            param ($Choices, $Previous)
            $rows = @(Compare-SqlWizardStepSelection -Choice $Choices -Previous $Previous)
            $rows.Name | Should -Be @('AvExclusion', 'MarkerFile', 'CmdbRegister')
            $rows.Kind | Should -Be @('Changed', 'Removed', 'Added')
            $rows[0].BeforeVersion | Should -Be '1.0.0'
            $rows[0].Version | Should -Be '1.1.0'
            $rows[0].Parameters[0].Value | Should -Be 'E:\FullText, F:\X'
            $rows[0].Parameters[0].Before | Should -BeNullOrEmpty
            $rows[0].Parameters[0].Changed | Should -BeTrue
            $rows[1].Parameters[0].Before | Should -Be 'hi'
            $rows[2].Parameters[0].Missing | Should -BeTrue
            $rows[2].Parameters[1].Value | Should -Be 'Yes'
        }
    }

    It 'Marks every step Added when no version is saved, and an unchanged step Same' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Choices = $script:choices } -ScriptBlock {
            param ($Choices)
            @(Compare-SqlWizardStepSelection -Choice $Choices).Kind | Should -Be @('Added', 'Added')
            $same = @([pscustomobject]@{ StepVersionId = 'cmdb'; Name = 'CmdbRegister'; Version = '2.0.0'; Phase = 'PostInstall'; Order = 950; OwnerTeam = 'CMDB'; Mode = 'Handoff'; Parameters = @{ Notify = $true } })
            (Compare-SqlWizardStepSelection -Choice @($Choices[2]) -Previous $same).Kind | Should -Be 'Same'
        }
    }
}
