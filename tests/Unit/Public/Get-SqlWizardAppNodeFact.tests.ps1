BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The bundled native SQLite library is the Windows x64 build; CIM is Windows only.
Describe 'Get-SqlWizardAppNodeFact' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'node-fact.db')
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    BeforeEach {
        Mock -ModuleName $script:moduleName -CommandName New-CimSession -MockWith { New-MockObject -Type ([Microsoft.Management.Infrastructure.CimSession]) }
        Mock -ModuleName $script:moduleName -CommandName Remove-CimSession -MockWith { }
        Mock -ModuleName $script:moduleName -CommandName Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_ComputerSystem' } -MockWith {
            [pscustomobject]@{ TotalPhysicalMemory = 34359738368; NumberOfLogicalProcessors = 8 }
        }
        Mock -ModuleName $script:moduleName -CommandName Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_OperatingSystem' } -MockWith {
            [pscustomobject]@{ Caption = 'Microsoft Windows Server 2025 Datacenter' }
        }
        Mock -ModuleName $script:moduleName -CommandName Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_Volume' } -MockWith {
            [pscustomobject]@{ DriveLetter = 'S:'; BlockSize = 65536 }
            [pscustomobject]@{ DriveLetter = 'C:'; BlockSize = 4096 }
        }
        Mock -ModuleName $script:moduleName -CommandName Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_LogicalDisk' } -MockWith {
            [pscustomobject]@{ DeviceID = 'S:'; Size = 42949672960 }
            [pscustomobject]@{ DeviceID = 'C:'; Size = 136365211648 }
        }
    }

    It 'Returns memory, cores, and volumes of the node by its fully qualified name' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')

        $facts = Get-SqlWizardAppNodeFact -ComputerName 'SQL01' -Domain 'contoso.com'

        $facts.MemoryGB | Should -Be 32
        $facts.LogicalCores | Should -Be 8
        $facts.OperatingSystem | Should -Be 'Microsoft Windows Server 2025 Datacenter'
        $facts.Volumes.Letter | Should -Be @('C', 'S')
        $facts.Volumes[1].SizeGB | Should -Be 40
        $facts.Volumes.AllocationUnitKB | Should -Be @(4, 64)
        Should -Invoke -ModuleName $script:moduleName -CommandName New-CimSession -Times 1 -Exactly -ParameterFilter { $ComputerName -eq 'SQL01.contoso.com' }
        Should -Invoke -ModuleName $script:moduleName -CommandName Remove-CimSession -Times 1 -Exactly
    }

    It 'Explains that the facts must be typed when the node cannot be reached' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        Mock -ModuleName $script:moduleName -CommandName New-CimSession -MockWith { throw 'WinRM cannot complete the operation.' }

        { Get-SqlWizardAppNodeFact -ComputerName 'SQL01' } | Should -Throw '*cannot be reached*enter its facts by hand*'
    }

    It 'Explains missing rights of the PSU service account on Access is denied' {
        $User = 'alice'
        $Roles = @('SqlWizard-User', 'Contoso-Author')
        Mock -ModuleName $script:moduleName -CommandName New-CimSession -MockWith { throw 'Access is denied.' }

        { Get-SqlWizardAppNodeFact -ComputerName 'SQL01' } | Should -Throw '*PSU service account*may not read SQL01*'
    }

    It 'Refuses <Name> without contacting the node' -ForEach @(
        @{ Name = 'a user who is only a Reader'; User = 'bob'; Roles = @('SqlWizard-User', 'Contoso-Reader'); Computer = 'SQL01'; Exception = [System.UnauthorizedAccessException] }
        @{ Name = 'an invalid computer name'; User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author'); Computer = 'SQL01;calc'; Exception = [System.ArgumentException] }
    ) {
        { Get-SqlWizardAppNodeFact -ComputerName $Computer } | Should -Throw -ExceptionType $Exception

        Should -Invoke -ModuleName $script:moduleName -CommandName New-CimSession -Times 0 -Exactly
    }
}
