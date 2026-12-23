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
        # Fabrikam gets a Read role mapped to BUILTIN\Users by name and an Author role mapped to BUILTIN\Administrators by SID.
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.FabrikamId -RoleName 'Fabrikam-Reader' -Permission Read -IdentityGroup 'BUILTIN\Users'
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.FabrikamId -RoleName 'Fabrikam-Admins' -Permission Author -IdentityGroup 'S-1-5-32-544'
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-StepMaintainer' -Permission StepMaintainer -IdentityGroup 'LAB\Contoso-StepMaintainers'
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-Admin' -Permission Admin -IdentityGroup 'LAB\Contoso-Admins'
        }
    }

    It 'Gives <Name> the expected permissions' -ForEach @(
        @{ Name = 'an administrator'; Roles = @('Administrator'); Expected = @{ Contoso = 'Author'; Fabrikam = 'Author' } }
        @{ Name = 'a Contoso reader'; Roles = @('SqlWizard-User', 'Contoso-Reader'); Expected = @{ Contoso = 'Read' } }
        @{ Name = 'a caller with a Read and an Author role'; Roles = @('Contoso-Reader', 'Contoso-Author'); Expected = @{ Contoso = 'Author' } }
        @{ Name = 'a role name in another case'; Roles = @('contoso-author'); Expected = @{ Contoso = 'Author' } }
        @{ Name = 'a caller without customer roles'; Roles = @('SqlWizard-User'); Expected = @{} }
        @{ Name = 'a Windows user with the SID of a group entered by name'; Roles = @('SqlWizard-User', 'S-1-5-32-545'); Expected = @{ Fabrikam = 'Read' } }
        @{ Name = 'a Windows user with the SID of a group entered as SID'; Roles = @('S-1-5-32-545', 'S-1-5-32-544'); Expected = @{ Fabrikam = 'Author' } }
        @{ Name = 'a Windows user whose groups map to no customer'; Roles = @('SqlWizard-User', 'S-1-5-11', 'S-1-1-0'); Expected = @{} }
        @{ Name = 'a Contoso step maintainer, who reads the customer'; Roles = @('SqlWizard-User', 'Contoso-StepMaintainer'); Expected = @{ Contoso = 'Read' } }
        @{ Name = 'a Contoso admin, whose Admin role counts as Author'; Roles = @('SqlWizard-User', 'Contoso-Admin'); Expected = @{ Contoso = 'Author' } }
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

Describe 'Get-SqlWizardCustomerAccess -Administered' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'administered.db')
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-Admin' -Permission Admin -IdentityGroup 'LAB\Contoso-Admins'
        }
    }

    It 'Returns the customers <Name> may administer' -ForEach @(
        @{ Name = 'an administrator'; Roles = @('Administrator'); Expected = @('Contoso', 'Fabrikam') }
        @{ Name = 'a Contoso admin'; Roles = @('SqlWizard-User', 'Contoso-Admin'); Expected = @('Contoso') }
        @{ Name = 'a Contoso author'; Roles = @('SqlWizard-User', 'Contoso-Author'); Expected = @() }
    ) {
        $access = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Roles = $Roles } -ScriptBlock {
            param ($Data, $Roles)
            $context = New-SqlWizardDataContext -UserName 'tester' -Role $Roles -DatabasePath $Data.DatabasePath
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                Get-SqlWizardCustomerAccess -Context $context -Connection $connection -Administered
            }
            finally {
                $connection.Dispose()
            }
        }

        $customerIds = @{ Contoso = $script:data.ContosoId; Fabrikam = $script:data.FabrikamId }
        $access.Count | Should -Be $Expected.Count
        foreach ($customer in $Expected) {
            $access[$customerIds[$customer]] | Should -Be 'Admin'
        }
    }
}

Describe 'Get-SqlWizardCustomerAccess -StepMaintained' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'stepmaintained.db')
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-StepMaintainer' -Permission StepMaintainer -IdentityGroup 'LAB\Contoso-StepMaintainers'
        }
    }

    It 'Returns the customers whose steps <Name> maintains' -ForEach @(
        @{ Name = 'an administrator'; Roles = @('Administrator'); Expected = @('Contoso', 'Fabrikam') }
        @{ Name = 'a Contoso step maintainer'; Roles = @('SqlWizard-User', 'Contoso-StepMaintainer'); Expected = @('Contoso') }
        @{ Name = 'a Contoso author'; Roles = @('SqlWizard-User', 'Contoso-Author'); Expected = @() }
    ) {
        $access = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Roles = $Roles } -ScriptBlock {
            param ($Data, $Roles)
            $context = New-SqlWizardDataContext -UserName 'tester' -Role $Roles -DatabasePath $Data.DatabasePath
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                Get-SqlWizardCustomerAccess -Context $context -Connection $connection -StepMaintained
            }
            finally {
                $connection.Dispose()
            }
        }

        $customerIds = @{ Contoso = $script:data.ContosoId; Fabrikam = $script:data.FabrikamId }
        $access.Count | Should -Be $Expected.Count
        foreach ($customer in $Expected) {
            $access[$customerIds[$customer]] | Should -Be 'StepMaintainer'
        }
    }
}
