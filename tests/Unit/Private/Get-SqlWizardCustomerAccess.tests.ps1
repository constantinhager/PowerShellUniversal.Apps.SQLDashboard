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
Describe 'Get-SqlWizardCustomerAccess' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'access.db')
    }

    It 'Gives <Name> the expected permissions' -ForEach @(
        @{ Name = 'an administrator'; Roles = @('Administrator'); Expected = @{ Contoso = 'Author'; Fabrikam = 'Author' } }
        @{ Name = 'a Contoso reader'; Roles = @('SqlWizard-User', 'Contoso-Reader'); Expected = @{ Contoso = 'Read' } }
        @{ Name = 'a caller with a Read and an Author role'; Roles = @('Contoso-Reader', 'Contoso-Author'); Expected = @{ Contoso = 'Author' } }
        @{ Name = 'a role name in another case'; Roles = @('contoso-author'); Expected = @{ Contoso = 'Author' } }
        @{ Name = 'a caller without customer roles'; Roles = @('SqlWizard-User'); Expected = @{} }
    ) {
        $access = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Roles = $Roles } -ScriptBlock {
            param ($Data, $Roles)
            $context = New-SqlWizardDataContext -UserName 'tester' -Role $Roles -DatabasePath $Data.DatabasePath
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                Get-SqlWizardCustomerAccess -Context $context -Connection $connection
            }
            finally {
                $connection.Dispose()
            }
        }

        $customerIds = @{ Contoso = $script:data.ContosoId; Fabrikam = $script:data.FabrikamId }
        $access.Count | Should -Be $Expected.Count
        foreach ($customer in $Expected.Keys) {
            $access[$customerIds[$customer]] | Should -Be $Expected[$customer]
        }
    }
}
