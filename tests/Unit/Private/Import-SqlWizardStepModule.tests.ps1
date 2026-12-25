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
Describe 'Import-SqlWizardStepModule' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'import.db')
        $script:modules = Join-Path -Path $TestDrive -ChildPath 'modules'
        $script:cache = Join-Path -Path $TestDrive -ChildPath 'cache'
        $null = New-SqlWizardTestStepModule -Root $script:modules -Version '1.0.0' -StepName 'First', 'Second'
        $null = New-SqlWizardTestStepModule -Root $script:modules -Version '1.1.0' -StepName 'First', 'Second'
        $null = New-SqlWizardTestStepModule -Root $script:modules -Version '0.9.0'
        $null = New-SqlWizardTestStepModule -Root $script:modules -ModuleName 'SqlInstallSteps.Broken' -ManifestOverride @{ First = @{ Idempotent = '$false' } }
        $script:sourceId = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Modules = $script:modules } -ScriptBlock {
            param ($Data, $Modules)
            (Add-SqlWizardStepSource -Context $Data.Admin -Name 'Folder' -Kind Folder -Location $Modules -Confirm:$false).Id
        }
    }

    It 'Imports a valid version into the cache and records its steps and hashes' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; SourceId = $script:sourceId; Cache = $script:cache } -ScriptBlock {
            param ($Data, $SourceId, $Cache)
            $result = Import-SqlWizardStepModule -Context $Data.Admin -SourceId $SourceId -ModuleName 'SqlInstallSteps.Test' -Version '1.0.0' -CachePath $Cache -Confirm:$false
            $result.Status | Should -Be 'Imported'
            $result.Hash | Should -Match '^[0-9a-f]{64}$'
            Join-Path -Path $Cache -ChildPath 'SqlInstallSteps.Test\1.0.0\Steps\Second\Second.ps1' | Should -Exist
            @(Get-ChildItem -LiteralPath (Join-Path -Path $Cache -ChildPath 'SqlInstallSteps.Test') -Filter '*partial*') | Should -BeNullOrEmpty
            $module = Get-SqlWizardStepLibrary -Context $Data.Admin
            $module.Status | Should -Be 'Imported'
            $module.Steps.Name | Should -Be @('First', 'Second')
            $module.Steps[0].Hash | Should -Match '^[0-9a-f]{64}$'
            $module.Steps[0].Hash | Should -Not -Be $module.Steps[1].Hash
            $module.Steps[0].Manifest['RequestTemplate'] | Should -Be 'Please do First.'
        }
    }

    It 'Refuses the same version again and keeps the cache as it is' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; SourceId = $script:sourceId; Cache = $script:cache } -ScriptBlock {
            param ($Data, $SourceId, $Cache)
            $before = (Get-SqlWizardContentHash -Path (Join-Path -Path $Cache -ChildPath 'SqlInstallSteps.Test\1.0.0')).ContentHash
            $result = Import-SqlWizardStepModule -Context $Data.Admin -SourceId $SourceId -ModuleName 'SqlInstallSteps.Test' -Version '1.0.0' -CachePath $Cache -Confirm:$false
            $result.Status | Should -Be 'Refused'
            $result.Reasons[0] | Should -BeLike '*imported already; a cached version is never changed*'
            (Get-SqlWizardContentHash -Path (Join-Path -Path $Cache -ChildPath 'SqlInstallSteps.Test\1.0.0')).ContentHash | Should -Be $before
        }
    }

    It 'Deprecates the older version when a newer one is imported, and imports an older one as deprecated' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; SourceId = $script:sourceId; Cache = $script:cache } -ScriptBlock {
            param ($Data, $SourceId, $Cache)
            $null = Import-SqlWizardStepModule -Context $Data.Admin -SourceId $SourceId -ModuleName 'SqlInstallSteps.Test' -Version '1.1.0' -CachePath $Cache -Confirm:$false
            $null = Import-SqlWizardStepModule -Context $Data.Admin -SourceId $SourceId -ModuleName 'SqlInstallSteps.Test' -Version '0.9.0' -CachePath $Cache -Confirm:$false
            $library = @(Get-SqlWizardStepLibrary -Context $Data.Admin)
            $library.Version | Should -Be @('1.1.0', '1.0.0', '0.9.0')
            $library.Status | Should -Be @('Imported', 'Deprecated', 'Deprecated')
        }
    }

    It 'Refuses a version that fails a check, with every reason, and leaves nothing behind' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; SourceId = $script:sourceId; Cache = $script:cache } -ScriptBlock {
            param ($Data, $SourceId, $Cache)
            $result = Import-SqlWizardStepModule -Context $Data.Admin -SourceId $SourceId -ModuleName 'SqlInstallSteps.Broken' -Version '1.0.0' -CachePath $Cache -Confirm:$false
            $result.Status | Should -Be 'Refused'
            $result.Reasons | Should -Contain 'First: Idempotent is $false: a step must be safe to run again, so the library refuses it.'
            Join-Path -Path $Cache -ChildPath 'SqlInstallSteps.Broken' | Should -Not -Exist
            Get-SqlWizardStepLibrary -Context $Data.Admin | Where-Object -Property ModuleName -EQ 'SqlInstallSteps.Broken' | Should -BeNullOrEmpty
        }
    }

    It 'Refuses a version the source does not have' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; SourceId = $script:sourceId; Cache = $script:cache } -ScriptBlock {
            param ($Data, $SourceId, $Cache)
            $result = Import-SqlWizardStepModule -Context $Data.Admin -SourceId $SourceId -ModuleName 'SqlInstallSteps.Test' -Version '5.0.0' -CachePath $Cache -Confirm:$false
            $result.Status | Should -Be 'Refused'
            $result.Reasons[0] | Should -BeLike 'SqlInstallSteps.Test 5.0.0 could not be fetched from Folder*'
        }
    }

    It 'Refuses a caller without the Administrator role' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; SourceId = $script:sourceId; Cache = $script:cache } -ScriptBlock {
            param ($Data, $SourceId, $Cache)
            { Import-SqlWizardStepModule -Context $Data.ContosoAuthor -SourceId $SourceId -ModuleName 'SqlInstallSteps.Test' -Version '1.1.0' -CachePath $Cache -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }
}