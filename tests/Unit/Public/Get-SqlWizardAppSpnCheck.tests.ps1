BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The bundled native SQLite library is the Windows x64 build; the LDAP search is Windows only.
Describe 'Get-SqlWizardAppSpnCheck' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'spn-check.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        $script:gmsa = @{ type = 'Gmsa'; name = 'CONTOSO\sqldev01$' }
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    BeforeEach {
        Mock -ModuleName $script:moduleName -CommandName Find-SqlWizardSpnHolder -MockWith { }
    }

    It 'Builds the port and instance SPNs of a <Kind> instance' -ForEach @(
        @{ Kind = 'default'; Instance = 'MSSQLSERVER'; Expected = @('MSSQLSvc/SQL01.contoso.com:1433', 'MSSQLSvc/SQL01.contoso.com') }
        @{ Kind = 'named'; Instance = 'VA'; Expected = @('MSSQLSvc/SQL01.contoso.com:1433', 'MSSQLSvc/SQL01.contoso.com:VA') }
    ) {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        $rows = @(Get-SqlWizardAppSpnCheck -Domain 'contoso.com' -ComputerName 'SQL01' -InstanceName $Instance -TcpPort 1433 -EngineAccount $script:gmsa)

        $rows.Spn | Should -Be $Expected
        $rows.Status | Should -Be @('Free', 'Free')
        $rows.Account | Should -Be @('CONTOSO\sqldev01$', 'CONTOSO\sqldev01$')
    }

    It 'Marks an SPN that another account holds as a conflict with the setspn -D command' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        Mock -ModuleName $script:moduleName -CommandName Find-SqlWizardSpnHolder -ParameterFilter { $Spn -eq 'MSSQLSvc/SQL01.contoso.com:1433' } -MockWith { 'SQL01$' }
        Mock -ModuleName $script:moduleName -CommandName Find-SqlWizardSpnHolder -ParameterFilter { $Spn -eq 'MSSQLSvc/SQL01.contoso.com' } -MockWith { 'sqldev01$' }

        $rows = @(Get-SqlWizardAppSpnCheck -Domain 'contoso.com' -ComputerName 'SQL01' -InstanceName 'MSSQLSERVER' -TcpPort 1433 -EngineAccount $script:gmsa)

        $rows[0].Status | Should -Be 'Conflict'
        $rows[0].Holder | Should -Be @('SQL01$')
        $rows[0].Command | Should -Be @('setspn -D MSSQLSvc/SQL01.contoso.com:1433 SQL01$')
        $rows[1].Status | Should -Be 'Registered'
        $rows[1].Command.Count | Should -Be 0
    }

    It 'Expects the SPNs of a virtual account on the computer account of each node' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        Mock -ModuleName $script:moduleName -CommandName Find-SqlWizardSpnHolder -MockWith { "$(($Spn -split '[/.]')[1])`$" }

        $rows = @(Get-SqlWizardAppSpnCheck -Domain 'contoso.com' -ComputerName 'SQL01', 'SQL02' -InstanceName 'VA' -TcpPort 14330 -EngineAccount @{ type = 'Virtual' })

        $rows.Count | Should -Be 4
        $rows.Status | Should -Be @('Registered', 'Registered', 'Registered', 'Registered')
        $rows[2].Account | Should -Be 'SQL02$ (computer account)'
    }

    It 'Explains that the install checks the SPNs when AD cannot be searched' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        Mock -ModuleName $script:moduleName -CommandName Find-SqlWizardSpnHolder -MockWith { throw 'The server is not operational.' }

        { Get-SqlWizardAppSpnCheck -Domain 'contoso.com' -ComputerName 'SQL01' -InstanceName 'MSSQLSERVER' -TcpPort 1433 -EngineAccount $script:gmsa } |
            Should -Throw '*AD cannot be searched*checked during the install*not operational*'
    }

    It 'Refuses <Name> without searching AD' -ForEach @(
        @{ Name = 'a user who is only a Reader'; User = 'bob'; Roles = @('SqlWizard-User', 'Contoso-Reader'); Domain = 'contoso.com'; Computer = 'SQL01'; Port = 1433; Message = '*Only an Author*' }
        @{ Name = 'an invalid domain'; User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author'); Domain = 'contoso'; Computer = 'SQL01'; Port = 1433; Message = 'Domain:*' }
        @{ Name = 'an invalid computer name'; User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author'); Domain = 'contoso.com'; Computer = 'SQL01)(x=*'; Port = 1433; Message = 'Computer name:*' }
        @{ Name = 'a reserved port'; User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author'); Domain = 'contoso.com'; Computer = 'SQL01'; Port = 1434; Message = 'TCP port:*' }
    ) {
        { Get-SqlWizardAppSpnCheck -Domain $Domain -ComputerName $Computer -InstanceName 'MSSQLSERVER' -TcpPort $Port -EngineAccount $script:gmsa } | Should -Throw $Message
        Should -Invoke -ModuleName $script:moduleName -CommandName Find-SqlWizardSpnHolder -Times 0 -Exactly
    }
}
