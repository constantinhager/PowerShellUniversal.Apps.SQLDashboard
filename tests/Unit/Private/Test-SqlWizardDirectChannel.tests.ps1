BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Test-SqlWizardDirectChannel' -Tag 'Unit' {
    BeforeAll {
        $script:test = {
            param ([string]$Domain)
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Domain = $Domain } -ScriptBlock {
                param ($Domain)
                Test-SqlWizardDirectChannel -Domain $Domain
            }
        }
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $RootDse } -MockWith { [pscustomobject]@{ DomainName = 'contoso.com'; DnsHostName = 'DC1.contoso.com'; DefaultNamingContext = 'DC=contoso,DC=com' } }
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Filter -like '(servicePrincipalName=*' } -MockWith { [pscustomobject]@{ DistinguishedName = 'CN=sqlerp01'; sAMAccountName = @('sqlerp01$') } }
    }

    It 'Succeeds when the domain, a gMSA membership, and an SPN can be read' {
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Filter -like '(objectClass=msDS-GroupManagedServiceAccount)' } -MockWith { [pscustomobject]@{ DistinguishedName = 'CN=sqlerp01'; sAMAccountName = @('sqlerp01$'); 'msDS-GroupMSAMembership' = @(, [byte[]](1, 0)) } }

        $result = & $script:test 'contoso.com'

        $result.Success | Should -BeTrue
        $result.Checks.Count | Should -Be 3
        $result.Checks[0].Detail | Should -BeExactly 'Domain contoso.com, domain controller DC1.contoso.com.'
        $result.Identity | Should -Not -BeNullOrEmpty
        Should -Invoke -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $RootDse -and $Domain -eq 'contoso.com' }
    }

    It 'Fails when the gMSA membership cannot be read, and asks the host domain without a setting' {
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Filter -like '(objectClass=msDS-GroupManagedServiceAccount)' } -MockWith { [pscustomobject]@{ DistinguishedName = 'CN=sqlerp01'; sAMAccountName = @('sqlerp01$'); 'msDS-GroupMSAMembership' = @() } }

        $result = & $script:test ''

        $result.Success | Should -BeFalse
        $result.Checks[1].Passed | Should -BeFalse
        $result.Checks[1].Detail | Should -BeLike '*may not read it*'
        Should -Invoke -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $RootDse -and -not $Domain }
    }

    It 'Marks nothing to read as neither passed nor failed' {
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Filter -like '(objectClass=msDS-GroupManagedServiceAccount)' } -MockWith { }

        $result = & $script:test 'contoso.com'

        $result.Success | Should -BeTrue
        $result.Checks[1].Passed | Should -BeNullOrEmpty
    }

    It 'Fails when the domain cannot be reached and reads nothing else' {
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $RootDse } -MockWith { throw 'The server is not operational.' }

        $result = & $script:test 'fabrikam.com'

        $result.Success | Should -BeFalse
        $result.Checks.Count | Should -Be 1
        $result.Checks[0].Detail | Should -BeExactly 'The domain fabrikam.com cannot be reached: The server is not operational.'
    }
}
