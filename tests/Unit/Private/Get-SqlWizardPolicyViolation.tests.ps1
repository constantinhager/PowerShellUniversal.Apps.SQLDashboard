BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Get-SqlWizardPolicyViolation' -Tag 'Unit' {
    BeforeAll {
        # Merges the answers for one node SQL01 (64 GB, 16 cores) and checks them against one rule on the given layer.
        $script:check = {
            param ([string]$Layer, [hashtable]$Rule, [hashtable]$Answers, [object[]]$Profiles = @())
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Layer = $Layer; Rule = $Rule; Answers = $Answers; Profiles = $Profiles } -ScriptBlock {
                param ($Layer, $Rule, $Answers, $Profiles)
                $node = @{ ComputerName = 'SQL01'; MemoryGB = 64; LogicalCores = 16 }
                $chosen = @(
                    foreach ($chosenProfile in $Profiles) { $chosenProfile }
                    if ($Layer -ne 'Baseline') { [pscustomobject]@{ Origin = $Layer; Settings = @{}; Policies = @($Rule) } }
                )
                $layers = [pscustomobject]@{
                    Baseline         = @{}
                    BaselinePolicies = @(if ($Layer -eq 'Baseline') { $Rule })
                    Profiles         = $chosen
                }
                $configuration = Merge-SqlWizardConfiguration -Baseline @{} -ProfileLayer $chosen -Definition $Answers -Node ([pscustomobject]$node)
                @(Get-SqlWizardPolicyViolation -Configuration @($configuration) -Node @($node) -Layers $layers)
            }
        }
        $script:rules = @(
            @{ Type = 'Lock'; Rule = @{ setting = 'collation'; type = 'Lock'; value = 'Latin1_General_CI_AS' }; Bad = @{ collation = 'SQL_Latin1_General_CP1_CI_AS' }; Good = @{ collation = 'Latin1_General_CI_AS' }; Text = 'Locked to Latin1_General_CI_AS'; Value = 'SQL_Latin1_General_CP1_CI_AS' }
            @{ Type = 'Range'; Rule = @{ setting = 'maxDop'; type = 'Range'; min = 1; max = 8 }; Bad = @{ maxDop = 16 }; Good = @{ maxDop = 4 }; Text = 'Range 1 to 8'; Value = '16' }
            @{ Type = 'Required'; Rule = @{ setting = 'tlsThumbprint'; type = 'Required' }; Bad = @{ tlsThumbprint = ' ' }; Good = @{ tlsThumbprint = 'AB12' }; Text = 'Required'; Value = 'not set' }
            @{ Type = 'Forbidden'; Rule = @{ setting = 'authenticationMode'; type = 'Forbidden'; values = @('Mixed') }; Bad = @{ authenticationMode = 'Mixed' }; Good = @{ authenticationMode = 'Windows' }; Text = 'Forbidden: Mixed mode (Windows and SQL Server logins)'; Value = 'Mixed mode (Windows and SQL Server logins)' }
            @{ Type = 'Forbidden account type'; Rule = @{ setting = 'engineAccount'; type = 'Forbidden'; values = @('Virtual') }; Bad = @{ engineAccount = @{ type = 'Virtual' } }; Good = @{ engineAccount = @{ type = 'Gmsa'; name = 'CONTOSO\sql$' } }; Text = 'Forbidden: Virtual'; Value = 'Virtual account' }
            @{ Type = 'Forbidden list item'; Rule = @{ setting = 'optionalTools'; type = 'Forbidden'; values = @('FirstResponderKit') }; Bad = @{ optionalTools = @('WhoIsActive', 'FirstResponderKit') }; Good = @{ optionalTools = @('WhoIsActive') }; Text = 'Forbidden: FirstResponderKit'; Value = 'sp_WhoIsActive, First Responder Kit' }
            @{ Type = 'Memory left for Windows'; Rule = @{ setting = 'memoryLeftMB'; type = 'Range'; min = 4096 }; Bad = @{ maxMemoryMB = 63488 }; Good = @{ maxMemoryMB = 57344 }; Text = 'At least 4096 MB'; Value = '2048 MB' }
        )
        $script:layerNames = @('Baseline', 'Environment Prod', 'Application ERP')
    }

    Context 'Every rule type on every layer' {
        It '<Type> on <Layer>: a broken rule is a violation that names both layers' -ForEach @(
            foreach ($layerName in @('Baseline', 'Environment Prod', 'Application ERP')) {
                foreach ($type in 'Lock', 'Range', 'Required', 'Forbidden', 'Forbidden account type', 'Forbidden list item', 'Memory left for Windows') {
                    @{ Layer = $layerName; Type = $type }
                }
            }
        ) {
            $case = $script:rules | Where-Object -FilterScript { $_.Type -eq $Type }
            $violations = & $script:check $Layer $case.Rule $case.Bad

            $violations.Count | Should -Be 1
            $violations[0].ComputerName | Should -Be 'SQL01'
            $violations[0].Setting | Should -Be $case.Rule.setting
            $violations[0].Rule | Should -Be $case.Text
            $violations[0].RuleOrigin | Should -Be $Layer
            $violations[0].Value | Should -Be $case.Value
            $violations[0].Message | Should -BeLike "$Layer *"
        }

        It '<Type> on <Layer>: a value that keeps the rule is no violation' -ForEach @(
            foreach ($layerName in @('Baseline', 'Environment Prod', 'Application ERP')) {
                foreach ($type in 'Lock', 'Range', 'Required', 'Forbidden', 'Forbidden account type', 'Forbidden list item', 'Memory left for Windows') {
                    @{ Layer = $layerName; Type = $type }
                }
            }
        ) {
            $case = $script:rules | Where-Object -FilterScript { $_.Type -eq $Type }
            (& $script:check $Layer $case.Rule $case.Good).Count | Should -Be 0
        }
    }

    It 'Names the later layer that changed a locked value' {
        $erp = [pscustomobject]@{ Origin = 'Application ERP'; Settings = @{ collation = 'SQL_Latin1_General_CP1_CI_AS' }; Policies = @() }
        $prodRule = @{ setting = 'collation'; type = 'Lock'; value = 'Latin1_General_CI_AS' }
        $violations = InModuleScope -ModuleName $script:moduleName -Parameters @{ Erp = $erp; Rule = $prodRule } -ScriptBlock {
            param ($Erp, $Rule)
            $node = @{ ComputerName = 'SQL01'; MemoryGB = 64; LogicalCores = 16 }
            $prod = [pscustomobject]@{ Origin = 'Environment Prod'; Settings = @{ collation = 'Latin1_General_CI_AS' }; Policies = @($Rule) }
            $configuration = Merge-SqlWizardConfiguration -Baseline @{} -ProfileLayer @($prod, $Erp) -Definition @{} -Node ([pscustomobject]$node)
            @(Get-SqlWizardPolicyViolation -Configuration @($configuration) -Node @($node) -Layers ([pscustomobject]@{ BaselinePolicies = @(); Profiles = @($prod, $Erp) }))
        }

        $violations.Count | Should -Be 1
        $violations[0].ValueOrigin | Should -Be 'Application ERP'
        $violations[0].Message | Should -Be 'Environment Prod locks Collation to Latin1_General_CI_AS.'
    }

    It 'Checks a computed value against a range' {
        $violations = & $script:check 'Environment Prod' @{ setting = 'maxDop'; type = 'Range'; max = 4 } @{}
        $violations.Count | Should -Be 1
        $violations[0].ValueOrigin | Should -Be 'Computed'
        $violations[0].Rule | Should -Be 'At most 4'
    }

    It 'Shows the rule''s own reason as the message' {
        $violations = & $script:check 'Environment Prod' @{ setting = 'tlsThumbprint'; type = 'Required'; reason = 'Prod servers use TLS (standard 4.2).' } @{}
        $violations[0].Reason | Should -Be 'Prod servers use TLS (standard 4.2).'
        $violations[0].Message | Should -Be 'Prod servers use TLS (standard 4.2).'
    }

    It 'Returns nothing without rules' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            $configuration = [pscustomobject]@{ ComputerName = 'SQL01'; Settings = @{ maxDop = 64 }; Origin = @{ maxDop = 'Definition' } }
            @(Get-SqlWizardPolicyViolation -Configuration @($configuration) -Layers ([pscustomobject]@{ BaselinePolicies = @(); Profiles = @() })).Count | Should -Be 0
        }
    }
}
