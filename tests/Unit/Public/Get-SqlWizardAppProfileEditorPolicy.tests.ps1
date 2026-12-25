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
    Remove-Variable -Name 'SqlWizardTestFields' -Scope Global -ErrorAction SilentlyContinue
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardAppProfileEditorPolicy' -Tag 'Unit' {
    BeforeEach {
        # Elements of the page by ID; an element the test leaves out was not drawn.
        $global:SqlWizardTestFields = @{}
        Mock -ModuleName $script:moduleName -CommandName Get-UDElement -MockWith {
            $field = $global:SqlWizardTestFields[$Id]
            if ($null -eq $field) { throw "Element $Id was not found." }
            $field
        }
    }

    It 'Returns no rules when no switch is on and no rule box is on the page' {
        @(Get-SqlWizardAppProfileEditorPolicy).Count | Should -Be 0
    }

    It 'Reads a lock, a range, a requirement, and a forbidden choice with their reasons' {
        $global:SqlWizardTestFields = @{
            'profileSetting-collation-lock'                     = @{ checked = $true }
            'profileSetting-collation-lock-reason'              = @{ value = ' Company standard ' }
            'profileSetting-maxDop-rule-Range'                  = @{ value = 'on' }
            'profileSetting-maxDop-rule-Range-min'              = @{ value = '1' }
            'profileSetting-maxDop-rule-Range-max'              = @{ value = '' }
            'profileSetting-tlsThumbprint-rule-Required'        = @{ value = 'on' }
            'profileSetting-authenticationMode-rule-Forbidden'  = @{ value = 'on' }
            'profileSetting-authenticationMode-rule-Forbidden-values' = @{ value = @('Mixed') }
            'profileSetting-tcpPort-lock'                       = @{ checked = $false }
            'profileSetting-tcpPort-lock-reason'                = @{ value = 'left over' }
        }

        $rules = @(Get-SqlWizardAppProfileEditorPolicy)
        $byKey = @{}
        foreach ($rule in $rules) { $byKey["$($rule['setting'])/$($rule['type'])"] = $rule }

        @($byKey.Keys | Sort-Object) | Should -Be @('authenticationMode/Forbidden', 'collation/Lock', 'maxDop/Range', 'tlsThumbprint/Required')
        $byKey['collation/Lock']['reason'] | Should -Be 'Company standard'
        $byKey['maxDop/Range']['min'] | Should -Be '1'
        $byKey['maxDop/Range'].ContainsKey('max') | Should -BeFalse
        $byKey['authenticationMode/Forbidden']['values'] | Should -Be @('Mixed')
        $byKey['tlsThumbprint/Required'].ContainsKey('reason') | Should -BeFalse
    }

    It 'Splits forbidden text values by line and reads the memory left for Windows' {
        $global:SqlWizardTestFields = @{
            'profileSetting-collation-rule-Forbidden'        = @{ value = 'on' }
            'profileSetting-collation-rule-Forbidden-values' = @{ value = "A`r`n`r`n B " }
            'profileSetting-memoryLeftMB-rule-Range'         = @{ value = 'on' }
            'profileSetting-memoryLeftMB-rule-Range-min'     = @{ value = '4096' }
        }

        $rules = @(Get-SqlWizardAppProfileEditorPolicy)

        ($rules | Where-Object -FilterScript { $_['setting'] -eq 'collation' })['values'] | Should -Be @('A', 'B')
        ($rules | Where-Object -FilterScript { $_['setting'] -eq 'memoryLeftMB' })['min'] | Should -Be '4096'
    }
}
