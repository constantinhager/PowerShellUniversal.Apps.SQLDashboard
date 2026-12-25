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
Describe 'Get-SqlWizardAppRequestScript' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'appscript.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    It 'Returns the team''s script for a member' {
        $User = 'adteam1'
        $Roles = @('SqlWizard-User', 'Contoso-OwnerTeam-AD')

        $script = Get-SqlWizardAppRequestScript -Id $script:data.RequestIds.GmsaRequest
        $script.FileName | Should -BeExactly 'Request-AD.ps1'
        $script.Content | Should -Match '\[CmdletBinding\(SupportsShouldProcess\)\]'
    }
}
