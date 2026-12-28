BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')

    function New-TestTemplate {
        param ([string]$Path, [hashtable]$File)
        $null = New-Item -Path $Path -ItemType Directory -Force
        [System.IO.File]::WriteAllText((Join-Path -Path $Path -ChildPath '.gitkeep'), '')
        foreach ($name in $File.Keys) {
            $target = Join-Path -Path $Path -ChildPath $name
            $null = New-Item -Path (Split-Path -Path $target -Parent) -ItemType Directory -Force
            [System.IO.File]::WriteAllText($target, $File[$name])
        }
        $Path
    }

    function Invoke-TestPackage {
        param ($Context, [string]$VersionId, [string]$OutputPath, [string]$TemplatePath)
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $Context; VersionId = $VersionId; OutputPath = $OutputPath; TemplatePath = $TemplatePath } -ScriptBlock {
            param ($Context, $VersionId, $OutputPath, $TemplatePath)
            New-SqlWizardPackage -Context $Context -DefinitionVersionId $VersionId -OutputPath $OutputPath -TemplatePath $TemplatePath
        }
    }
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The bundled native SQLite library is the Windows x64 build.
Describe 'New-SqlWizardPackage' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'generator.db')
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'Pkg'
        $script:template = New-TestTemplate -Path (Join-Path -Path $TestDrive -ChildPath 'template') -File @{
            'Invoke-SqlInstall.ps1' = "param (`$PackagePath)`r`n'orchestrator'`r`n"
            'Steps/Test.ps1'        = "'step'`r`n"
        }
        $script:output = Join-Path -Path $TestDrive -ChildPath 'packages'
        $script:package = Invoke-TestPackage -Context $script:data.ContosoAuthor -VersionId $script:version.Id -OutputPath $script:output -TemplatePath $script:template

        $script:extracted = Join-Path -Path $TestDrive -ChildPath 'extracted'
        Expand-Archive -LiteralPath $script:package.FilePath -DestinationPath $script:extracted
    }

    It 'Records the package with the content hash in the zip name' {
        $script:package.DefinitionVersionId | Should -Be $script:version.Id
        $script:package.ContentHash | Should -Match '^[0-9A-F]{64}$'
        Split-Path -Path $script:package.FilePath -Leaf | Should -BeExactly "Pkg-v1-$($script:package.ContentHash.Substring(0, 12)).zip"
        Split-Path -Path $script:package.FilePath -Parent | Should -Be $script:output
        $script:package.GeneratorVersion | Should -Not -BeNullOrEmpty
    }

    It 'Packs the generated files and the template without .gitkeep' {
        $files = Get-ChildItem -LiteralPath $script:extracted -Recurse -File -Force |
            ForEach-Object -Process { $_.FullName.Substring($script:extracted.Length + 1).Replace('\', '/') } |
            Sort-Object
        $files | Should -Be @('Definition.psd1', 'Invoke-SqlInstall.ps1', 'manifest.json', 'Nodes/Pkg-N1.psd1', 'README.md', 'RequiredModules.psd1', 'Steps/Test.ps1')
    }

    It 'Writes a manifest whose lines and hash match the files' {
        $manifest = Get-Content -LiteralPath (Join-Path -Path $script:extracted -ChildPath 'manifest.json') -Raw | ConvertFrom-Json
        $actual = InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $script:extracted } -ScriptBlock {
            param ($Path)
            Get-SqlWizardContentHash -Path $Path
        }

        $manifest.contentHash | Should -BeExactly $script:package.ContentHash
        $actual.ContentHash | Should -BeExactly $script:package.ContentHash
        $manifest.files | Should -Be $actual.Lines
        $manifest.definitionName | Should -BeExactly 'Pkg'
        $manifest.version | Should -Be 1
    }

    It 'Writes node data with settings, origins, and facts' {
        $node = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $script:extracted -ChildPath 'Nodes\Pkg-N1.psd1')

        $node.ComputerName | Should -BeExactly 'Pkg-N1'
        $node.Settings.instanceName | Should -BeExactly 'MSSQLSERVER'
        $node.Settings.features | Should -Be @('Engine')
        $node.Settings.maxMemoryMB | Should -BeGreaterThan 0
        $node.Origin.instanceName | Should -BeExactly 'Definition'
        $node.Origin.maxMemoryMB | Should -BeExactly 'Computed'
        $node.Facts.MemoryGB | Should -Be 32
        $node.Facts.Volumes[0].Letter | Should -BeExactly 'S'
    }

    It 'Writes the definition and the pinned modules without times or ids' {
        $definition = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $script:extracted -ChildPath 'Definition.psd1')
        $modules = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $script:extracted -ChildPath 'RequiredModules.psd1')

        $definition.DefinitionName | Should -BeExactly 'Pkg'
        $definition.CustomerName | Should -BeExactly 'Contoso'
        $definition.Nodes | Should -Be @('Pkg-N1')
        $modules.dbatools | Should -Not -BeNullOrEmpty
        $modules.Pester | Should -Not -BeNullOrEmpty

        $allText = (Get-ChildItem -LiteralPath $script:extracted -Recurse -File | Get-Content -Raw) -join "`n"
        $allText | Should -Not -Match ([regex]::Escape($script:version.Id))
        $allText | Should -Not -Match 'alice'
        $allText | Should -Not -Match '\d{4}-\d{2}-\d{2}T\d{2}:\d{2}'
    }

    It 'Leaves no staging folder behind' {
        @(Get-ChildItem -LiteralPath $script:output -Force | Where-Object -FilterScript { $_.Name -like '.staging-*' }).Count | Should -Be 0
    }

    It 'Returns the existing package when the content hash is the same' {
        $again = Invoke-TestPackage -Context $script:data.ContosoAuthor -VersionId $script:version.Id -OutputPath $script:output -TemplatePath $script:template

        $again.Id | Should -Be $script:package.Id
        $again.ContentHash | Should -BeExactly $script:package.ContentHash
        Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table Package | Should -Be 1
    }

    It 'Gives the same content hash from another database, folder, and culture' {
        $otherData = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'other-machine.db')
        $otherVersion = New-SqlWizardTestDefinitionVersion -Context $otherData.ContosoAuthor -CustomerId $otherData.ContosoId -Name 'Pkg'
        $otherTemplate = Join-Path -Path $TestDrive -ChildPath 'other-template'
        Copy-Item -LiteralPath $script:template -Destination $otherTemplate -Recurse

        $original = [System.Globalization.CultureInfo]::CurrentCulture
        try {
            [System.Globalization.CultureInfo]::CurrentCulture = [System.Globalization.CultureInfo]::new('de-DE')
            $other = Invoke-TestPackage -Context $otherData.ContosoAuthor -VersionId $otherVersion.Id -OutputPath (Join-Path -Path $TestDrive -ChildPath 'other-packages') -TemplatePath $otherTemplate
        }
        finally {
            [System.Globalization.CultureInfo]::CurrentCulture = $original
        }

        $other.ContentHash | Should -BeExactly $script:package.ContentHash
    }

    It 'Generates a new package with a new hash when the template changes' {
        $changedTemplate = New-TestTemplate -Path (Join-Path -Path $TestDrive -ChildPath 'changed-template') -File @{ 'Invoke-SqlInstall.ps1' = "'changed'`r`n" }

        $changed = Invoke-TestPackage -Context $script:data.ContosoAuthor -VersionId $script:version.Id -OutputPath $script:output -TemplatePath $changedTemplate

        $changed.ContentHash | Should -Not -Be $script:package.ContentHash
        $changed.Id | Should -Not -Be $script:package.Id
        Test-Path -LiteralPath $changed.FilePath | Should -BeTrue
    }

    Context 'When generation must stop' {
        BeforeEach {
            $script:failOutput = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
            $script:packagesBefore = Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table Package
        }

        AfterEach {
            Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table Package | Should -Be $script:packagesBefore
            @(Get-ChildItem -LiteralPath $script:failOutput -Force -ErrorAction SilentlyContinue).Count | Should -Be 0
        }

        It 'Blocks a planted secret' {
            $secretTemplate = New-TestTemplate -Path (Join-Path -Path $TestDrive -ChildPath 'secret-template') -File @{ 'Steps/Connect.ps1' = "`$connection = 'Server=sql1;User Id=sa;Password=Sup3rSecret!;'`r`n" }

            { Invoke-TestPackage -Context $script:data.ContosoAuthor -VersionId $script:version.Id -OutputPath $script:failOutput -TemplatePath $secretTemplate } |
                Should -Throw -ExceptionType ([System.InvalidOperationException]) -ExpectedMessage '*Steps/Connect.ps1 line 1 (ConnectionStringPassword)*'
        }

        It 'Blocks a template file that does not parse' {
            $brokenTemplate = New-TestTemplate -Path (Join-Path -Path $TestDrive -ChildPath 'broken-template') -File @{ 'Steps/Broken.ps1' = "function x {`r`n" }

            { Invoke-TestPackage -Context $script:data.ContosoAuthor -VersionId $script:version.Id -OutputPath $script:failOutput -TemplatePath $brokenTemplate } |
                Should -Throw -ExceptionType ([System.InvalidOperationException]) -ExpectedMessage '*Steps/Broken.ps1*'
        }

        It 'Blocks a template file that would replace a generated file' {
            $collidingTemplate = New-TestTemplate -Path (Join-Path -Path $TestDrive -ChildPath 'colliding-template') -File @{ 'readme.md' = "# mine`r`n" }

            { Invoke-TestPackage -Context $script:data.ContosoAuthor -VersionId $script:version.Id -OutputPath $script:failOutput -TemplatePath $collidingTemplate } |
                Should -Throw -ExceptionType ([System.InvalidOperationException]) -ExpectedMessage '*readme.md*'
        }

        It 'Refuses a version whose SQL Server version is no longer supported' {
            Mock -ModuleName $script:moduleName -CommandName Get-SqlWizardSqlVersion -MockWith { }

            $thrown = $null
            try {
                Invoke-TestPackage -Context $script:data.ContosoAuthor -VersionId $script:version.Id -OutputPath $script:failOutput -TemplatePath $script:template
            }
            catch {
                $thrown = $_.Exception
            }

            $thrown | Should -BeOfType ([System.ArgumentException])
            $thrown.Data['ValidationErrors'].Field | Should -Contain 'Pkg-N1: sqlVersion'
        }

        It 'Refuses a version that breaks today''s policy of the baseline, with the violations' {
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
                param ($Data)
                $null = Set-SqlWizardBaselineProfile -Context $Data.Admin -Settings @{} -Policy @(@{ setting = 'tlsThumbprint'; type = 'Required'; reason = 'Every server uses TLS.' }) -Confirm:$false
            }
            $thrown = $null
            try {
                Invoke-TestPackage -Context $script:data.ContosoAuthor -VersionId $script:version.Id -OutputPath $script:failOutput -TemplatePath $script:template
            }
            catch {
                $thrown = $_.Exception
            }
            finally {
                InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
                    param ($Data)
                    $null = Set-SqlWizardBaselineProfile -Context $Data.Admin -Settings @{} -Policy @() -Confirm:$false
                }
            }

            $thrown | Should -BeOfType ([System.InvalidOperationException])
            $thrown.Message | Should -BeLike '*breaks 1 policy rule(s)*Every server uses TLS.*'
            $thrown.Data['PolicyViolations'][0].RuleOrigin | Should -Be 'Baseline'
        }

        It 'Refuses a reader' {
            { Invoke-TestPackage -Context $script:data.ContosoReader -VersionId $script:version.Id -OutputPath $script:failOutput -TemplatePath $script:template } |
                Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }

        It 'Reports another customer''s version as missing' {
            { Invoke-TestPackage -Context $script:data.FabrikamAuthor -VersionId $script:version.Id -OutputPath $script:failOutput -TemplatePath $script:template } |
                Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }

    Context 'Custom steps' {
        BeforeAll {
            $script:stepRoot = Join-Path -Path $TestDrive -ChildPath 'step-library'
            $script:stepIds = Initialize-SqlWizardTestStepChoice -Data $script:data -Root $script:stepRoot
            $script:stepCache = Join-Path -Path $script:stepRoot -ChildPath 'cache'
            $chosen = @(@{ stepVersionId = $script:stepIds['First 1.0.0']; mode = 'Handoff'; parameters = @{ Text = 'hi' } })
            $script:stepVersion = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'Steps' -CustomStep $chosen
            $script:invokeStepPackage = {
                param ([string]$OutputPath)
                InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.ContosoAuthor; VersionId = $script:stepVersion.Id; OutputPath = $OutputPath; TemplatePath = $script:template; StepCachePath = $script:stepCache } -ScriptBlock {
                    param ($Context, $VersionId, $OutputPath, $TemplatePath, $StepCachePath)
                    New-SqlWizardPackage -Context $Context -DefinitionVersionId $VersionId -OutputPath $OutputPath -TemplatePath $TemplatePath -StepCachePath $StepCachePath
                }
            }
            $script:stepOutput = Join-Path -Path $TestDrive -ChildPath 'step-packages'
            $script:stepPackage = & $script:invokeStepPackage $script:stepOutput
            $script:stepExtracted = Join-Path -Path $TestDrive -ChildPath 'step-extracted'
            Expand-Archive -LiteralPath $script:stepPackage.FilePath -DestinationPath $script:stepExtracted
        }

        It 'Copies each pinned step from the cache with the pinned hash' {
            Test-Path -LiteralPath (Join-Path -Path $script:stepExtracted -ChildPath 'Steps/First/step.psd1') | Should -BeTrue
            Test-Path -LiteralPath (Join-Path -Path $script:stepExtracted -ChildPath 'Steps/First/First.ps1') | Should -BeTrue
            Test-Path -LiteralPath (Join-Path -Path $script:stepExtracted -ChildPath 'Steps/Second') | Should -BeFalse -Because 'only the pinned steps enter the package'
            $pinned = (InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.ContosoAuthor; Id = $script:stepVersion.Id } -ScriptBlock {
                    param ($Context, $Id)
                    Get-SqlWizardDefinitionVersion -Context $Context -Id $Id
                }).CustomSteps[0]
            $copied = InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = (Join-Path -Path $script:stepExtracted -ChildPath 'Steps/First') } -ScriptBlock {
                param ($Path)
                (Get-SqlWizardContentHash -Path $Path).ContentHash
            }
            $copied | Should -Be $pinned.Hash
        }

        It 'Writes the mode and the values of each step into the definition' {
            $definitionData = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $script:stepExtracted -ChildPath 'Definition.psd1')
            $definitionData.CustomSteps.Keys | Should -Be @('First')
            $definitionData.CustomSteps.First.Mode | Should -Be 'Handoff'
            $definitionData.CustomSteps.First.Parameters.Text | Should -Be 'hi'
            $definitionData.CustomSteps.First.Module | Should -Be 'SqlInstallSteps.Test'
            $definitionData.CustomSteps.First.ModuleVersion | Should -Be '1.0.0'
            $definitionData.CustomSteps.First.Version | Should -Be '1.0.0'
            (Import-PowerShellDataFile -LiteralPath (Join-Path -Path $script:extracted -ChildPath 'Definition.psd1')).ContainsKey('CustomSteps') | Should -BeFalse -Because 'a version without custom steps keeps its earlier definition file'
        }

        It 'Gives the same content hash when generated again' {
            $again = & $script:invokeStepPackage $script:stepOutput
            $again.ContentHash | Should -Be $script:stepPackage.ContentHash
            $again.Id | Should -Be $script:stepPackage.Id
        }

        It 'Refuses to regenerate an older version whose step was turned off for the customer, as an error of step 9' {
            # A step in use by the latest version cannot be turned off; version 2 drops it first.
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Version = $script:stepVersion; Node = (New-SqlWizardTestNode -ComputerName 'Steps-N1'); Answers = (New-SqlWizardTestAnswers) } -ScriptBlock {
                param ($Data, $Version, $Node, $Answers)
                $null = Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $Version.DefinitionId -Topology 'Standalone' -SqlVersion '2022' -Answers $Answers -Node @($Node)
            }
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:stepIds['First 1.0.0'] } -ScriptBlock {
                param ($Data, $Id)
                $null = Set-SqlWizardCustomerStep -Context $Data.Admin -CustomerId $Data.ContosoId -StepVersionId $Id -State Off -Confirm:$false
            }
            try {
                $failure = $null
                try {
                    $null = & $script:invokeStepPackage (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N')))
                }
                catch {
                    $failure = $_.Exception
                }
                $failure | Should -BeOfType ([System.ArgumentException])
                $failure.Data['ValidationErrors'].Step | Should -Contain 9
                $failure.Data['ValidationErrors'].Message | Should -Contain 'Version 1.0.0 is turned off for this customer. Untick the step or use version 1.1.0.'
            }
            finally {
                InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:stepIds['First 1.0.0'] } -ScriptBlock {
                    param ($Data, $Id)
                    $null = Set-SqlWizardCustomerStep -Context $Data.Admin -CustomerId $Data.ContosoId -StepVersionId $Id -State Enabled -Confirm:$false
                }
            }
        }

        It 'Refuses step files in the cache that differ from the pinned ones and leaves no package' {
            $stepScript = Join-Path -Path $script:stepCache -ChildPath 'SqlInstallSteps.Test\1.0.0\Steps\First\First.ps1'
            $original = [System.IO.File]::ReadAllText($stepScript)
            $failOutput = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
            try {
                [System.IO.File]::WriteAllText($stepScript, $original + "
# changed
")
                { & $script:invokeStepPackage $failOutput } | Should -Throw -ExceptionType ([System.InvalidOperationException]) -ExpectedMessage '*files of step First in the step cache differ from the ones the version pinned*'
                @(Get-ChildItem -LiteralPath $failOutput -Filter '*.zip' -ErrorAction SilentlyContinue).Count | Should -Be 0
            }
            finally {
                [System.IO.File]::WriteAllText($stepScript, $original)
            }
        }
    }

    Context 'Optional tool archives' {
        BeforeAll {
            $script:toolVersion = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'Tools' -AnswerOverride @{ optionalTools = @('WhoIsActive') }
            $script:archiveFolder = Join-Path -Path $TestDrive -ChildPath 'tool-archives'
            $null = New-Item -Path $script:archiveFolder -ItemType Directory -Force
        }

        It 'Refuses a chosen tool without an archive and leaves no package' {
            $failOutput = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
            {
                InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.ContosoAuthor; VersionId = $script:toolVersion.Id; OutputPath = $failOutput; TemplatePath = $script:template; ToolArchivePath = $script:archiveFolder } -ScriptBlock {
                    param ($Context, $VersionId, $OutputPath, $TemplatePath, $ToolArchivePath)
                    New-SqlWizardPackage -Context $Context -DefinitionVersionId $VersionId -OutputPath $OutputPath -TemplatePath $TemplatePath -ToolArchivePath $ToolArchivePath
                }
            } | Should -Throw -ExceptionType ([System.InvalidOperationException]) -ExpectedMessage '*chooses sp_WhoIsActive, and the archive is missing; an administrator sets it on Administration > Software.'
            Test-Path -LiteralPath $failOutput | Should -BeFalse
        }

        It 'Carries the archive of a chosen tool, which changes the content hash' {
            $archive = Join-Path -Path $script:archiveFolder -ChildPath 'WhoIsActive.zip'
            [System.IO.File]::WriteAllBytes($archive, [byte[]](80, 75, 5, 6, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
            $output = Join-Path -Path $TestDrive -ChildPath 'tool-packages'

            $package = InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.ContosoAuthor; VersionId = $script:toolVersion.Id; OutputPath = $output; TemplatePath = $script:template; ToolArchivePath = $script:archiveFolder } -ScriptBlock {
                param ($Context, $VersionId, $OutputPath, $TemplatePath, $ToolArchivePath)
                New-SqlWizardPackage -Context $Context -DefinitionVersionId $VersionId -OutputPath $OutputPath -TemplatePath $TemplatePath -ToolArchivePath $ToolArchivePath
            }

            $extracted = Join-Path -Path $TestDrive -ChildPath 'tool-extracted'
            Expand-Archive -LiteralPath $package.FilePath -DestinationPath $extracted
            (Get-FileHash -LiteralPath (Join-Path -Path $extracted -ChildPath 'Tools/WhoIsActive.zip')).Hash | Should -Be (Get-FileHash -LiteralPath $archive).Hash
            $manifest = Get-Content -LiteralPath (Join-Path -Path $extracted -ChildPath 'manifest.json') -Raw | ConvertFrom-Json
            $manifest.files | Should -Contain "Tools/WhoIsActive.zip $((Get-FileHash -LiteralPath $archive).Hash)"
        }

        It 'Carries the customer''s own archive in place of the MSP''s (plan P57)' {
            $ownFolder = Join-Path -Path $script:archiveFolder -ChildPath "customers\$($script:data.ContosoId)"
            $null = New-Item -Path $ownFolder -ItemType Directory -Force
            $own = Join-Path -Path $ownFolder -ChildPath 'WhoIsActive.zip'
            [System.IO.File]::WriteAllBytes($own, [byte[]](80, 75, 5, 6, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 65))
            try {
                $package = InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.ContosoAuthor; VersionId = $script:toolVersion.Id; OutputPath = (Join-Path -Path $TestDrive -ChildPath 'own-tool-packages'); TemplatePath = $script:template; ToolArchivePath = $script:archiveFolder } -ScriptBlock {
                    param ($Context, $VersionId, $OutputPath, $TemplatePath, $ToolArchivePath)
                    New-SqlWizardPackage -Context $Context -DefinitionVersionId $VersionId -OutputPath $OutputPath -TemplatePath $TemplatePath -ToolArchivePath $ToolArchivePath
                }

                $extracted = Join-Path -Path $TestDrive -ChildPath 'own-tool-extracted'
                Expand-Archive -LiteralPath $package.FilePath -DestinationPath $extracted
                (Get-FileHash -LiteralPath (Join-Path -Path $extracted -ChildPath 'Tools/WhoIsActive.zip')).Hash | Should -Be (Get-FileHash -LiteralPath $own).Hash
            }
            finally {
                Remove-Item -LiteralPath $own -Force
            }
        }
    }

    Context 'Requests for owner teams' {
        BeforeAll {
            $answers = New-SqlWizardTestAnswers
            $answers['registerSpn'] = $true
            $answers['gmsaOu'] = 'OU=SQL,DC=contoso,DC=com'
            $node = New-SqlWizardTestNode -ComputerName 'Req-N1'
            $script:requestVersion = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Answers = $answers; Node = $node } -ScriptBlock {
                param ($Data, $Answers, $Node)
                $null = New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'AD' -Confirm:$false
                $layer = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
                $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $layer.Id -Name 'Prod' -Confirm:$false
                $null = Set-SqlWizardProfile -Context $Data.Admin -Id $prod.Id -ExecutionMode @{ AD = 'Handoff' } -Confirm:$false
                $definition = New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'Req' -Owner 'DBA team'
                Save-SqlWizardDefinitionVersion -Context $Data.ContosoAuthor -DefinitionId $definition.Id -Topology Standalone -SqlVersion '2022' -Answers $Answers -Node @($Node) -ProfileId $prod.Id
            }
            $script:requestPackage = Invoke-TestPackage -Context $script:data.ContosoAuthor -VersionId $script:requestVersion.Id -OutputPath (Join-Path -Path $TestDrive -ChildPath 'request-packages') -TemplatePath $script:template
            $script:requestExtracted = Join-Path -Path $TestDrive -ChildPath 'request-extracted'
            Expand-Archive -LiteralPath $script:requestPackage.FilePath -DestinationPath $script:requestExtracted
        }

        It 'Writes the team modes of the profiles into the definition' {
            $definition = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $script:requestExtracted -ChildPath 'Definition.psd1')

            $definition.ExecutionModes.AD | Should -BeExactly 'Handoff'
        }

        It 'Carries requests.md, requests.json, and the script of the AD team, covered by the manifest' {
            $markdown = Get-Content -LiteralPath (Join-Path -Path $script:requestExtracted -ChildPath 'prerequisites/requests.md') -Raw
            $script = Get-Content -LiteralPath (Join-Path -Path $script:requestExtracted -ChildPath 'prerequisites/Request-AD.ps1') -Raw

            $markdown | Should -BeLike '*# Requests for Req, version 1*## AD team*Create the gMSA sqldev01$*- OU: OU=SQL,DC=contoso,DC=com*Step GmsaAccount, Handoff from the profile Environment Prod.*Register the SPNs on sqldev01$*- MSSQLSvc/Req-N1.contoso.com*'
            $script | Should -BeLike "#Requires -Modules ActiveDirectory*New-ADServiceAccount -Name 'sqldev01'*Set-ADObject*"
            $manifest = Get-Content -LiteralPath (Join-Path -Path $script:requestExtracted -ChildPath 'manifest.json') -Raw | ConvertFrom-Json
            @($manifest.files | Where-Object -FilterScript { $_ -like 'prerequisites/*' }).Count | Should -Be 3
        }

        It 'Stores the requests of the AD team as Sent with the package, and again generates none twice (WP15)' {
            $requests = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Version = $script:requestVersion } -ScriptBlock {
                param ($Data, $Version)
                @(Get-SqlWizardPrerequisiteRequest -Context $Data.ContosoReader -DefinitionVersionId $Version.Id)
            }
            @($requests.Title | Sort-Object) | Should -Be @('Create the gMSA sqldev01$', 'Register the SPNs on sqldev01$')
            @($requests | Where-Object -Property Status -NE 'Sent').Count | Should -Be 0
            @($requests | Where-Object -Property PackageId -NE $script:requestPackage.Id).Count | Should -Be 0

            $again = Invoke-TestPackage -Context $script:data.ContosoAuthor -VersionId $script:requestVersion.Id -OutputPath (Join-Path -Path $TestDrive -ChildPath 'request-packages') -TemplatePath $script:template
            $again.Id | Should -Be $script:requestPackage.Id
            Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table PrerequisiteRequest | Should -Be 2
            Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table RequestEvent | Should -Be 4
        }

        It 'Writes no prerequisites folder and no team modes without them' {
            Test-Path -LiteralPath (Join-Path -Path $script:extracted -ChildPath 'prerequisites') | Should -BeFalse
            (Import-PowerShellDataFile -LiteralPath (Join-Path -Path $script:extracted -ChildPath 'Definition.psd1')).ContainsKey('ExecutionModes') | Should -BeFalse
        }
    }

    # Last, because the required SSMS version it sets goes into every package generated afterwards.
    Context 'Required SSMS version and layout share' {
        BeforeAll {
            # ssmsPath is a retired answer that an earlier app version saved; the package takes the customer's share instead.
            $script:ssmsVersion = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'Ssms' -AnswerOverride @{ installSsms = $true; ssmsPath = '\\old\answer' }
        }

        It 'Refuses a definition that installs SSMS while no version is required, and leaves no package' {
            $failOutput = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))

            { Invoke-TestPackage -Context $script:data.ContosoAuthor -VersionId $script:ssmsVersion.Id -OutputPath $failOutput -TemplatePath $script:template } |
                Should -Throw -ExceptionType ([System.InvalidOperationException]) -ExpectedMessage '*installs SSMS, and no required SSMS version is set; an administrator sets it on Administration > Software.'
            Test-Path -LiteralPath $failOutput | Should -BeFalse
        }

        It 'Refuses a definition that installs SSMS while the customer has no layout share' {
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
                param ($Data)
                $null = Set-SqlWizardSoftwareRequirement -Context $Data.Admin -Name 'SSMS' -Version '22.13.2' -Confirm:$false
            }
            $failOutput = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))

            { Invoke-TestPackage -Context $script:data.ContosoAuthor -VersionId $script:ssmsVersion.Id -OutputPath $failOutput -TemplatePath $script:template } |
                Should -Throw -ExceptionType ([System.InvalidOperationException]) -ExpectedMessage '*customer contoso has no SSMS layout share; an administrator sets it on Administration > Software.'
        }

        It 'Records the required version and the customer''s layout share in every node' {
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
                param ($Data)
                $null = Set-SqlWizardCustomerSsmsLayout -Context $Data.Admin -Id $Data.ContosoId -Path '\\fileserver\media\SSMS' -Confirm:$false
            }
            $output = Join-Path -Path $TestDrive -ChildPath 'ssms-packages'

            $package = Invoke-TestPackage -Context $script:data.ContosoAuthor -VersionId $script:ssmsVersion.Id -OutputPath $output -TemplatePath $script:template

            $extracted = Join-Path -Path $TestDrive -ChildPath 'ssms-extracted'
            Expand-Archive -LiteralPath $package.FilePath -DestinationPath $extracted
            $node = Import-PowerShellDataFile -LiteralPath (Get-ChildItem -Path (Join-Path -Path $extracted -ChildPath 'Nodes') -Filter '*.psd1' | Select-Object -First 1).FullName
            $node.Settings['installSsms'] | Should -BeTrue
            $node.Settings['ssmsPath'] | Should -Be '\\fileserver\media\SSMS'
            $node.Settings['ssmsRequiredVersion'] | Should -Be '22.13.2'
            $node.Origin['ssmsRequiredVersion'] | Should -Be 'Administrator'
            $node.Origin['ssmsPath'] | Should -Be 'Customer'
        }

        It 'Records the customer''s own required version instead of the global one (plan P26)' {
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
                param ($Data)
                $null = Set-SqlWizardCustomerSsmsVersion -Context $Data.Admin -Id $Data.ContosoId -Version '22.14.0' -Confirm:$false
            }
            try {
                $package = Invoke-TestPackage -Context $script:data.ContosoAuthor -VersionId $script:ssmsVersion.Id -OutputPath (Join-Path -Path $TestDrive -ChildPath 'own-ssms-packages') -TemplatePath $script:template

                $extracted = Join-Path -Path $TestDrive -ChildPath 'own-ssms-extracted'
                Expand-Archive -LiteralPath $package.FilePath -DestinationPath $extracted
                $node = Import-PowerShellDataFile -LiteralPath (Get-ChildItem -Path (Join-Path -Path $extracted -ChildPath 'Nodes') -Filter '*.psd1' | Select-Object -First 1).FullName
                $node.Settings['ssmsRequiredVersion'] | Should -Be '22.14.0'
                $node.Origin['ssmsRequiredVersion'] | Should -Be 'Customer'
            }
            finally {
                InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
                    param ($Data)
                    $null = Set-SqlWizardCustomerSsmsVersion -Context $Data.Admin -Id $Data.ContosoId -Version '' -Confirm:$false
                }
            }
        }
    }
}
