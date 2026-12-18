BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}
Describe 'ConvertTo-SqlWizardProfileSettingValue' -Tag 'Unit' {
    It 'Converts <Case>' -ForEach @(
        @{ Case = 'text by trimming it'; Name = 'domain'; Value = ' contoso.com '; Expected = 'contoso.com' }
        @{ Case = 'a number'; Name = 'maxDop'; Value = ' 8 '; Expected = 8 }
        @{ Case = 'a number that cannot be read into text'; Name = 'tcpPort'; Value = 'abc'; Expected = 'abc' }
        @{ Case = 'yes into true'; Name = 'openFirewall'; Value = 'yes'; Expected = $true }
        @{ Case = 'a Boolean'; Name = 'installSsms'; Value = $false; Expected = $false }
        @{ Case = 'Inherit into null'; Name = 'registerSpn'; Value = 'Inherit'; Expected = $null }
        @{ Case = 'empty text into null'; Name = 'domain'; Value = '  '; Expected = $null }
        @{ Case = 'null into null'; Name = 'maxDop'; Value = $null; Expected = $null }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Name = $Name; Value = $Value; Expected = $Expected } -ScriptBlock {
            param ($Name, $Value, $Expected)
            $result = ConvertTo-SqlWizardProfileSettingValue -Name $Name -Value $Value

            if ($null -eq $Expected) {
                $result | Should -BeNullOrEmpty
            }
            else {
                $result | Should -Be $Expected
                $result.GetType() | Should -Be $Expected.GetType()
            }
        }
    }

    It 'Converts text with lines or commas into a list, also of one entry' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $groups = ConvertTo-SqlWizardProfileSettingValue -Name 'sysadminGroups' -Value "LAB\SQL-Admins`r`n`r`n LAB\DBA ,"
            $single = ConvertTo-SqlWizardProfileSettingValue -Name 'optionalTools' -Value @('WhoIsActive')

            $groups | Should -Be @('LAB\SQL-Admins', 'LAB\DBA')
            , $single | Should -BeOfType ([string[]])
            $single | Should -Be @('WhoIsActive')
        }
    }

    It 'Turns (none) into an empty list, so the profile sets no tools instead of inheriting' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $tools = ConvertTo-SqlWizardProfileSettingValue -Name 'optionalTools' -Value @('(none)')

            $null -eq $tools | Should -BeFalse
            @($tools).Count | Should -Be 0
        }
    }

    It 'Keeps only the account fields its type uses' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $gmsa = ConvertTo-SqlWizardProfileSettingValue -Name 'engineAccount' -Value @{ type = 'Gmsa'; name = 'LAB\sqlsvc$'; secretName = 'unused' }
            $user = ConvertTo-SqlWizardProfileSettingValue -Name 'agentAccount' -Value @{ type = 'DomainUser'; name = 'LAB\sqlagent'; secretName = 'SqlAgentPassword' }
            $virtual = ConvertTo-SqlWizardProfileSettingValue -Name 'engineAccount' -Value @{ type = 'Virtual'; name = 'ignored' }

            $gmsa.Keys | Sort-Object | Should -Be @('name', 'type')
            $user['secretName'] | Should -Be 'SqlAgentPassword'
            $virtual.Keys | Should -Be @('type')
            ConvertTo-SqlWizardProfileSettingValue -Name 'engineAccount' -Value @{ type = ' ' } | Should -BeNullOrEmpty
        }
    }

    It 'Refuses a name that is not a wizard answer' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            { ConvertTo-SqlWizardProfileSettingValue -Name 'colour' -Value 'blue' } | Should -Throw -ExceptionType ([System.ArgumentException])
        }
    }
}