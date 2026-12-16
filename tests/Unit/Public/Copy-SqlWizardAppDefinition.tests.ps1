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
Describe 'Copy-SqlWizardAppDefinition' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-clone.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath

        # SQL-Source has version 1 on one node and version 2 on two nodes with the named instance SQL2.
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-Source'
        $answers = New-SqlWizardTestAnswers
        $answers['instanceName'] = 'SQL2'
        $nodes = @((New-SqlWizardTestNode -ComputerName 'SRC-N1'), (New-SqlWizardTestNode -ComputerName 'SRC-N2'))
        $null = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; DefinitionId = $script:version.DefinitionId; Answers = $answers; Nodes = $nodes } -ScriptBlock {
            param ($Data, $DefinitionId, $Answers, $Nodes)
            Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $DefinitionId -Topology Standalone -SqlVersion '2022' -Answers $Answers -Node $Nodes
        }

        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        $script:unsaved = New-SqlWizardAppDefinition -CustomerId $script:data.ContosoId -Name 'SQL-Unsaved' -Confirm:$false
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    BeforeEach {
        $script:definitionsBefore = Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table InstallDefinition
    }

    It 'Creates a draft with the answers of the latest version and empty nodes' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        $clone = Copy-SqlWizardAppDefinition -DefinitionId $script:version.DefinitionId -Name 'SQL-Clone-01' -Confirm:$false

        $clone.Name | Should -Be 'SQL-Clone-01'
        $clone.CustomerId | Should -Be $script:data.ContosoId
        $clone.Owner | Should -Be 'DBA team'
        $clone.LatestVersion | Should -Be 0
        $clone.Status | Should -Be 'Draft'
        $state = Get-SqlWizardAppDraft -DefinitionId $clone.Id
        $state.Source | Should -Be 'Draft'
        $state.CurrentStep | Should -Be 1
        $state.Topology | Should -Be 'Standalone'
        $state.SqlVersion | Should -Be '2022'
        $state.Answers['instanceName'] | Should -Be 'SQL2'
        $state.Answers['collation'] | Should -Be 'Latin1_General_CI_AS'
        @($state.Nodes).Count | Should -Be 2
        @($state.Nodes | ForEach-Object -Process { $_['ComputerName'] }) | Should -Be @('', '')
        @($state.Nodes | Where-Object -FilterScript { $null -ne $_['MemoryGB'] -or $null -ne $_['LogicalCores'] -or @($_['Volumes']).Count -gt 0 }) | Should -BeNullOrEmpty
    }

    It 'Takes the owner given for the clone' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        (Copy-SqlWizardAppDefinition -DefinitionId $script:version.DefinitionId -Name 'SQL-Clone-02' -Owner ' Platform team ' -Confirm:$false).Owner | Should -Be 'Platform team'
    }

    It 'Leaves the source definition and its versions unchanged' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        $null = Copy-SqlWizardAppDefinition -DefinitionId $script:version.DefinitionId -Name 'SQL-Clone-03' -Confirm:$false

        $source = Get-SqlWizardAppDefinition -Id $script:version.DefinitionId
        $source.LatestVersion | Should -Be 2
        @((Get-SqlWizardAppDraft -DefinitionId $script:version.DefinitionId).Nodes | ForEach-Object -Process { $_['ComputerName'] }) | Should -Be @('SRC-N1', 'SRC-N2')
    }

    It 'Refuses <Name> and creates no definition' -ForEach @(
        @{ Name = 'a Reader of the customer'; User = 'bob'; Roles = @('SqlWizard-User', 'Contoso-Reader'); Source = 'Version'; Clone = 'SQL-Reader'; Exception = [System.UnauthorizedAccessException] }
        @{ Name = 'a member of another customer'; User = 'carol'; Roles = @('SqlWizard-User', 'Fabrikam-Author'); Source = 'Version'; Clone = 'SQL-Foreign'; Exception = [System.Management.Automation.ItemNotFoundException] }
        @{ Name = 'a definition without a saved version'; User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author'); Source = 'Unsaved'; Clone = 'SQL-Empty'; Exception = [System.InvalidOperationException] }
        @{ Name = 'an invalid name'; User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author'); Source = 'Version'; Clone = 'SQL Clone'; Exception = [System.ArgumentException] }
    ) {
        $sourceId = if ($Source -eq 'Unsaved') { $script:unsaved.Id } else { $script:version.DefinitionId }

        { Copy-SqlWizardAppDefinition -DefinitionId $sourceId -Name $Clone -Confirm:$false } | Should -Throw -ExceptionType $Exception

        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table InstallDefinition | Should -Be $script:definitionsBefore
    }
}
