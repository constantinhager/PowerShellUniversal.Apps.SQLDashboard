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
Describe 'Get-SqlWizardAppDraft' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-draft.db')
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-Draft'
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    It 'Returns the state for the signed-in user with the user''s permission' {
        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')

        $state = Get-SqlWizardAppDraft -DefinitionId $script:version.DefinitionId

        $state.Definition.Name | Should -Be 'SQL-Draft'
        $state.Permission | Should -Be 'Read'
    }

    It 'Reports the definition as not found to a member of another customer' {
        $User = 'carol'
        $Roles = @('SqlWizard-User', 'Fabrikam-Author')

        { Get-SqlWizardAppDraft -DefinitionId $script:version.DefinitionId } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
    }

    It 'Returns the customer''s profile layers to choose from and the chosen profiles' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        $ids = InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $application = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Application' -Confirm:$false
            $null = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Dev' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Confirm:$false
            $definition = New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'SQL-Choice' -Owner 'x' -ProfileId $prod.Id -Confirm:$false
            @{ DefinitionId = $definition.Id; Prod = $prod.Id; Application = $application.Id }
        }

        $state = Get-SqlWizardAppDraft -DefinitionId $ids.DefinitionId

        $state.ProfileLayers.Name | Should -Be @('Environment', 'Application')
        $state.ProfileLayers[0].Profiles.Name | Should -Be @('Dev', 'Prod')
        $state.ProfileLayers[1].Profiles | Should -BeNullOrEmpty
        $state.ProfileIds | Should -Be @($ids.Prod)
        $state.Layers.Profiles.Origin | Should -Be @('Environment Prod')
        $state.ExecutionModes.Count | Should -Be 0
        $state.OwnerTeams | Should -BeNullOrEmpty
    }

    It 'Returns the execution modes the chosen profiles set per owner team' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        $definitionId = InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'AD' -Confirm:$false
            $layer = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Operations' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $layer.Id -Name 'Critical' -Confirm:$false
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $prod.Id -ExecutionMode @{ AD = 'Handoff' } -Confirm:$false
            (New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'SQL-Modes' -Owner 'x' -ProfileId $prod.Id -Confirm:$false).Id
        }

        $state = Get-SqlWizardAppDraft -DefinitionId $definitionId

        $state.ExecutionModes['AD'].Mode | Should -BeExactly 'Handoff'
        $state.ExecutionModes['AD'].Origin | Should -BeExactly 'Operations Critical'
        $state.OwnerTeams | Should -Be @('AD')
    }
}
