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
Describe 'Import-SqlWizardInventory' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'inventory.db')
        # Contoso's layer Environment: Prod sets the manual channel and owns a key.
        $script:signing = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Confirm:$false
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $prod.Id -VerificationChannel Manual -Confirm:$false
            $key = New-SqlWizardSigningKey -Context $Data.Admin -ProfileId $prod.Id -StoreSecret { } -Confirm:$false
            [pscustomobject]@{ ProdId = $prod.Id; KeyId = $key.KeyId; Secret = $key.Secret; SecretName = $key.SecretName }
        }
        $script:version = New-SqlWizardTestInventoryPackage -Data $script:data -Name 'SQL-INV' -ProfileId $script:signing.ProdId -ContentHash 'HASH-INV'
        Mock -ModuleName $script:moduleName -CommandName Get-SqlWizardSigningSecret -MockWith {
            if ($Name -eq $script:signing.SecretName) { $script:signing.Secret } else { throw [System.Management.Automation.ItemNotFoundException]::new('No such secret.') }
        }

        $script:file = {
            param ([object[]]$Node, [datetime]$CollectedAt = [datetime]::UtcNow)
            New-SqlWizardTestInventory -DefinitionName 'SQL-INV' -ContentHash 'HASH-INV' -Node $Node -Key $script:signing.Secret -KeyId $script:signing.KeyId -CollectedAt $CollectedAt
        }
        $script:import = {
            param ([object]$Context, [string]$Text, [datetime]$Now = [datetime]::UtcNow)
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $Context; Text = $Text; Now = $Now } -ScriptBlock {
                param ($Context, $Text, $Now)
                Import-SqlWizardInventory -Context $Context -Content $Text -FileName 'inventory-test.json' -Now $Now
            }
        }
        $script:check = {
            param ([object]$Result, [string]$Name)
            $Result.Checks | Where-Object -Property Name -EQ $Name
        }
        $script:stored = {
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.Admin; Name = $script:version.NodeName } -ScriptBlock {
                param ($Context, $Name)
                $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
                try {
                    @(Invoke-SqlWizardQuery -Connection $connection -Parameter @{ Name = $Name } -CommandText 'SELECT CollectedAt, Data FROM NodeInventory WHERE ComputerName = $Name ORDER BY CollectedAt DESC;')
                }
                finally {
                    $connection.Dispose()
                }
            }
        }
    }

    It 'Accepts a signed inventory from the customer''s Author and stores each node' {
        $uploads = Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table InventoryUpload

        $result = & $script:import $script:data.ContosoAuthor (& $script:file @($script:version.NodeName) ([datetime]::UtcNow.AddHours(-3)))

        $result.Accepted | Should -BeTrue
        $result.Kind | Should -BeExactly 'Inventory'
        @($result.Checks | Where-Object -Property Passed -NE $true) | Should -BeNullOrEmpty
        $result.CustomerId | Should -BeExactly $script:data.ContosoId
        $result.KeyId | Should -BeExactly $script:signing.KeyId
        $result.Nodes.Count | Should -Be 1
        $result.Nodes[0].Stored | Should -BeTrue
        $result.Nodes[0].Change | Should -BeExactly 'New node'
        $result.Nodes[0].Ssms | Should -Be @('22.13.2')
        $result.Nodes[0].Instances | Should -Be @('MSSQLSERVER 17.0.4015.4')
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table InventoryUpload | Should -Be ($uploads + 1)
        @(& $script:stored).Count | Should -Be 1
    }

    It 'Stores a newer inventory and names what changed' {
        $node = @{ computerName = $script:version.NodeName; ssms = @('22.14.0'); instances = @([ordered]@{ name = 'MSSQLSERVER'; build = '17.0.4020.1'; edition = 'Developer'; level = 'RTM-CU3'; tools = @(); error = '' }) }

        $result = & $script:import $script:data.AdMember (& $script:file @($node) ([datetime]::UtcNow.AddHours(-2)))

        $result.Accepted | Should -BeTrue
        $result.Nodes[0].Stored | Should -BeTrue
        $result.Nodes[0].Change | Should -BeExactly "SSMS 22.13.2 $([char]0x2192) 22.14.0; MSSQLSERVER build 17.0.4015.4 $([char]0x2192) 17.0.4020.1"
        @(& $script:stored).Count | Should -Be 2
    }

    It 'Accepts an older file but keeps the newer inventory of the node' {
        $before = @(& $script:stored).Count

        $result = & $script:import $script:data.ContosoAuthor (& $script:file @($script:version.NodeName) ([datetime]::UtcNow.AddHours(-10)))

        $result.Accepted | Should -BeTrue
        $result.Nodes[0].Stored | Should -BeFalse
        $result.Nodes[0].Change | Should -BeLike 'PSU holds a newer inventory, collected *'
        @(& $script:stored).Count | Should -Be $before
    }

    It 'Refuses a node that is not in the package and changes nothing' {
        $uploads = Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table InventoryUpload

        $result = & $script:import $script:data.ContosoAuthor (& $script:file @($script:version.NodeName, 'OTHER-NODE'))

        $result.Accepted | Should -BeFalse
        (& $script:check $result 'Nodes').Passed | Should -BeFalse
        (& $script:check $result 'Nodes').Detail | Should -BeExactly 'SQL-INV version 1 has no node named OTHER-NODE.'
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table InventoryUpload | Should -Be $uploads
    }

    It 'Refuses an author of another customer at the package check' {
        $result = & $script:import $script:data.FabrikamAuthor (& $script:file @($script:version.NodeName))

        $result.Accepted | Should -BeFalse
        (& $script:check $result 'Package').Passed | Should -BeFalse
        (& $script:check $result 'Package').Detail | Should -BeLike 'No generated package of a customer you author or whose requests you see*'
        (& $script:check $result 'Signature').Passed | Should -BeNullOrEmpty
    }

    It 'Takes an inventory of a package without requests from the Author only' {
        $quiet = New-SqlWizardTestDefinitionVersion -Context $script:data.Admin -CustomerId $script:data.ContosoId -Name 'SQL-QUIET' -ProfileId $script:signing.ProdId
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.Admin; VersionId = $quiet.Id } -ScriptBlock {
            param ($Context, $VersionId)
            $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
            try {
                $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ Id = [guid]::NewGuid().ToString(); VersionId = $VersionId; Now = [datetime]::UtcNow.ToString('o') } -CommandText "INSERT INTO Package (Id, DefinitionVersionId, ContentHash, GeneratorVersion, FilePath, CreatedAt, CreatedBy) VALUES (`$Id, `$VersionId, 'HASH-QUIET', '0.0.0', 'none.zip', `$Now, 'test');"
            }
            finally {
                $connection.Dispose()
            }
        }
        $quietFile = { New-SqlWizardTestInventory -DefinitionName 'SQL-QUIET' -ContentHash 'HASH-QUIET' -Node @('SQL-QUIET-N1') -Key $script:signing.Secret -KeyId $script:signing.KeyId }

        $readerResult = & $script:import $script:data.ContosoReader (& $quietFile)
        $authorResult = & $script:import $script:data.ContosoAuthor (& $quietFile)

        $readerResult.Accepted | Should -BeFalse
        (& $script:check $readerResult 'Package').Passed | Should -BeFalse
        $authorResult.Accepted | Should -BeTrue
    }

    It 'Refuses <Name>' -ForEach @(
        @{ Name = 'an unsigned file'; Check = 'Signature'; Detail = '*unsigned*SqlWizardResultKey*' }
        @{ Name = 'a file collected more than 24 hours ago'; Check = 'Fresh'; Detail = '*hours ago: run -CheckOnly again.' }
        @{ Name = 'the same file a second time'; Check = 'Nonce'; Detail = '*uploaded before, by alice*' }
        @{ Name = 'a check result in its place'; Check = 'File'; Detail = 'It is not an inventory file*' }
    ) {
        $text = switch ($Check) {
            'Signature' { New-SqlWizardTestInventory -DefinitionName 'SQL-INV' -ContentHash 'HASH-INV' -Node @($script:version.NodeName) -Unsigned }
            'Fresh' { & $script:file @($script:version.NodeName) ([datetime]::UtcNow.AddHours(-30)) }
            'Nonce' {
                $repeated = & $script:file @($script:version.NodeName) ([datetime]::UtcNow.AddMinutes(-5))
                $null = & $script:import $script:data.ContosoAuthor $repeated
                $repeated
            }
            'File' { New-SqlWizardTestCheckResult -DefinitionName 'SQL-INV' -ContentHash 'HASH-INV' -Key $script:signing.Secret -KeyId $script:signing.KeyId }
        }

        $result = & $script:import $script:data.ContosoAuthor $text

        $result.Accepted | Should -BeFalse
        (& $script:check $result $Check).Passed | Should -BeFalse
        (& $script:check $result $Check).Detail | Should -BeLike $Detail
    }

    It 'Keeps only names and versions, cut to their length' {
        $node = @{ computerName = $script:version.NodeName; ssms = @('22.15.0'); instances = @([ordered]@{ name = 'MSSQLSERVER'; build = ('9' * 80); edition = 'Developer'; level = ''; password = 'secret'; tools = @([ordered]@{ name = 'NotACatalogTool'; version = '1' }, [ordered]@{ name = 'FirstResponderKit'; version = '8.26' }); error = '' }) }

        $result = & $script:import $script:data.ContosoAuthor (& $script:file @($node) ([datetime]::UtcNow.AddMinutes(-1)))

        $result.Accepted | Should -BeTrue
        $data = (& $script:stored)[0].Data | ConvertFrom-Json
        $data.instances[0].build.Length | Should -Be 50
        $data.instances[0].PSObject.Properties.Name | Should -Not -Contain 'password'
        @($data.instances[0].tools.name) | Should -Be @('FirstResponderKit')
    }
}
