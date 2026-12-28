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
Describe 'Get-SqlWizardCustomerSoftware' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'customer-software.db')
        $script:tools = Join-Path -Path $TestDrive -ChildPath 'tools'
        $null = New-Item -Path $script:tools -ItemType Directory -Force
        Set-Content -LiteralPath (Join-Path -Path $script:tools -ChildPath 'WhoIsActive.zip') -Value 'msp' -NoNewline
        Set-Content -LiteralPath (Join-Path -Path $script:tools -ChildPath 'FirstResponderKit.zip') -Value 'msp' -NoNewline
        $own = Join-Path -Path $script:tools -ChildPath "customers\$($script:data.ContosoId)"
        $null = New-Item -Path $own -ItemType Directory -Force
        Set-Content -LiteralPath (Join-Path -Path $own -ChildPath 'FirstResponderKit.zip') -Value 'own' -NoNewline

        $script:get = {
            param ([object]$Context, [string]$CustomerId)
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $Context; CustomerId = $CustomerId; Tools = $script:tools } -ScriptBlock {
                param ($Context, $CustomerId, $Tools)
                Get-SqlWizardCustomerSoftware -Context $Context -CustomerId $CustomerId -ToolArchivePath $Tools
            }
        }
        $script:run = {
            param ([scriptblock]$ScriptBlock)
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock $ScriptBlock
        }
        & $script:run {
            param ($Data)
            $null = Set-SqlWizardSoftwareRequirement -Context $Data.Admin -Name SSMS -Version '22.13.2' -Confirm:$false
        }
    }

    It 'Gives a customer the MSP manages to the Administrator, with the global version and the MSP''s archives' {
        $software = & $script:get $script:data.Admin $script:data.ContosoId

        $software.ManagedBy | Should -BeExactly 'MSP'
        $software.CanEdit | Should -BeTrue
        $software.RequiredSsms | Should -BeExactly '22.13.2'
        $software.SsmsSource | Should -BeExactly 'Global'
        (& $script:get $script:data.ContosoAdmin $script:data.ContosoId).CanEdit | Should -BeFalse
    }

    It 'Uses the customer''s own archive where it keeps one, else the MSP''s' {
        $archives = (& $script:get $script:data.ContosoReader $script:data.ContosoId).Archives

        ($archives | Where-Object -Property Name -EQ 'FirstResponderKit').Source | Should -BeExactly 'Own'
        ($archives | Where-Object -Property Name -EQ 'FirstResponderKit').FilePath | Should -BeLike "*customers\$($script:data.ContosoId)\FirstResponderKit.zip"
        ($archives | Where-Object -Property Name -EQ 'WhoIsActive').Source | Should -BeExactly 'MSP'
        ($archives | Where-Object -Property Name -EQ 'MaintenanceSolution').Present | Should -BeFalse
        (& $script:get $script:data.Admin $script:data.FabrikamId).Archives.Source | Should -Be @('MSP', 'MSP', 'MSP')
    }

    It 'Gives a customer that manages its software to its Admin role, not to the Administrator, and its own version wins' {
        & $script:run {
            param ($Data)
            $null = Set-SqlWizardCustomerSoftwareManagedBy -Context $Data.Admin -Id $Data.ContosoId -ManagedBy Customer -Confirm:$false
            $null = Set-SqlWizardCustomerSsmsVersion -Context $Data.ContosoAdmin -Id $Data.ContosoId -Version '22.14.0' -Confirm:$false
        }

        $software = & $script:get $script:data.ContosoAdmin $script:data.ContosoId

        $software.ManagedBy | Should -BeExactly 'Customer'
        $software.CanEdit | Should -BeTrue
        $software.RequiredSsms | Should -BeExactly '22.14.0'
        $software.SsmsSource | Should -BeExactly 'Own'
        $software.SsmsChangedBy | Should -BeExactly 'erin'
        $software.GlobalSsms | Should -BeExactly '22.13.2'
        (& $script:get $script:data.Admin $script:data.ContosoId).CanEdit | Should -BeTrue
        (& $script:get $script:data.ContosoAuthor $script:data.ContosoId).CanEdit | Should -BeFalse
    }

    It 'Returns nothing for a customer the caller has no role for' {
        & $script:get $script:data.FabrikamAuthor $script:data.ContosoId | Should -BeNullOrEmpty
        & $script:get $script:data.NoCustomer $script:data.ContosoId | Should -BeNullOrEmpty
    }
}
