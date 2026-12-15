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
Describe 'Get-SqlWizardAppStepPreview' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'preview.db')
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-Preview'
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    It 'Renders the values of step <Step> as data with the commands they drive' -ForEach @(
        @{ Step = 2; Expected = @("Version = '2022'", "Edition = 'Developer'", '# Runs: SQL Server setup.exe') }
        @{ Step = 4; Expected = @("Type = 'Gmsa'", "Engine = 'CONTOSO\sqldev01`$'", "SecurityMode = 'Windows'") }
        @{ Step = 8; Expected = @("MaxMemoryMB = 'computed at run time'", '# Runs: Set-DbaMaxMemory') }
    ) {
        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')

        $preview = Get-SqlWizardAppStepPreview -DefinitionId $script:version.DefinitionId -Step $Step

        foreach ($text in $Expected) {
            $preview | Should -BeLike "*$text*"
        }
    }

    It 'Names the virtual accounts of a named instance' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        $value = @{ accountType = 'Virtual'; authenticationMode = 'Windows'; sysadminGroups = 'CONTOSO\SQL-Admins' }
        $null = Save-SqlWizardAppDraft -DefinitionId $script:version.DefinitionId -Step 3 -Value @{ features = 'Engine'; instanceType = 'Named'; instanceName = 'SALES'; collation = 'Latin1_General_CI_AS' } -Confirm:$false
        $null = Save-SqlWizardAppDraft -DefinitionId $script:version.DefinitionId -Step 4 -Value $value -Confirm:$false

        $preview = Get-SqlWizardAppStepPreview -DefinitionId $script:version.DefinitionId -Step 4

        $preview | Should -BeLike "*Engine = 'NT Service\MSSQL`$SALES'*"
        $preview | Should -BeLike "*Agent = 'NT Service\SQLAgent`$SALES'*"
    }
}
