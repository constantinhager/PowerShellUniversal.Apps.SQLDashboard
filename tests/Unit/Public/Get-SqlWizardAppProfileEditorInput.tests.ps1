BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    # PowerShell Universal is not installed on build agents; stub Get-UDElement so it can be mocked.
    $script:stubbedCommands = foreach ($commandName in 'Get-UDElement') {
        if (-not (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
            $null = New-Item -Path "Function:\global:$commandName" -Value {
                [CmdletBinding()]
                param ($Id)
                throw 'Not mocked.'
            }
            $commandName
        }
    }
}

AfterAll {
    foreach ($commandName in $script:stubbedCommands) {
        Remove-Item -Path "Function:\global:$commandName" -ErrorAction SilentlyContinue
    }
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardAppProfileEditorInput' -Tag 'Unit' {
    BeforeEach {
        # Field values of the page, keyed by element ID; a field the test leaves out reads as empty.
        $global:SqlWizardTestFields = @{}
        Mock -ModuleName $script:moduleName -CommandName Get-UDElement -MockWith {
            $field = $global:SqlWizardTestFields[$Id]
            if ($null -ne $field) { @{ value = $field } } else { @{ value = $null } }
        }
    }

    AfterAll {
        Remove-Variable -Name 'SqlWizardTestFields' -Scope Global -ErrorAction SilentlyContinue
    }

    It 'Reads one entry per setting of the layer' {
        $values = Get-SqlWizardAppProfileEditorInput -Kind Site

        @($values.Keys | Sort-Object) | Should -Be @('agentAccount', 'domain', 'engineAccount', 'mediaPath', 'sysadminGroups', 'tlsThumbprint', 'updatePath')
    }

    It 'Reads an account from its three fields and drops one left at Inherit' {
        $global:SqlWizardTestFields = @{
            'profileSetting-engineAccount-type'       = 'DomainUser'
            'profileSetting-engineAccount-name'       = 'LAB\sqlsvc'
            'profileSetting-engineAccount-secretName' = 'sqlsvc-password'
            'profileSetting-agentAccount-type'        = 'inherit'
        }

        $values = Get-SqlWizardAppProfileEditorInput -Kind Site

        $values['engineAccount'] | Should -BeOfType ([hashtable])
        $values['engineAccount']['type'] | Should -Be 'DomainUser'
        $values['engineAccount']['name'] | Should -Be 'LAB\sqlsvc'
        $values['engineAccount']['secretName'] | Should -Be 'sqlsvc-password'
        $values['agentAccount'] | Should -BeNullOrEmpty
    }

    It 'Turns a choice left at Inherit into nothing and keeps the other fields as the page shows them' {
        $global:SqlWizardTestFields = @{
            'profileSetting-edition'       = 'inherit'
            'profileSetting-collation'     = 'Latin1_General_CI_AS'
            'profileSetting-registerSpn'   = 'No'
            'profileSetting-optionalTools' = @('WhoIsActive', 'MaintenanceSolution')
            'profileSetting-tcpPort'       = '1500'
        }

        $values = Get-SqlWizardAppProfileEditorInput -Kind Environment

        $values.ContainsKey('edition') | Should -BeTrue
        $values['edition'] | Should -BeNullOrEmpty
        $values['collation'] | Should -Be 'Latin1_General_CI_AS'
        $values['registerSpn'] | Should -Be 'No'
        $values['optionalTools'] | Should -Be @('WhoIsActive', 'MaintenanceSolution')
        $values['tcpPort'] | Should -Be '1500'
        @($values['features']).Count | Should -Be 0
    }
}