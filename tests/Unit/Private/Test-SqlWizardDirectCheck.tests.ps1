BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Test-SqlWizardDirectCheck' -Tag 'Unit' {
    BeforeAll {
        $script:sid = @{
            SQLN1 = 'S-1-5-21-1000-2000-3000-1101'
            SQLN2 = 'S-1-5-21-1000-2000-3000-1102'
            Group = 'S-1-5-21-1000-2000-3000-1200'
        }
        # msDS-GroupMSAMembership as AD returns it: a binary security descriptor with one allow ACE per principal.
        $script:membership = {
            param ([string[]]$Sid)
            $acl = [System.Security.AccessControl.RawAcl]::new(2, $Sid.Count)
            foreach ($value in $Sid) {
                $acl.InsertAce($acl.Count, [System.Security.AccessControl.CommonAce]::new([System.Security.AccessControl.AceFlags]::None, [System.Security.AccessControl.AceQualifier]::AccessAllowed, 983551, [System.Security.Principal.SecurityIdentifier]::new($value), $false, $null))
            }
            $descriptor = [System.Security.AccessControl.RawSecurityDescriptor]::new([System.Security.AccessControl.ControlFlags]::DiscretionaryAclPresent, [System.Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'), $null, $null, $acl)
            $bytes = [byte[]]::new($descriptor.BinaryLength)
            $descriptor.GetBinaryForm($bytes, 0)
            , $bytes
        }
        $script:sidBytes = {
            param ([string]$Value)
            $identifier = [System.Security.Principal.SecurityIdentifier]::new($Value)
            $bytes = [byte[]]::new($identifier.BinaryLength)
            $identifier.GetBinaryForm($bytes, 0)
            , $bytes
        }
        $script:gmsaCheck = @{ kind = 'Gmsa'; domain = 'contoso.com'; samAccountName = 'sqlerp01$'; allowed = @('SQLN1$', 'SQLN2$') }
        $script:spnCheck = @{ kind = 'Spn'; domain = 'contoso.com'; account = 'sqlerp01$'; spns = @('MSSQLSvc/SQLN1.contoso.com', 'MSSQLSvc/SQLN1.contoso.com:1433') }
        $script:test = {
            param ([hashtable]$Check)
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Check = $Check } -ScriptBlock {
                param ($Check)
                Test-SqlWizardDirectCheck -Check $Check
            }
        }
        # Anything not mocked more specifically finds nothing, like a group search for a computer's SID.
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -MockWith { }
        $script:computerSid = @{ SQLN1 = (& $script:sidBytes $script:sid.SQLN1); SQLN2 = (& $script:sidBytes $script:sid.SQLN2) }
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Filter -like '(&(objectCategory=computer)*' } -MockWith {
            $name = $Filter -replace '^.*\(sAMAccountName=(.+)\$\)\)$', '$1'
            if ($name -eq 'SQLN9') { return }
            [pscustomobject]@{ DistinguishedName = "CN=$name,OU=SQL,DC=contoso,DC=com"; objectSid = @(, $script:computerSid[$name]) }
        }
    }

    It 'Fulfils the gMSA check when every node is allowed directly' {
        $script:allowedBytes = & $script:membership @($script:sid.SQLN1, $script:sid.SQLN2)
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Filter -like '(&(objectClass=msDS-GroupManagedServiceAccount)*' } -MockWith {
            [pscustomobject]@{ DistinguishedName = 'CN=sqlerp01,CN=Managed Service Accounts,DC=contoso,DC=com'; 'msDS-GroupMSAMembership' = @(, $script:allowedBytes) }
        }

        $result = & $script:test $script:gmsaCheck

        $result.Outcome | Should -BeExactly 'Fulfilled'
        $result.Message | Should -BeLike '*sqlerp01$ exists; SQLN1$, SQLN2$ may retrieve*'
        Should -Invoke -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Domain -eq 'contoso.com' -and $Filter -eq '(&(objectClass=msDS-GroupManagedServiceAccount)(sAMAccountName=sqlerp01$))' }
    }

    It 'Fulfils the gMSA check for a node allowed through a group' {
        $script:allowedBytes = & $script:membership @($script:sid.SQLN1, $script:sid.Group)
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Filter -like '(&(objectClass=msDS-GroupManagedServiceAccount)*' } -MockWith {
            [pscustomobject]@{ DistinguishedName = 'CN=sqlerp01,DC=contoso,DC=com'; 'msDS-GroupMSAMembership' = @(, $script:allowedBytes) }
        }
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Filter -like '(&(objectCategory=group)*' } -MockWith {
            if ($Filter -like "*$($script:sid.Group)*") { [pscustomobject]@{ DistinguishedName = 'CN=SQL Nodes,OU=Groups,DC=contoso,DC=com' } }
        }
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Filter -like '*memberOf:1.2.840.113556.1.4.1941:=*' } -MockWith {
            if ($Filter -like "*$($script:sid.SQLN2)*") { [pscustomobject]@{ DistinguishedName = 'CN=SQLN2,OU=SQL,DC=contoso,DC=com' } }
        }

        (& $script:test $script:gmsaCheck).Outcome | Should -BeExactly 'Fulfilled'
    }

    It 'Leaves the gMSA check open while the gMSA is missing, unreadable, or a node is not allowed' {
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Filter -like '(&(objectClass=msDS-GroupManagedServiceAccount)*' } -MockWith { }
        (& $script:test $script:gmsaCheck).Message | Should -BeExactly 'The gMSA sqlerp01$ does not exist.'

        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Filter -like '(&(objectClass=msDS-GroupManagedServiceAccount)*' } -MockWith {
            [pscustomobject]@{ DistinguishedName = 'CN=sqlerp01,DC=contoso,DC=com'; 'msDS-GroupMSAMembership' = @() }
        }
        (& $script:test $script:gmsaCheck).Message | Should -BeLike '*PSU may not read that list (msDS-GroupMSAMembership).'

        $script:allowedBytes = & $script:membership @($script:sid.SQLN1)
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Filter -like '(&(objectClass=msDS-GroupManagedServiceAccount)*' } -MockWith {
            [pscustomobject]@{ DistinguishedName = 'CN=sqlerp01,DC=contoso,DC=com'; 'msDS-GroupMSAMembership' = @(, $script:allowedBytes) }
        }
        $result = & $script:test @{ kind = 'Gmsa'; domain = 'contoso.com'; samAccountName = 'sqlerp01$'; allowed = @('SQLN1$', 'SQLN2$', 'SQLN9$') }

        $result.Outcome | Should -BeExactly 'Open'
        $result.Message | Should -BeLike '*but SQLN2$, SQLN9$ (no such computer) may not retrieve its password.'
    }

    It 'Fulfils the SPN check when the account holds every SPN and no other account does' {
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Filter -like '(servicePrincipalName=*' } -MockWith { [pscustomobject]@{ DistinguishedName = 'CN=sqlerp01'; sAMAccountName = @('sqlerp01$') } }

        (& $script:test $script:spnCheck).Outcome | Should -BeExactly 'Fulfilled'
    }

    It 'Leaves the SPN check open for a missing SPN and for one another account holds' {
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Filter -like '(servicePrincipalName=*:1433)' } -MockWith { [pscustomobject]@{ DistinguishedName = 'CN=olduser'; sAMAccountName = @('olduser') } }
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Filter -eq '(servicePrincipalName=MSSQLSvc/SQLN1.contoso.com)' } -MockWith { }

        $result = & $script:test $script:spnCheck

        $result.Outcome | Should -BeExactly 'Open'
        $result.Message | Should -BeExactly 'On sqlerp01$: MSSQLSvc/SQLN1.contoso.com is not registered; MSSQLSvc/SQLN1.contoso.com:1433 is held by olduser.'
    }

    It 'Escapes LDAP filter characters in names' {
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Filter -like '(&(objectClass=msDS-GroupManagedServiceAccount)*' } -MockWith { }

        $null = & $script:test @{ kind = 'Gmsa'; domain = 'contoso.com'; samAccountName = 'a*)(b$'; allowed = @() }

        Should -Invoke -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Filter -eq '(&(objectClass=msDS-GroupManagedServiceAccount)(sAMAccountName=a\2a\29\28b$))' }
    }

    It 'Returns Error when AD cannot be asked, and for an unknown kind' {
        Mock -ModuleName $script:moduleName -CommandName Search-SqlWizardDirectory -ParameterFilter { $Filter -like '(&(objectClass=msDS-GroupManagedServiceAccount)*' } -MockWith { throw 'The server is not operational.' }

        $result = & $script:test $script:gmsaCheck

        $result.Outcome | Should -BeExactly 'Error'
        $result.Message | Should -BeExactly 'AD could not be asked: The server is not operational.'
        (& $script:test @{ kind = 'Dns' }).Outcome | Should -BeExactly 'Error'
    }
}
