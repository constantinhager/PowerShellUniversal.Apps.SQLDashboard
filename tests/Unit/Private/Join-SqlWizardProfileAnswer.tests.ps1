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
        $tcpPort.SameValue | Should -BeFalse
        $tcpPort.Step | Should -Be 6
        ($detail | Where-Object -Property Name -EQ 'mediaMode').Overridden | Should -BeFalse
        $detail.Count | Should -Be 3
    }

    It 'Applies a lock of the baseline over the definition with the origin Baseline, before the profiles' {
        $layers = [pscustomobject]@{
            Baseline         = @{ collation = 'SQL_Latin1_General_CP1_CI_AS'; tcpPort = 1433 }
            BaselinePolicies = @(@{ setting = 'collation'; type = 'Lock'; value = 'SQL_Latin1_General_CP1_CI_AS' }, @{ setting = 'tcpPort'; type = 'Lock'; value = 1433 }, @{ setting = 'maxDop'; type = 'Range'; max = 8 })
            Profiles         = @([pscustomobject]@{ Origin = 'Environment Prod'; Settings = @{ tcpPort = 5000 } })
        }
        $result = InModuleScope -ModuleName $script:moduleName -Parameters @{ Answers = $script:answers; Layers = $layers } -ScriptBlock {
            param ($Answers, $Layers)
            @{
                Joined = Join-SqlWizardProfileAnswer -Answers $Answers -Layers $Layers
                Detail = @(Join-SqlWizardProfileAnswer -Answers $Answers -Layers $Layers -Detail)
            }
        }

        $result.Joined['collation'] | Should -Be 'SQL_Latin1_General_CP1_CI_AS'
        $result.Joined['tcpPort'] | Should -Be 5000
        $collation = $result.Detail | Where-Object -Property Name -EQ 'collation'
        $collation.Origin | Should -Be 'Baseline'
        $collation.Overridden | Should -BeTrue
        ($result.Detail | Where-Object -Property Name -EQ 'tcpPort').Origin | Should -Be 'Environment Prod'
        @($result.Detail | Where-Object -Property Name -EQ 'maxDop') | Should -BeNullOrEmpty
    }

    It 'Marks an own value that only repeats the profile value, an account in another key order too' {
        $layers = [pscustomobject]@{
            Baseline = @{}
            Profiles = @([pscustomobject]@{ Origin = 'Environment Prod'; Settings = @{ collation = 'Latin1_General_CI_AS'; engineAccount = [ordered]@{ type = 'Gmsa'; name = 'LAB\sql$' }; tcpPort = 5000 } })
        }
        $answers = @{ collation = 'Latin1_General_CI_AS'; engineAccount = [ordered]@{ name = 'LAB\sql$'; type = 'Gmsa' }; tcpPort = 1433 }
        $detail = @(InModuleScope -ModuleName $script:moduleName -Parameters @{ Answers = $answers; Layers = $layers } -ScriptBlock {
                param ($Answers, $Layers)
                Join-SqlWizardProfileAnswer -Answers $Answers -Layers $Layers -Detail
            })

        ($detail | Where-Object -Property Name -EQ 'collation').SameValue | Should -BeTrue
        ($detail | Where-Object -Property Name -EQ 'engineAccount').SameValue | Should -BeTrue
        ($detail | Where-Object -Property Name -EQ 'tcpPort').SameValue | Should -BeFalse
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
