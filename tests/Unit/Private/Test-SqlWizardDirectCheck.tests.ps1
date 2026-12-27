BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
    $script:adStubs = @(Add-SqlWizardTestAdStub)
}

AfterAll {
    foreach ($commandName in $script:adStubs) {
        Remove-Item -Path "Function:\global:$commandName" -ErrorAction SilentlyContinue
    }
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Test-SqlWizardDirectCheck' -Tag 'Unit' {
    BeforeAll {
        $script:gmsaCheck = @{ kind = 'Gmsa'; domain = 'contoso.com'; samAccountName = 'sqlerp01$'; allowed = @('SQLN1$', 'SQLN2$') }
        $script:spnCheck = @{ kind = 'Spn'; domain = 'contoso.com'; account = 'sqlerp01$'; spns = @('MSSQLSvc/SQLN1.contoso.com', 'MSSQLSvc/SQLN1.contoso.com:1433') }
        $script:test = {
            param ([hashtable]$Check)
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Check = $Check } -ScriptBlock {
                param ($Check)
                Test-SqlWizardDirectCheck -Check $Check
            }
        }
        Mock -ModuleName $script:moduleName -CommandName Get-ADComputer -MockWith {
            $name = $LDAPFilter -replace '^\(sAMAccountName=(.+)\$\)$', '$1'
            if ($name -eq 'SQLN9') { return }
            [pscustomobject]@{ DistinguishedName = "CN=$name,OU=SQL,DC=contoso,DC=com" }
        }
    }

    It 'Fulfils the gMSA check when the gMSA exists and every node may retrieve its password' {
        Mock -ModuleName $script:moduleName -CommandName Get-ADServiceAccount -MockWith {
            [pscustomobject]@{ SamAccountName = 'sqlerp01$'; PrincipalsAllowedToRetrieveManagedPassword = @('CN=SQLN1,OU=SQL,DC=contoso,DC=com', 'CN=SQLN2,OU=SQL,DC=contoso,DC=com') }
        }

        $result = & $script:test $script:gmsaCheck

        $result.Outcome | Should -BeExactly 'Fulfilled'
        $result.Message | Should -BeLike '*sqlerp01$ exists; SQLN1$, SQLN2$ may retrieve*'
        Should -Invoke -ModuleName $script:moduleName -CommandName Get-ADServiceAccount -ParameterFilter { $LDAPFilter -eq '(sAMAccountName=sqlerp01$)' -and $Server -eq 'contoso.com' }
    }

    It 'Leaves the gMSA check open while the gMSA is missing or a node may not retrieve its password' {
        Mock -ModuleName $script:moduleName -CommandName Get-ADServiceAccount -MockWith { }
        (& $script:test $script:gmsaCheck).Message | Should -BeExactly 'The gMSA sqlerp01$ does not exist.'

        Mock -ModuleName $script:moduleName -CommandName Get-ADServiceAccount -MockWith {
            [pscustomobject]@{ SamAccountName = 'sqlerp01$'; PrincipalsAllowedToRetrieveManagedPassword = @('CN=SQLN1,OU=SQL,DC=contoso,DC=com') }
        }
        $result = & $script:test @{ kind = 'Gmsa'; domain = 'contoso.com'; samAccountName = 'sqlerp01$'; allowed = @('SQLN1$', 'SQLN2$', 'SQLN9$') }

        $result.Outcome | Should -BeExactly 'Open'
        $result.Message | Should -BeLike '*but SQLN2$, SQLN9$ (no such computer) may not retrieve its password.'
    }

    It 'Fulfils the SPN check when the account holds every SPN and no other account does' {
        Mock -ModuleName $script:moduleName -CommandName Get-ADObject -MockWith { [pscustomobject]@{ sAMAccountName = 'sqlerp01$' } }

        (& $script:test $script:spnCheck).Outcome | Should -BeExactly 'Fulfilled'
    }

    It 'Leaves the SPN check open for a missing SPN and for one another account holds' {
        Mock -ModuleName $script:moduleName -CommandName Get-ADObject -ParameterFilter { $LDAPFilter -like '*:1433)' } -MockWith { [pscustomobject]@{ sAMAccountName = 'olduser' } }
        Mock -ModuleName $script:moduleName -CommandName Get-ADObject -MockWith { }

        $result = & $script:test $script:spnCheck

        $result.Outcome | Should -BeExactly 'Open'
        $result.Message | Should -BeExactly 'On sqlerp01$: MSSQLSvc/SQLN1.contoso.com is not registered; MSSQLSvc/SQLN1.contoso.com:1433 is held by olduser.'
    }

    It 'Escapes LDAP filter characters in names' {
        Mock -ModuleName $script:moduleName -CommandName Get-ADServiceAccount -MockWith { }

        $null = & $script:test @{ kind = 'Gmsa'; domain = 'contoso.com'; samAccountName = 'a*)(b$'; allowed = @() }

        Should -Invoke -ModuleName $script:moduleName -CommandName Get-ADServiceAccount -ParameterFilter { $LDAPFilter -eq '(sAMAccountName=a\2a\29\28b$)' }
    }

    It 'Returns Error when AD cannot be asked, and for an unknown kind' {
        Mock -ModuleName $script:moduleName -CommandName Get-ADServiceAccount -MockWith { throw 'Unable to contact the server.' }

        $result = & $script:test $script:gmsaCheck

        $result.Outcome | Should -BeExactly 'Error'
        $result.Message | Should -BeExactly 'AD could not be asked: Unable to contact the server.'
        (& $script:test @{ kind = 'Dns' }).Outcome | Should -BeExactly 'Error'
    }
}
