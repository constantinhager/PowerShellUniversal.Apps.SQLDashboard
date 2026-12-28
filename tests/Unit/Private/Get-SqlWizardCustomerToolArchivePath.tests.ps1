BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardCustomerToolArchivePath' -Tag 'Unit' {
    It 'Returns the customer''s folder below the tool archive folder' {
        $id = [guid]::NewGuid().ToString()

        InModuleScope -ModuleName $script:moduleName -Parameters @{ Id = $id; Root = $TestDrive } -ScriptBlock {
            param ($Id, $Root)
            Get-SqlWizardCustomerToolArchivePath -CustomerId $Id -Path $Root
        } | Should -BeExactly (Join-Path -Path $TestDrive -ChildPath "customers\$id")
    }

    It 'Refuses an ID that is not a GUID, so the path stays in the folder' {
        {
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Root = $TestDrive } -ScriptBlock {
                param ($Root)
                Get-SqlWizardCustomerToolArchivePath -CustomerId '..\..\Windows' -Path $Root
            }
        } | Should -Throw -ExpectedMessage "'..\..\Windows' is not a customer ID." -ExceptionType ([System.ArgumentException])
    }
}
