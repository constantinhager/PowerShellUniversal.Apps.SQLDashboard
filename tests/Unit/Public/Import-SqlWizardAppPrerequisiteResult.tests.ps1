BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The checks themselves are tested in Private\Import-SqlWizardPrerequisiteResult.tests.ps1.
Describe 'Import-SqlWizardAppPrerequisiteResult' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-check-results.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
    }

    It 'Checks the file as the signed-in user and returns the refusal with its reasons' {
        $User = 'adteam1'
        $Roles = @('SqlWizard-User', 'Contoso-OwnerTeam-AD')
        $text = New-SqlWizardTestCheckResult -DefinitionName 'SQL-REQ' -ContentHash 'HASH' -Request @(@{ requestKey = $script:data.RequestIds.GmsaRequest; team = 'AD'; step = 'GmsaAccount'; title = 'gMSA'; outcome = 'Fulfilled' }) -Unsigned

        $result = Import-SqlWizardAppPrerequisiteResult -Content $text -FileName 'prerequisites-1.json'

        $result.Accepted | Should -BeFalse
        $result.FileName | Should -BeExactly 'prerequisites-1.json'
        ($result.Checks | Where-Object -Property Name -EQ 'Package').Passed | Should -BeTrue
        ($result.Checks | Where-Object -Property Name -EQ 'Signature').Passed | Should -BeFalse
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table CheckResult | Should -Be 0
    }
}
