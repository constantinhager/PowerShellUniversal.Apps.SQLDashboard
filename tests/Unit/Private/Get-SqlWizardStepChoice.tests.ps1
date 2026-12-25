BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The bundled native SQLite library is the Windows x64 build.
Describe 'Get-SqlWizardStepChoice' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'choice.db')
        $script:ids = Initialize-SqlWizardTestStepChoice -Data $script:data -Root $TestDrive
    }

    It 'Lists the built-in steps and the newest enabled version of each custom step in run order' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            $choices = @(Get-SqlWizardStepChoice -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Topology 'Standalone')
            $choices[0].BuiltIn | Should -BeTrue
            $choices[0].Phase | Should -Be 'PreInstall'
            $custom = @($choices | Where-Object -FilterScript { -not $_.BuiltIn })
            $custom.Name | Should -Be @('First', 'Second')
            ($custom | Where-Object -Property Name -EQ 'First').Id | Should -Be $Ids['First 1.1.0']
            ($custom | Where-Object -Property Name -EQ 'First').Key | Should -Be 'First'
            ($custom | Where-Object -Property Name -EQ 'First').Selected | Should -BeFalse
            $custom.Name | Should -Not -Contain 'MarkerFile' -Because 'a step that is off for the customer is not offered'
            $postInstall = @($choices | Where-Object -Property Phase -EQ 'PostInstall')
            $postInstall.Order | Should -Be @($postInstall.Order | Sort-Object)
        }
    }

    It 'Shows a step for another topology with the reason' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $second = Get-SqlWizardStepChoice -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Topology 'Standalone' | Where-Object -Property Name -EQ 'Second'
            $second.Applicable | Should -BeFalse
            $second.Reason | Should -Be 'Only for the topologies FCI; this definition is Standalone.'
        }
    }

    It 'Keeps a chosen older version with its values and offers the newer one (P40)' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            $selected = @(@{ stepVersionId = $Ids['First 1.0.0']; mode = 'Handoff'; parameters = @{ Text = 'hello' } })
            $first = Get-SqlWizardStepChoice -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Topology 'Standalone' -Selected $selected | Where-Object -Property Name -EQ 'First'
            @($first).Count | Should -Be 1
            $first.Version | Should -Be '1.0.0'
            $first.Selected | Should -BeTrue
            $first.Mode | Should -Be 'Handoff'
            $first.Values['Text'] | Should -Be 'hello'
            $first.NewerVersion | Should -Be '1.1.0'
            $first.NewerId | Should -Be $Ids['First 1.1.0']
            $first.Choosable | Should -BeTrue
        }
    }

    It 'Marks a chosen version that is off for the customer, and one the library no longer holds' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            $selected = @(@{ stepVersionId = $Ids['MarkerFile 1.0.0']; mode = 'Execute' }, @{ stepVersionId = 'gone-1'; mode = 'Execute' })
            $choices = @(Get-SqlWizardStepChoice -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Topology 'Standalone' -Selected $selected | Where-Object -FilterScript { -not $_.BuiltIn })
            $marker = $choices | Where-Object -Property Name -EQ 'MarkerFile'
            $marker.Choosable | Should -BeFalse
            $marker.Reason | Should -Be 'Version 1.0.0 is turned off for this customer.'
            $missing = $choices | Where-Object -Property Id -EQ 'gone-1'
            $missing.Key | Should -Be 'Missinggone1'
            $missing.Choosable | Should -BeFalse
            $missing.Selected | Should -BeTrue
        }
    }

    It 'Lets a mode a profile sets for the owner team win, read-only with its origin (P44)' {
        $teamIds = Initialize-SqlWizardTestTeamStep -Data $script:data -Root $TestDrive
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; TeamIds = $teamIds } -ScriptBlock {
            param ($Data, $TeamIds)
            $modes = @{ AD = [pscustomobject]@{ Team = 'AD'; Mode = 'Handoff'; Origin = 'Environment Prod' } }
            $selected = @(@{ stepVersionId = $TeamIds['AdThing']; mode = 'Execute'; parameters = @{} })
            $choices = @(Get-SqlWizardStepChoice -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Topology 'Standalone' -Selected $selected -ExecutionMode $modes)
            $adThing = $choices | Where-Object -Property Name -EQ 'AdThing'
            $adThing.Mode | Should -Be 'Handoff'
            $adThing.ModeLocked | Should -BeTrue
            $adThing.ModeOrigin | Should -Be 'Environment Prod'
            $first = $choices | Where-Object -Property Name -EQ 'First'
            $first.ModeLocked | Should -BeFalse -Because 'its team SQL has no mode in a profile'
            $builtIn = @($choices | Where-Object -Property BuiltIn)
            $builtIn[0].Mode | Should -Be 'Execute'
            $builtIn[0].OwnerTeam | Should -Not -BeNullOrEmpty

            $free = Get-SqlWizardStepChoice -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Topology 'Standalone' -Selected $selected | Where-Object -Property Name -EQ 'AdThing'
            $free.Mode | Should -Be 'Execute'
            $free.ModeLocked | Should -BeFalse
        }
    }
}
