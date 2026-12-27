BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardOwnerTeamRequest' -Tag 'Unit' {
    BeforeAll {
        $script:configurations = @(
            [pscustomobject]@{ ComputerName = 'SQLN1'; Settings = @{ domain = 'contoso.com'; instanceName = 'MSSQLSERVER'; tcpPort = 1433; registerSpn = $true; engineAccount = @{ type = 'Gmsa'; name = 'CONTOSO\sqlerp01$' }; agentAccount = @{ type = 'Gmsa'; name = 'CONTOSO\sqlerp01$' } } }
            [pscustomobject]@{ ComputerName = 'SQLN2'; Settings = @{ domain = 'contoso.com'; instanceName = 'ERP'; tcpPort = 14330; registerSpn = $true; engineAccount = @{ type = 'Gmsa'; name = 'CONTOSO\sqlerp01$' }; agentAccount = @{ type = 'Virtual' }; ciName = "O'Brien" } }
        )
        $script:builtIn = {
            param ([string]$Name, [string]$Mode, [string]$Team = 'AD')
            [pscustomobject]@{ BuiltIn = $true; Name = $Name; OwnerTeam = $Team; Mode = $Mode; ModeOrigin = 'Prod'; Selected = $false }
        }
    }

    It 'Asks the AD team once per gMSA, in the Managed Service Accounts container without a gMSA OU' {
        $requests = @(InModuleScope -ModuleName $script:moduleName -Parameters @{ Choice = @(& $script:builtIn 'GmsaAccount' 'Handoff'); Configuration = $script:configurations } -ScriptBlock {
                param ($Choice, $Configuration)
                Get-SqlWizardOwnerTeamRequest -Choice $Choice -Configuration $Configuration
            })

        $requests.Count | Should -Be 1
        $requests[0].Team | Should -BeExactly 'AD'
        $requests[0].Origin | Should -BeExactly 'Prod'
        $requests[0].Title | Should -BeExactly 'Create the gMSA sqlerp01$'
        $requests[0].Details | Should -Contain 'OU: CN=Managed Service Accounts,DC=contoso,DC=com'
        $requests[0].Details | Should -Contain 'Allowed to retrieve the password: SQLN1$, SQLN2$'
        $requests[0].Script | Should -BeLike "*New-ADServiceAccount -Name 'sqlerp01' -SamAccountName 'sqlerp01$' -DNSHostName 'sqlerp01.contoso.com' -Path 'CN=Managed Service Accounts,DC=contoso,DC=com'*"
        $requests[0].Script | Should -BeLike "*`$nodes = @('SQLN1$', 'SQLN2$')*"
        # WP16 slice 3: what the direct channel asks AD.
        $requests[0].Check.kind | Should -BeExactly 'Gmsa'
        $requests[0].Check.samAccountName | Should -BeExactly 'sqlerp01$'
        $requests[0].Check.allowed | Should -Be @('SQLN1$', 'SQLN2$')
    }

    It 'Puts the gMSA into the gMSA OU of the settings' {
        $configuration = @([pscustomobject]@{ ComputerName = 'SQLN1'; Settings = @{ domain = 'contoso.com'; gmsaOu = 'OU=SQL,DC=contoso,DC=com'; engineAccount = @{ type = 'Gmsa'; name = 'CONTOSO\sqlerp01$' } } })
        $request = InModuleScope -ModuleName $script:moduleName -Parameters @{ Choice = @(& $script:builtIn 'GmsaAccount' 'Handoff'); Configuration = $configuration } -ScriptBlock {
            param ($Choice, $Configuration)
            Get-SqlWizardOwnerTeamRequest -Choice $Choice -Configuration $Configuration
        }

        $request.Details | Should -Contain 'OU: OU=SQL,DC=contoso,DC=com'
    }

    It 'Asks for the SPNs per account, derived from node, domain, instance, and port' {
        $requests = @(InModuleScope -ModuleName $script:moduleName -Parameters @{ Choice = @(& $script:builtIn 'Spn' 'Handoff'); Configuration = $script:configurations } -ScriptBlock {
                param ($Choice, $Configuration)
                Get-SqlWizardOwnerTeamRequest -Choice $Choice -Configuration $Configuration
            })

        $requests.Count | Should -Be 1
        $requests[0].Title | Should -BeExactly 'Register the SPNs on sqlerp01$'
        $requests[0].Details | Should -Be @('MSSQLSvc/SQLN1.contoso.com', 'MSSQLSvc/SQLN1.contoso.com:1433', 'MSSQLSvc/SQLN2.contoso.com:ERP', 'MSSQLSvc/SQLN2.contoso.com:14330')
        $requests[0].Script | Should -BeLike "*Set-ADObject -Identity `$account -Add @{ servicePrincipalName = `$spn }*"
        $requests[0].Check.kind | Should -BeExactly 'Spn'
        $requests[0].Check.account | Should -BeExactly 'sqlerp01$'
        $requests[0].Check.spns | Should -Be $requests[0].Details
    }

    It 'Gives an entry without request or script for a step in Verify' {
        $requests = @(InModuleScope -ModuleName $script:moduleName -Parameters @{ Choice = @(& $script:builtIn 'GmsaAccount' 'Verify'); Configuration = $script:configurations } -ScriptBlock {
                param ($Choice, $Configuration)
                Get-SqlWizardOwnerTeamRequest -Choice $Choice -Configuration $Configuration
            })

        $requests[0].Mode | Should -BeExactly 'Verify'
        $requests[0].Title | Should -BeLike 'No request: the run checks that the gMSA sqlerp01$ exists*'
        $requests[0].Script | Should -BeNullOrEmpty
    }

    It 'Gives nothing for <Name>' -ForEach @(
        @{ Name = 'a step in Execute'; Step = @{ Name = 'GmsaAccount'; Mode = 'Execute'; Team = 'AD' } }
        @{ Name = 'a step of the SQL team'; Step = @{ Name = 'GmsaAccount'; Mode = 'Handoff'; Team = 'SQL' } }
        @{ Name = 'another built-in step'; Step = @{ Name = 'PowerPlan'; Mode = 'Handoff'; Team = 'AD' } }
    ) {
        $choice = @(& $script:builtIn $Step.Name $Step.Mode $Step.Team)
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Choice = $choice; Configuration = $script:configurations } -ScriptBlock {
            param ($Choice, $Configuration)
            Get-SqlWizardOwnerTeamRequest -Choice $Choice -Configuration $Configuration | Should -BeNullOrEmpty
        }
    }

    It 'Fills the request template and the Request.ps1 template of a custom step per node, with quotes doubled in the script' {
        $choice = @(
            [pscustomobject]@{ BuiltIn = $false; Selected = $true; Name = 'CmdbRegister'; OwnerTeam = 'CMDB'; Mode = 'Handoff'; ModeOrigin = $null; Scope = 'EveryNode'; Values = @{ Ci = 'ERP' }; Manifest = @{ RequestTemplate = 'Register {ComputerName} as {Ci} for {ciName}.' } }
            [pscustomobject]@{ BuiltIn = $false; Selected = $false; Name = 'NotChosen'; OwnerTeam = 'CMDB'; Mode = 'Handoff'; Scope = 'EveryNode'; Values = @{}; Manifest = @{} }
        )
        $requests = @(InModuleScope -ModuleName $script:moduleName -Parameters @{ Choice = $choice; Configuration = $script:configurations } -ScriptBlock {
                param ($Choice, $Configuration)
                Get-SqlWizardOwnerTeamRequest -Choice $Choice -Configuration $Configuration -RequestScript @{ CmdbRegister = "New-CmdbItem -Name '{ComputerName}' -Owner '{ciName}'`n" }
            })

        $requests.Count | Should -Be 2
        $requests[0].Title | Should -BeExactly 'Register SQLN1 as ERP for {ciName}.'
        $requests[1].Title | Should -BeExactly "Register SQLN2 as ERP for O'Brien."
        $requests[1].Script | Should -BeExactly "# CmdbRegister on SQLN2`nNew-CmdbItem -Name 'SQLN2' -Owner 'O''Brien'"
        $requests[0].Origin | Should -BeNullOrEmpty
    }
}
