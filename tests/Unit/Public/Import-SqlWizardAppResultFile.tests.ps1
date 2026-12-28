BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The checks themselves are tested with the private import functions.
Describe 'Import-SqlWizardAppResultFile' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'app-result-file.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
    }

    It 'Hands an inventory to the inventory import as the signed-in user' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        $text = New-SqlWizardTestInventory -DefinitionName 'SQL-REQ' -ContentHash 'HASH' -Node @('SQL-REQ-N1') -Unsigned

        $result = Import-SqlWizardAppResultFile -Content $text -FileName 'inventory-1.json'

        $result.Kind | Should -BeExactly 'Inventory'
        $result.Accepted | Should -BeFalse
        $result.FileName | Should -BeExactly 'inventory-1.json'
        ($result.Checks | Where-Object -Property Name -EQ 'Package').Passed | Should -BeTrue
        ($result.Checks | Where-Object -Property Name -EQ 'Signature').Passed | Should -BeFalse
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table InventoryUpload | Should -Be 0
    }

    It 'Hands a check result, and anything else, to the check result import' {
        $User = 'adteam1'
        $Roles = @('SqlWizard-User', 'Contoso-OwnerTeam-AD')
        $text = New-SqlWizardTestCheckResult -DefinitionName 'SQL-REQ' -ContentHash 'HASH' -Request @(@{ requestKey = $script:data.RequestIds.GmsaRequest; team = 'AD'; step = 'GmsaAccount'; title = 'gMSA'; outcome = 'Fulfilled' }) -Unsigned

        (Import-SqlWizardAppResultFile -Content $text).Kind | Should -BeExactly 'CheckResult'
        $unknown = Import-SqlWizardAppResultFile -Content 'not json' -FileName 'x.json'
        $unknown.Kind | Should -BeExactly 'CheckResult'
        ($unknown.Checks | Where-Object -Property Name -EQ 'File').Detail | Should -BeExactly 'The file is not JSON.'
    }
}
