BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}
Describe 'Copy-SqlWizardStepModuleSource' -Tag 'Unit' {
    BeforeAll {
        $script:modules = Join-Path -Path $TestDrive -ChildPath 'modules'
        $null = New-SqlWizardTestStepModule -Root $script:modules -Version '1.0.0'
        # A module without a version folder, as a Git working copy holds it.
        $flat = New-SqlWizardTestStepModule -Root (Join-Path -Path $TestDrive -ChildPath 'flat') -ModuleName 'SqlInstallSteps.Flat' -Version '2.0.0'
        $script:flatRoot = Join-Path -Path $TestDrive -ChildPath 'flatsource'
        $null = New-Item -Path (Join-Path -Path $script:flatRoot -ChildPath 'SqlInstallSteps.Flat') -ItemType Directory -Force
        Get-ChildItem -LiteralPath $flat | Copy-Item -Destination (Join-Path -Path $script:flatRoot -ChildPath 'SqlInstallSteps.Flat') -Recurse
    }

    It 'Copies a version folder of a folder source' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Modules = $script:modules } -ScriptBlock {
            param ($Modules)
            $source = [pscustomobject]@{ PSTypeName = 'SqlWizard.StepSource'; Name = 'Folder'; Kind = 'Folder'; Location = $Modules; Path = $Modules }
            $staging = Join-Path -Path $TestDrive -ChildPath 'staging1'
            $target = Copy-SqlWizardStepModuleSource -Source $source -ModuleName 'SqlInstallSteps.Test' -Version '1.0.0' -StagingPath $staging
            $target | Should -Be (Join-Path -Path $staging -ChildPath 'SqlInstallSteps.Test\1.0.0')
            Join-Path -Path $target -ChildPath 'Steps\First\First.ps1' | Should -Exist
        }
    }

    It 'Copies a module folder without a version folder when its manifest has the version' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Root = $script:flatRoot } -ScriptBlock {
            param ($Root)
            $source = [pscustomobject]@{ PSTypeName = 'SqlWizard.StepSource'; Name = 'Git'; Kind = 'Folder'; Location = $Root; Path = $Root }
            $target = Copy-SqlWizardStepModuleSource -Source $source -ModuleName 'SqlInstallSteps.Flat' -Version '2.0.0' -StagingPath (Join-Path -Path $TestDrive -ChildPath 'staging2')
            Join-Path -Path $target -ChildPath 'SqlInstallSteps.Flat.psd1' | Should -Exist
            { Copy-SqlWizardStepModuleSource -Source $source -ModuleName 'SqlInstallSteps.Flat' -Version '3.0.0' -StagingPath (Join-Path -Path $TestDrive -ChildPath 'staging3') } | Should -Throw -ExpectedMessage 'SqlInstallSteps.Flat 3.0.0 is not in the folder*'
        }
    }

    It 'Saves a repository version without loading it and drops the PSResourceGet record' {
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            Mock -CommandName Save-PSResource -MockWith {
                # Like Save-PSResource, which refuses a folder that does not exist.
                if (-not (Test-Path -LiteralPath $Path)) { throw "Cannot find path '$Path'" }
                $folder = Join-Path -Path $Path -ChildPath "$Name\$Version"
                $null = New-Item -Path $folder -ItemType Directory -Force
                Set-Content -LiteralPath (Join-Path -Path $folder -ChildPath "$Name.psd1") -Value "@{ ModuleVersion = '$Version' }"
                Set-Content -LiteralPath (Join-Path -Path $folder -ChildPath 'PSGetModuleInfo.xml') -Value '<xml />'
            }
            $source = [pscustomobject]@{ PSTypeName = 'SqlWizard.StepSource'; Name = 'Feed'; Kind = 'Repository'; Location = 'SqlWizardFeed'; Path = 'SqlWizardFeed' }
            $target = Copy-SqlWizardStepModuleSource -Source $source -ModuleName 'SqlInstallSteps.Lab' -Version '1.0.0' -StagingPath (Join-Path -Path $TestDrive -ChildPath 'staging4')
            Join-Path -Path $target -ChildPath 'PSGetModuleInfo.xml' | Should -Not -Exist
            Should -Invoke -CommandName Save-PSResource -ParameterFilter { $Repository -eq 'SqlWizardFeed' -and $SkipDependencyCheck } -Times 1 -Exactly
        }
    }
}