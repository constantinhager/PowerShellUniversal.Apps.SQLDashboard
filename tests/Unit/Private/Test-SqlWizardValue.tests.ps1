BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Test-SqlWizardValue' -Tag 'Unit' {
    It 'Accepts <Kind> <Value>' -ForEach @(
        @{ Kind = 'CustomerName'; Value = 'Contoso-EU' }
        @{ Kind = 'DefinitionName'; Value = 'PRD-SQL-01' }
        @{ Kind = 'ProfileName'; Value = 'Prod-Frankfurt' }
        @{ Kind = 'TeamName'; Value = 'Network2' }
        @{ Kind = 'DistinguishedName'; Value = 'OU=SQL gMSAs,OU=SqlWizardLab,DC=sqlwizard,DC=lab' }
        @{ Kind = 'DistinguishedName'; Value = 'CN=Managed Service Accounts,DC=contoso,DC=com' }
        @{ Kind = 'ComputerName'; Value = 'SQL01' }
        @{ Kind = 'ComputerName'; Value = 'SQL-PRD-NODE-01' }
        @{ Kind = 'InstanceName'; Value = 'MSSQLSERVER' }
        @{ Kind = 'InstanceName'; Value = 'Sales_2022' }
        @{ Kind = 'DomainName'; Value = 'corp.contoso.com' }
        @{ Kind = 'UncPath'; Value = '\\fileserver\media\SQL2022' }
        @{ Kind = 'LocalPath'; Value = 'S:\MSSQL\Data' }
        @{ Kind = 'LocalPath'; Value = 'T:\' }
        @{ Kind = 'TcpPort'; Value = 1433 }
        @{ Kind = 'TcpPort'; Value = '50000' }
        @{ Kind = 'GmsaAccount'; Value = 'CONTOSO\sqlprd01$' }
        @{ Kind = 'DomainUserAccount'; Value = 'CONTOSO\svc-sql' }
        @{ Kind = 'WindowsGroup'; Value = 'CONTOSO\SQL Admins' }
        @{ Kind = 'SecretName'; Value = 'Prod.SqlSa' }
        @{ Kind = 'Collation'; Value = 'SQL_Latin1_General_CP1_CI_AS' }
        @{ Kind = 'Thumbprint'; Value = '0123456789abcdef0123456789ABCDEF01234567' }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Kind = $Kind; Value = $Value } -ScriptBlock {
            param ($Kind, $Value)
            Test-SqlWizardValue -Kind $Kind -Value $Value | Should -BeNullOrEmpty
        }
    }

    It 'Rejects <Kind> <Case>' -ForEach @(
        @{ Kind = 'CustomerName'; Case = 'with a space'; Value = 'Contoso EU' }
        @{ Kind = 'DefinitionName'; Case = 'starting with a hyphen'; Value = '-PRD' }
        @{ Kind = 'DefinitionName'; Case = 'of 64 characters'; Value = ('A' * 64) }
        @{ Kind = 'DefinitionName'; Case = 'with an injection'; Value = "x'; Remove-Item C:\ -Recurse; '" }
        @{ Kind = 'ProfileName'; Case = 'of 33 characters'; Value = ('A' * 33) }
        @{ Kind = 'ProfileName'; Case = 'with a space'; Value = 'Prod Frankfurt' }
        @{ Kind = 'TeamName'; Case = 'with a hyphen'; Value = 'AD-Team' }
        @{ Kind = 'TeamName'; Case = 'starting with a digit'; Value = '2ndLevel' }
        @{ Kind = 'DistinguishedName'; Case = 'without an OU'; Value = 'DC=contoso,DC=com' }
        @{ Kind = 'DistinguishedName'; Case = 'as a DNS name'; Value = 'contoso.com/SQL' }
        @{ Kind = 'ComputerName'; Case = 'of 16 characters'; Value = ('S' * 16) }
        @{ Kind = 'ComputerName'; Case = 'of digits only'; Value = '12345' }
        @{ Kind = 'ComputerName'; Case = 'ending with a hyphen'; Value = 'SQL01-' }
        @{ Kind = 'ComputerName'; Case = 'with a dot'; Value = 'sql01.contoso.com' }
        @{ Kind = 'InstanceName'; Case = 'starting with a digit'; Value = '1Sales' }
        @{ Kind = 'InstanceName'; Case = 'with a hyphen'; Value = 'Sales-1' }
        @{ Kind = 'InstanceName'; Case = 'named DEFAULT'; Value = 'Default' }
        @{ Kind = 'DomainName'; Case = 'without a dot'; Value = 'CONTOSO' }
        @{ Kind = 'UncPath'; Case = 'as a local path'; Value = 'D:\media' }
        @{ Kind = 'UncPath'; Case = 'with a parent segment'; Value = '\\fileserver\media\..\secrets' }
        @{ Kind = 'LocalPath'; Case = 'with a parent segment'; Value = 'S:\Data\..\Windows' }
        @{ Kind = 'LocalPath'; Case = 'on a UNC share'; Value = '\\server\share\data' }
        @{ Kind = 'LocalPath'; Case = 'on drive A'; Value = 'A:\Data' }
        @{ Kind = 'LocalPath'; Case = 'with a wildcard'; Value = 'S:\Data*' }
        @{ Kind = 'LocalPath'; Case = 'with a line break'; Value = "S:\Data`nT:\Log" }
        @{ Kind = 'TcpPort'; Case = 'below 1024'; Value = 80 }
        @{ Kind = 'TcpPort'; Case = 'above 65535'; Value = 70000 }
        @{ Kind = 'TcpPort'; Case = 'reserved for the Browser'; Value = 1434 }
        @{ Kind = 'TcpPort'; Case = 'reserved for WinRM'; Value = 5985 }
        @{ Kind = 'TcpPort'; Case = 'with a sign'; Value = '+1433' }
        @{ Kind = 'GmsaAccount'; Case = 'without the dollar sign'; Value = 'CONTOSO\sqlprd01' }
        @{ Kind = 'GmsaAccount'; Case = 'without a domain'; Value = 'sqlprd01$' }
        @{ Kind = 'DomainUserAccount'; Case = 'ending with a dollar sign'; Value = 'CONTOSO\sqlprd01$' }
        @{ Kind = 'DomainUserAccount'; Case = 'as a UPN'; Value = 'svc-sql@contoso.com' }
        @{ Kind = 'DomainUserAccount'; Case = 'with a 21-character name'; Value = ('CONTOSO\' + ('u' * 21)) }
        @{ Kind = 'WindowsGroup'; Case = 'with a trailing space'; Value = 'CONTOSO\SQL Admins ' }
        @{ Kind = 'SecretName'; Case = 'looking like a password'; Value = 'P@ssw0rd!' }
        @{ Kind = 'Collation'; Case = 'with a space'; Value = 'Latin1 General' }
        @{ Kind = 'Collation'; Case = 'that SQL Server does not know'; Value = 'Test' }
        @{ Kind = 'Collation'; Case = 'in the wrong case'; Value = 'latin1_general_ci_as' }
        @{ Kind = 'Thumbprint'; Case = 'of 39 characters'; Value = ('A' * 39) }
        @{ Kind = 'SecretName'; Case = 'that is empty'; Value = '' }
        @{ Kind = 'ComputerName'; Case = 'that is null'; Value = $null }
        @{ Kind = 'ComputerName'; Case = 'given as a list'; Value = @('SQL1', 'SQL2') }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Kind = $Kind; Value = $Value } -ScriptBlock {
            param ($Kind, $Value)
            Test-SqlWizardValue -Kind $Kind -Value $Value | Should -Not -BeNullOrEmpty
        }
    }
}

Describe 'Test-SqlWizardValue collations' -Tag 'Unit' {
    It 'Names the right spelling of a collation written in another case' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            Test-SqlWizardValue -Kind Collation -Value 'latin1_general_ci_as' | Should -BeExactly 'Write the collation as Latin1_General_CI_AS.'
        }
    }

    It 'Says that an unknown name is no collation and points to the list' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            Test-SqlWizardValue -Kind Collation -Value 'Test' | Should -BeExactly 'Test is not a SQL Server collation. Choose one from the list, for example Latin1_General_CI_AS.'
        }
    }
}
