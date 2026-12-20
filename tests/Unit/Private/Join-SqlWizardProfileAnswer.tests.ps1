BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Join-SqlWizardProfileAnswer' -Tag 'Unit' {
    BeforeAll {
        $script:layers = [pscustomobject]@{
            Baseline = @{ costThreshold = 50 }
            Profiles = @(
                [pscustomobject]@{ Origin = 'Environment Prod'; Settings = @{ tcpPort = 5000; installSsms = $true; mediaMode = 'CredSsp' } }
                [pscustomobject]@{ Origin = 'Application ERP'; Settings = @{ tcpPort = 6000 } }
            )
        }
        $script:answers = @{ tcpPort = 1433; installSsms = $false; collation = 'Latin1_General_CI_AS' }
    }

    It 'Applies the profiles over the definition, a later layer over an earlier one, and leaves the baseline out' {
        $joined = InModuleScope -ModuleName $script:moduleName -Parameters @{ Answers = $script:answers; Layers = $script:layers } -ScriptBlock {
            param ($Answers, $Layers)
            Join-SqlWizardProfileAnswer -Answers $Answers -Layers $Layers
        }

        $joined['tcpPort'] | Should -Be 6000
        $joined['installSsms'] | Should -BeTrue
        $joined['collation'] | Should -Be 'Latin1_General_CI_AS'
        $joined.ContainsKey('mediaMode') | Should -BeFalse
        $joined.ContainsKey('costThreshold') | Should -BeFalse
        $script:answers['tcpPort'] | Should -Be 1433
    }

    It 'Lists each setting the profiles set with its origin and whether the definition overrides it' {
        $detail = @(InModuleScope -ModuleName $script:moduleName -Parameters @{ Answers = $script:answers; Layers = $script:layers } -ScriptBlock {
                param ($Answers, $Layers)
                Join-SqlWizardProfileAnswer -Answers $Answers -Layers $Layers -Detail
            })

        $tcpPort = $detail | Where-Object -Property Name -EQ 'tcpPort'
        $tcpPort.Value | Should -Be 6000
        $tcpPort.Origin | Should -Be 'Application ERP'
        $tcpPort.Overridden | Should -BeTrue
        $tcpPort.DefinitionValue | Should -Be 1433
        $tcpPort.Step | Should -Be 6
        ($detail | Where-Object -Property Name -EQ 'mediaMode').Overridden | Should -BeFalse
        $detail.Count | Should -Be 3
    }

    It 'Returns the answers unchanged when no profile is chosen' {
        $joined = InModuleScope -ModuleName $script:moduleName -Parameters @{ Answers = $script:answers } -ScriptBlock {
            param ($Answers)
            Join-SqlWizardProfileAnswer -Answers $Answers -Layers ([pscustomobject]@{ Baseline = @{}; Profiles = @() })
        }

        $joined['tcpPort'] | Should -Be 1433
        $joined.Count | Should -Be 3
    }
}
