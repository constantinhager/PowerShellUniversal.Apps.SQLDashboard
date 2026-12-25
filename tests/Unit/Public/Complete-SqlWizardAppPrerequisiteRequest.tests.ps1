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
Describe 'Complete-SqlWizardAppPrerequisiteRequest' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeEach {
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath "appcomplete-$([guid]::NewGuid()).db")
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    It 'Lets a team member mark the request done' {
        $User = 'adteam1'
        $Roles = @('SqlWizard-User', 'Contoso-OwnerTeam-AD')

        (Complete-SqlWizardAppPrerequisiteRequest -Id $script:data.RequestIds.GmsaRequest -Note 'Done.' -Confirm:$false).Status | Should -BeExactly 'Attested'
    }

    It 'Refuses an author of the customer' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        { Complete-SqlWizardAppPrerequisiteRequest -Id $script:data.RequestIds.GmsaRequest -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
    }
}
