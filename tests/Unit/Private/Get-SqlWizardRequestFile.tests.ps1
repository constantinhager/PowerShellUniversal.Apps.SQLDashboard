BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardRequestFile' -Tag 'Unit' {
    BeforeAll {
        $script:requests = @(
            [pscustomobject]@{ Team = 'AD'; Step = 'GmsaAccount'; Mode = 'Handoff'; Origin = 'Prod'; Title = 'Create the gMSA sqlerp01$'; Details = [string[]]@('OU: OU=SQL,DC=contoso,DC=com'); Script = "# GmsaAccount: the gMSA sqlerp01`$`nNew-ADServiceAccount -Name 'sqlerp01'" }
            [pscustomobject]@{ Team = 'AD'; Step = 'Spn'; Mode = 'Verify'; Origin = 'Prod'; Title = 'No request: the run checks the SPNs.'; Details = [string[]]@(); Script = $null }
            [pscustomobject]@{ Team = 'CMDB team!'; Step = 'CmdbRegister'; Mode = 'Handoff'; Origin = ''; Title = 'Register SQLN1.'; Details = [string[]]@(); Script = $null }
        )
    }

    It 'Renders requests.md with a section per team and a script for each team with commands' {
        $files = @(InModuleScope -ModuleName $script:moduleName -Parameters @{ Request = $script:requests } -ScriptBlock {
                param ($Request)
                Get-SqlWizardRequestFile -Request $Request -DefinitionName 'SQL-PRD-ERP-01' -Version 3 -CustomerName 'Contoso'
            })

        $files.RelativePath | Should -Be @('prerequisites/requests.md', 'prerequisites/requests.json', 'prerequisites/Request-AD.ps1')
        $markdown = $files[0].Content
        $markdown | Should -BeLike "# Requests for SQL-PRD-ERP-01, version 3`r`n`r`nCustomer: Contoso*"
        $markdown | Should -BeLike '*## AD team*Script: ?Request-AD.ps1?*### 1. Create the gMSA sqlerp01$*- OU: OU=SQL,DC=contoso,DC=com*Step GmsaAccount, Handoff from the profile Prod.*'
        $markdown | Should -BeLike '*## CMDB team! team*### 1. Register SQLN1.*Step CmdbRegister.*'
        $markdown | Should -Not -BeLike '*No request*'
        $markdown | Should -Not -Match '(?<!\r)\n'

        $script = $files[2].Content
        $script | Should -BeLike "#Requires -Modules ActiveDirectory`r`n<#*"
        $script | Should -BeLike "*?CmdletBinding(SupportsShouldProcess)?`r`nparam ()*# 1. Create the gMSA sqlerp01$`r`n# GmsaAccount: the gMSA sqlerp01$`r`nNew-ADServiceAccount -Name 'sqlerp01'`r`n"
        $tokens = $null
        $parseErrors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseInput($script, [ref]$tokens, [ref]$parseErrors)
        $parseErrors | Should -BeNullOrEmpty
    }

    It 'Lists the key, team, step, and title of each Handoff request in requests.json (P52)' {
        $result = InModuleScope -ModuleName $script:moduleName -Parameters @{ Request = $script:requests } -ScriptBlock {
            param ($Request)
            $index = (Get-SqlWizardRequestFile -Request $Request -DefinitionName 'SQL-PRD-ERP-01' -Version 3 -CustomerName 'Contoso' | Where-Object -Property RelativePath -EQ 'prerequisites/requests.json').Content | ConvertFrom-Json
            [pscustomobject]@{ Index = @($index); Expected = (Get-SqlWizardRequestKey -Request $Request[0]).Key }
        }

        @($result.Index.team) | Should -Be @('AD', 'CMDB team!')
        $result.Index[0].requestKey | Should -BeExactly $result.Expected
        $result.Index[0].step | Should -BeExactly 'GmsaAccount'
    }

    It 'Returns nothing without a Handoff request' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Request = @($script:requests[1]) } -ScriptBlock {
            param ($Request)
            Get-SqlWizardRequestFile -Request $Request -DefinitionName 'X' -Version 1 -CustomerName 'Contoso' | Should -BeNullOrEmpty
        }
    }

    It 'Renders the same bytes every time' {
        $first, $second = foreach ($run in 1, 2) {
            , @(InModuleScope -ModuleName $script:moduleName -Parameters @{ Request = $script:requests } -ScriptBlock {
                    param ($Request)
                    (Get-SqlWizardRequestFile -Request $Request -DefinitionName 'SQL-PRD-ERP-01' -Version 3 -CustomerName 'Contoso').Content
                })
        }

        $second | Should -Be $first
    }
}
