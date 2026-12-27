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
Describe 'Get-SqlWizardVerification' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'verification-view.db')
        $script:signing = Initialize-SqlWizardTestSigningData -Data $script:data
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; ProdId = $script:signing.ProdId } -ScriptBlock {
            param ($Data, $ProdId)
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $ProdId -VerificationChannel Direct -Confirm:$false
        }
        $script:direct = New-SqlWizardTestDefinitionVersion -Context $script:data.Admin -CustomerId $script:data.ContosoId -Name 'SQL-DIRECT' -ProfileId $script:signing.ProdId
        $script:manual = New-SqlWizardTestDefinitionVersion -Context $script:data.Admin -CustomerId $script:data.ContosoId -Name 'SQL-MANUAL'
        $script:get = {
            param ([object]$Context, [string]$DefinitionId, [datetime]$Now = [datetime]::UtcNow)
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $Context; DefinitionId = $DefinitionId; Now = $Now } -ScriptBlock {
                param ($Context, $DefinitionId, $Now)
                Get-SqlWizardVerification -Context $Context -DefinitionId $DefinitionId -Now $Now
            }
        }
    }

    It 'Returns the channel, the profile that sets it, and the next quarter hour for Direct' {
        $result = & $script:get $script:data.ContosoReader $script:direct.DefinitionId ([datetime]::new(2026, 12, 27, 10, 50, 0, [System.DateTimeKind]::Utc))

        $result.Channel | Should -BeExactly 'Direct'
        $result.ProfileName | Should -BeExactly 'Environment Prod'
        $result.NextRunAt | Should -Be ([datetime]::new(2026, 12, 27, 11, 0, 0, [System.DateTimeKind]::Utc))
        $result.LastRunAt | Should -BeNullOrEmpty
    }

    It 'Returns Manual without a next run, and the last run of the schedule' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Invoke-SqlWizardDirectVerification -Context $Data.Admin -Trigger Schedule
        }

        $result = & $script:get $script:data.ContosoReader $script:manual.DefinitionId

        $result.Channel | Should -BeExactly 'Manual'
        $result.NextRunAt | Should -BeNullOrEmpty
        $result.LastRunBy | Should -BeExactly 'the schedule'
    }

    It 'Reports a definition of another customer as not found' {
        { & $script:get $script:data.FabrikamAuthor $script:direct.DefinitionId } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
    }
}
