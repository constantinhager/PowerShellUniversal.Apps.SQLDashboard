BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath 'SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# WP1 exit criterion: cross-customer read, save, clone, generate, and download
# return nothing. Reads return nothing; writes fail with the same not-found
# error as an unknown ID and change no rows.
Describe 'Customer isolation in the data access layer' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'isolation.db')
        $script:contosoVersion = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-Contoso'
        $script:contosoPackage = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Version = $script:contosoVersion } -ScriptBlock {
            param ($Data, $Version)
            Add-SqlWizardPackage -Context $Data.ContosoAuthor -DefinitionVersionId $Version.Id -ContentHash ('cd' * 32) -GeneratorVersion '0.2.0' -FilePath 'contoso.zip'
        }
        $script:ids = @{
            DefinitionId = $script:contosoVersion.DefinitionId
            VersionId    = $script:contosoVersion.Id
            PackageId    = $script:contosoPackage.Id
        }
    }

    Context 'A Fabrikam author with Contoso IDs' {
        It 'Reads no Contoso customer or definition' {
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
                param ($Data, $Ids)
                Get-SqlWizardCustomer -Context $Data.FabrikamAuthor -Id $Data.ContosoId | Should -BeNullOrEmpty
                Get-SqlWizardDefinition -Context $Data.FabrikamAuthor -Id $Ids.DefinitionId | Should -BeNullOrEmpty
                Get-SqlWizardDefinition -Context $Data.FabrikamAuthor -CustomerId $Data.ContosoId | Should -BeNullOrEmpty
                Get-SqlWizardDefinitionDraft -Context $Data.FabrikamAuthor -DefinitionId $Ids.DefinitionId | Should -BeNullOrEmpty
            }
        }

        It 'Reads no Contoso version, so nothing can be generated from it' {
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
                param ($Data, $Ids)
                Get-SqlWizardDefinitionVersion -Context $Data.FabrikamAuthor -Id $Ids.VersionId | Should -BeNullOrEmpty
                Get-SqlWizardDefinitionVersion -Context $Data.FabrikamAuthor -DefinitionId $Ids.DefinitionId | Should -BeNullOrEmpty
            }
        }

        It 'Downloads no Contoso package' {
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
                param ($Data, $Ids)
                Get-SqlWizardPackage -Context $Data.FabrikamAuthor -Id $Ids.PackageId | Should -BeNullOrEmpty
                Get-SqlWizardPackage -Context $Data.FabrikamAuthor -DefinitionVersionId $Ids.VersionId | Should -BeNullOrEmpty
            }
        }

        It 'Cannot <Action>, and gets the same error as for an unknown ID' -ForEach @(
            @{ Action = 'create a definition for Contoso'; Command = { param ($Context, $Data, $Ids, $Id) New-SqlWizardDefinition -Context $Context -CustomerId $Id -Name 'SQL-Intruder' -Owner 'x' }; IdKey = 'CustomerId' }
            @{ Action = 'save a draft of a Contoso definition'; Command = { param ($Context, $Data, $Ids, $Id) Set-SqlWizardDefinitionDraft -Context $Context -DefinitionId $Id -CurrentStep 1 -Answers @{} }; IdKey = 'DefinitionId' }
            @{ Action = 'save a version of a Contoso definition'; Command = { param ($Context, $Data, $Ids, $Id) Save-SqlWizardDefinitionVersion -Context $Context -DefinitionId $Id -Topology Standalone -SqlVersion '2022' -Answers @{} -Node @(@{ ComputerName = 'X1' }) }; IdKey = 'DefinitionId' }
            @{ Action = 'clone a Contoso version'; Command = { param ($Context, $Data, $Ids, $Id) Copy-SqlWizardDefinition -Context $Context -DefinitionVersionId $Id -Name 'SQL-Stolen' }; IdKey = 'VersionId' }
            @{ Action = 'add a package to a Contoso version'; Command = { param ($Context, $Data, $Ids, $Id) Add-SqlWizardPackage -Context $Context -DefinitionVersionId $Id -ContentHash ('ef' * 32) -GeneratorVersion '0.2.0' -FilePath 'x.zip' }; IdKey = 'VersionId' }
        ) {
            $countsBefore = foreach ($table in 'InstallDefinition', 'DefinitionDraft', 'DefinitionVersion', 'Package') {
                Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table $table
            }
            $contosoId = if ($IdKey -eq 'CustomerId') { $script:data.ContosoId } else { $script:ids[$IdKey] }

            InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids; Command = $Command; ContosoId = $contosoId } -ScriptBlock {
                param ($Data, $Ids, $Command, $ContosoId)
                $boundCommand = [scriptblock]::Create($Command.ToString())

                { & $boundCommand $Data.FabrikamAuthor $Data $Ids $ContosoId } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException]) -ExpectedMessage '*was not found*'
                { & $boundCommand $Data.FabrikamAuthor $Data $Ids ([guid]::NewGuid().ToString()) } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException]) -ExpectedMessage '*was not found*'
            }

            $countsAfter = foreach ($table in 'InstallDefinition', 'DefinitionDraft', 'DefinitionVersion', 'Package') {
                Get-SqlWizardTestRowCount -DatabasePath $script:data.DatabasePath -Table $table
            }
            $countsAfter | Should -Be $countsBefore
        }
    }

    Context 'A user without customer roles' {
        It 'Sees no customers, definitions, versions, or packages' {
            InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
                param ($Data, $Ids)
                Get-SqlWizardCustomer -Context $Data.NoCustomer | Should -BeNullOrEmpty
                Get-SqlWizardDefinition -Context $Data.NoCustomer | Should -BeNullOrEmpty
                Get-SqlWizardDefinitionVersion -Context $Data.NoCustomer -Id $Ids.VersionId | Should -BeNullOrEmpty
                Get-SqlWizardPackage -Context $Data.NoCustomer -Id $Ids.PackageId | Should -BeNullOrEmpty
            }
        }
    }
}
