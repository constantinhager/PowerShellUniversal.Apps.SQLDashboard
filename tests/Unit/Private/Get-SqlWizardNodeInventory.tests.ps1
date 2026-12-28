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
Describe 'Get-SqlWizardNodeInventory' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'node-inventory.db')
        $script:signing = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Confirm:$false
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $prod.Id -VerificationChannel Manual -Confirm:$false
            $key = New-SqlWizardSigningKey -Context $Data.Admin -ProfileId $prod.Id -StoreSecret { } -Confirm:$false
            [pscustomobject]@{ ProdId = $prod.Id; KeyId = $key.KeyId; Secret = $key.Secret; SecretName = $key.SecretName }
        }
        Mock -ModuleName $script:moduleName -CommandName Get-SqlWizardSigningSecret -MockWith { $script:signing.Secret }

        # One package per node: SQL-A has SSMS 22.13.2, SQL-B 20.2.1, SQL-C none, SQL-D was not reached.
        $script:upload = {
            param ([string]$Name, [hashtable]$Node, [datetime]$CollectedAt)
            $text = New-SqlWizardTestInventory -DefinitionName $Name -ContentHash "HASH-$Name" -Node @($Node) -Key $script:signing.Secret -KeyId $script:signing.KeyId -CollectedAt $CollectedAt
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.ContosoAuthor; Text = $text } -ScriptBlock {
                param ($Context, $Text)
                $result = Import-SqlWizardInventory -Context $Context -Content $Text
                if (-not $result.Accepted) { throw "Not accepted: $(@($result.Checks | Where-Object -Property Passed -EQ $false).Detail -join '; ')" }
            }
        }
        foreach ($name in 'SQL-A', 'SQL-B', 'SQL-C', 'SQL-D') {
            $null = New-SqlWizardTestInventoryPackage -Data $script:data -Name $name -ProfileId $script:signing.ProdId -ContentHash "HASH-$name"
        }
        & $script:upload 'SQL-A' @{ computerName = 'SQL-A-N1'; ssms = @('22.12.0') } ([datetime]::UtcNow.AddHours(-5))
        & $script:upload 'SQL-A' @{ computerName = 'SQL-A-N1'; ssms = @('22.13.2') } ([datetime]::UtcNow.AddHours(-1))
        & $script:upload 'SQL-B' @{ computerName = 'SQL-B-N1'; ssms = @('20.2.1', '22.13.2') } ([datetime]::UtcNow.AddHours(-1))
        & $script:upload 'SQL-C' @{ computerName = 'SQL-C-N1'; ssms = @() } ([datetime]::UtcNow.AddHours(-1))
        & $script:upload 'SQL-D' @{ computerName = 'SQL-D-N1'; error = 'Not collected: WinRM cannot complete the operation.'; instances = @() } ([datetime]::UtcNow.AddHours(-1))

        $script:get = {
            param ([object]$Context, [hashtable]$Parameter = @{})
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $Context; Parameter = $Parameter } -ScriptBlock {
                param ($Context, $Parameter)
                Get-SqlWizardNodeInventory -Context $Context @Parameter
            }
        }
        $script:require = {
            param ([string]$Version)
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.Admin; Version = $Version } -ScriptBlock {
                param ($Context, $Version)
                $null = Set-SqlWizardSoftwareRequirement -Context $Context -Name SSMS -Version $Version -Confirm:$false
            }
        }
    }

    It 'Returns the newest inventory per node, and no required version flags SSMS 22 as NotSet' {
        $nodes = @(& $script:get $script:data.ContosoReader @{ CustomerId = $script:data.ContosoId })

        $nodes.ComputerName | Should -Be @('SQL-A-N1', 'SQL-B-N1', 'SQL-C-N1', 'SQL-D-N1')
        ($nodes | Where-Object -Property ComputerName -EQ 'SQL-A-N1').Ssms | Should -Be @('22.13.2')
        ($nodes | Where-Object -Property ComputerName -EQ 'SQL-A-N1').SsmsFlag | Should -BeExactly 'NotSet'
        ($nodes | Where-Object -Property ComputerName -EQ 'SQL-A-N1').DefinitionName | Should -BeExactly 'SQL-A'
        ($nodes | Where-Object -Property ComputerName -EQ 'SQL-A-N1').Instances[0].Tools[0].Name | Should -BeExactly 'WhoIsActive'
        ($nodes | Where-Object -Property ComputerName -EQ 'SQL-B-N1').SsmsFlag | Should -BeExactly 'OutOfSupport'
        ($nodes | Where-Object -Property ComputerName -EQ 'SQL-C-N1').SsmsFlag | Should -BeExactly 'None'
        ($nodes | Where-Object -Property ComputerName -EQ 'SQL-D-N1').SsmsFlag | Should -BeExactly 'NotCollected'
        @($nodes | Where-Object -Property NeedsAttention).ComputerName | Should -Be @('SQL-B-N1', 'SQL-D-N1')
    }

    It 'Compares with the version required today, so raising it marks the same inventory older' {
        & $script:require '22.13.2'
        (& $script:get $script:data.ContosoReader @{ ComputerName = 'SQL-A-N1' }).SsmsFlag | Should -BeExactly 'Current'

        & $script:require '22.14.0'
        $node = & $script:get $script:data.ContosoReader @{ ComputerName = 'SQL-A-N1' }

        $node.SsmsFlag | Should -BeExactly 'Older'
        $node.SsmsFlagText | Should -BeExactly 'Older than 22.14.0'
        $node.RequiredSsms | Should -BeExactly '22.14.0'
        $node.NeedsAttention | Should -BeTrue
    }

    It 'Returns every inventory of a node with -History, newest first' {
        $history = @(& $script:get $script:data.ContosoReader @{ CustomerId = $script:data.ContosoId; ComputerName = 'SQL-A-N1'; History = $true })

        $history.Count | Should -Be 2
        $history[0].Ssms | Should -Be @('22.13.2')
        $history[1].Ssms | Should -Be @('22.12.0')
        $history[0].CollectedAt | Should -BeGreaterThan $history[1].CollectedAt
    }

    It 'Compares with the customer''s own version where it has one' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Set-SqlWizardCustomerSsmsVersion -Context $Data.Admin -Id $Data.ContosoId -Version '22.12.0' -Confirm:$false
        }

        $node = & $script:get $script:data.ContosoReader @{ ComputerName = 'SQL-A-N1' }

        $node.SsmsFlag | Should -BeExactly 'Current'
        $node.RequiredSsms | Should -BeExactly '22.12.0'
        $node.RequiredSource | Should -BeExactly 'Own'
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Set-SqlWizardCustomerSsmsVersion -Context $Data.Admin -Id $Data.ContosoId -Version '' -Confirm:$false
        }
        (& $script:get $script:data.ContosoReader @{ ComputerName = 'SQL-A-N1' }).RequiredSource | Should -BeExactly 'Global'
    }

    It 'Marks an inventory collected more than 30 days ago as not refreshed, which needs attention' {
        & $script:require '22.13.2'

        $fresh = & $script:get $script:data.ContosoReader @{ ComputerName = 'SQL-A-N1'; Now = [datetime]::UtcNow.AddDays(29) }
        $stale = & $script:get $script:data.ContosoReader @{ ComputerName = 'SQL-A-N1'; Now = [datetime]::UtcNow.AddDays(31).AddHours(2) }

        $fresh.Stale | Should -BeFalse
        $fresh.NeedsAttention | Should -BeFalse
        $stale.Stale | Should -BeTrue
        $stale.StaleText | Should -BeExactly 'Not refreshed for 31 days'
        $stale.SsmsFlag | Should -BeExactly 'Current'
        $stale.NeedsAttention | Should -BeTrue
    }
    It 'Gives no rows of a customer the caller has no role for' {
        & $script:get $script:data.FabrikamAuthor @{ CustomerId = $script:data.ContosoId } | Should -BeNullOrEmpty
        & $script:get $script:data.FabrikamAuthor | Should -BeNullOrEmpty
        & $script:get $script:data.NoCustomer | Should -BeNullOrEmpty
    }
}
