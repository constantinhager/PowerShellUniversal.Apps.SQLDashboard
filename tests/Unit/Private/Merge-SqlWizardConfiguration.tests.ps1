BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    function Invoke-TestMerge {
        param (
            [hashtable]
            $Parameters
        )

        InModuleScope -ModuleName $script:moduleName -Parameters @{ Parameters = $Parameters } -ScriptBlock {
            param ($Parameters)
            Merge-SqlWizardConfiguration @Parameters
        }
    }
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Merge-SqlWizardConfiguration' -Tag 'Unit' {
    It 'Lets the <Winner> layer win when every layer up to it sets the value' -ForEach @(
        # What a chosen profile sets always wins, over the definition and the node as well (decision 2026-12-20).
        @{ Winner = 'Baseline'; Layers = @('Baseline') }
        @{ Winner = 'Definition'; Layers = @('Baseline', 'Definition') }
        @{ Winner = 'Node'; Layers = @('Baseline', 'Definition', 'Node') }
        @{ Winner = 'Environment Prod'; Layers = @('Baseline', 'Definition', 'Node', 'Environment Prod') }
        @{ Winner = 'Application ERP'; Layers = @('Baseline', 'Definition', 'Node', 'Environment Prod', 'Application ERP') }
    ) {
        $values = @{ Baseline = 5; 'Environment Prod' = 25; 'Application ERP' = 40; Definition = 50; Node = 60 }
        $layer = { param ($Name) if ($Name -in $Layers) { @{ costThreshold = $values[$Name] } } else { @{} } }
        $parameters = @{
            Baseline     = & $layer 'Baseline'
            ProfileLayer = @(
                [pscustomobject]@{ Origin = 'Environment Prod'; Settings = (& $layer 'Environment Prod') }
                [pscustomobject]@{ Origin = 'Application ERP'; Settings = (& $layer 'Application ERP') }
            )
            Definition   = & $layer 'Definition'
            Node         = @{ ComputerName = 'SQL1'; Overrides = (& $layer 'Node') }
        }

        $result = Invoke-TestMerge -Parameters $parameters

        $result.Settings['costThreshold'] | Should -Be $values[$Winner]
        $result.Origin['costThreshold'] | Should -Be $Winner
    }

    It 'Replaces a list or an account as a whole, not item by item' {
        $parameters = @{
            Baseline   = @{ sysadminGroups = @('CONTOSO\DBA', 'CONTOSO\Ops'); engineAccount = @{ type = 'Gmsa'; name = 'CONTOSO\base$' } }
            Definition = @{ sysadminGroups = @('CONTOSO\SQL-Admins'); engineAccount = @{ type = 'Virtual' } }
            Node       = @{ ComputerName = 'SQL1' }
        }

        $result = Invoke-TestMerge -Parameters $parameters

        $result.Settings['sysadminGroups'] | Should -Be @('CONTOSO\SQL-Admins')
        $result.Settings['engineAccount'].Keys | Should -Be @('type')
    }

    It 'Computes <Setting> from the node facts when no layer sets it' -ForEach @(
        @{ Setting = 'maxMemoryMB'; Expected = 25600 }
        @{ Setting = 'maxDop'; Expected = 8 }
        @{ Setting = 'tempDbFileCount'; Expected = 8 }
    ) {
        $result = Invoke-TestMerge -Parameters @{ Definition = @{ edition = 'Enterprise' }; Node = @{ ComputerName = 'SQL1'; MemoryGB = 32; LogicalCores = 16 } }

        $result.Settings[$Setting] | Should -Be $Expected
        $result.Origin[$Setting] | Should -Be 'Computed'
    }

    It 'Keeps a value a layer sets instead of computing it' {
        $result = Invoke-TestMerge -Parameters @{ Definition = @{ maxDop = 2 }; Node = @{ ComputerName = 'SQL1'; MemoryGB = 32; LogicalCores = 16 } }

        $result.Settings['maxDop'] | Should -Be 2
        $result.Origin['maxDop'] | Should -Be 'Definition'
    }

    It 'Leaves computed values to the run time when the node facts are missing' {
        $result = Invoke-TestMerge -Parameters @{ Definition = @{}; Node = @{ ComputerName = 'SQL1' } }

        $result.Settings['maxMemoryMB'] | Should -BeNullOrEmpty
        $result.Origin['maxMemoryMB'] | Should -Be 'RunTime'
    }

    It 'Takes the media mode from the profile that sets it and defaults to Copy' {
        $credSsp = Invoke-TestMerge -Parameters @{ ProfileLayer = @([pscustomobject]@{ Origin = 'Environment Prod'; Settings = @{ mediaMode = 'CredSsp' } }); Definition = @{}; Node = @{ ComputerName = 'SQL1' } }
        $credSsp.Settings['mediaMode'] | Should -Be 'CredSsp'
        $credSsp.Origin['mediaMode'] | Should -Be 'Environment Prod'

        $default = Invoke-TestMerge -Parameters @{ Definition = @{}; Node = @{ ComputerName = 'SQL1' } }
        $default.Settings['mediaMode'] | Should -Be 'Copy'
        $default.Origin['mediaMode'] | Should -Be 'Default'
    }

    It 'Refuses a layer that sets an unknown setting' {
        { Invoke-TestMerge -Parameters @{ ProfileLayer = @([pscustomobject]@{ Origin = 'Environment Prod'; Settings = @{ startupScript = 'x' } }); Definition = @{}; Node = @{ ComputerName = 'SQL1' } } } | Should -Throw '*Environment Prod layer sets the unknown setting*startupScript*'
    }

    It 'Returns the settings in ordinal key order' {
        $result = Invoke-TestMerge -Parameters @{ Definition = @{ tcpPort = 1433; collation = 'Latin1_General_CI_AS'; backupPath = 'S:\Backup' }; Node = @{ ComputerName = 'SQL1' } }

        @($result.Settings.Keys) | Should -Be @('backupPath', 'collation', 'maxDop', 'maxMemoryMB', 'mediaMode', 'tcpPort', 'tempDbFileCount')
    }
}
