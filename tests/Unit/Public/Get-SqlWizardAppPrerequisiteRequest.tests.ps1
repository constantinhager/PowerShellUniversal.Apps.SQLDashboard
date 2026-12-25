BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
    $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
}

AfterAll {
    if ($script:originalPath) {
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
    }
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The bundled native SQLite library is the Windows x64 build.
Describe 'Get-SqlWizardAppPrerequisiteRequest' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'apprequests.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    It 'Returns the open requests of the member''s team only' {
        $User = 'net1'
        $Roles = @('SqlWizard-User', 'Contoso-OwnerTeam-Network')

        @(Get-SqlWizardAppPrerequisiteRequest -CustomerId $script:data.ContosoId -Status Open).Title | Should -Be @('Reserve the IP address')
    }

    It 'Returns the requests of one definition version for a reader' {
        $User = 'bob'
        $Roles = @('SqlWizard-User', 'Contoso-Reader')

        @(Get-SqlWizardAppPrerequisiteRequest -CustomerId $script:data.ContosoId -DefinitionVersionId $script:data.Version.Id).Count | Should -Be 4
    }
}
