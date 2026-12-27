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
Describe 'Get-SqlWizardVerificationProfile' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'verification.db')
        $script:signing = Initialize-SqlWizardTestSigningData -Data $script:data
        $script:erpId = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $application = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Application' -Confirm:$false
            $erp = New-SqlWizardProfile -Context $Data.Admin -LayerId $application.Id -Name 'ERP' -Confirm:$false
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $erp.Id -VerificationChannel Direct -Confirm:$false
            $erp.Id
        }
        $script:resolve = {
            param ([string[]]$ProfileId)
            $version = New-SqlWizardTestDefinitionVersion -Context $script:data.Admin -CustomerId $script:data.ContosoId -Name "SQL-V$([guid]::NewGuid().ToString('N').Substring(0, 6))" -ProfileId $ProfileId
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.Admin; VersionId = $version.Id } -ScriptBlock {
                param ($Context, $VersionId)
                Get-SqlWizardVerificationProfile -Context $Context -DefinitionVersionId $VersionId
            }
        }
    }

    It 'Returns Manual without a profile when no chosen profile sets a channel' {
        $result = & $script:resolve @($script:signing.DevId)

        $result.Channel | Should -BeExactly 'Manual'
        $result.ProfileId | Should -BeNullOrEmpty
    }

    It 'Returns the profile that sets Manual as the owner of the keys' {
        $result = & $script:resolve @($script:signing.ProdId)

        $result.Channel | Should -BeExactly 'Manual'
        $result.ProfileId | Should -BeExactly $script:signing.ProdId
        $result.ProfileName | Should -BeExactly 'Environment Prod'
    }

    It 'Lets the later layer win' {
        $result = & $script:resolve @($script:signing.ProdId, $script:erpId)

        $result.Channel | Should -BeExactly 'Direct'
        $result.ProfileName | Should -BeExactly 'Application ERP'
    }

    It 'Reads the current channel, not the one when the version was saved' {
        $version = New-SqlWizardTestDefinitionVersion -Context $script:data.Admin -CustomerId $script:data.ContosoId -Name 'SQL-LATER' -ProfileId $script:signing.DevId
        $result = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; DevId = $script:signing.DevId; VersionId = $version.Id } -ScriptBlock {
            param ($Data, $DevId, $VersionId)
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $DevId -VerificationChannel Manual -Confirm:$false
            Get-SqlWizardVerificationProfile -Context $Data.Admin -DefinitionVersionId $VersionId
        }

        $result.ProfileId | Should -BeExactly $script:signing.DevId
    }
}
