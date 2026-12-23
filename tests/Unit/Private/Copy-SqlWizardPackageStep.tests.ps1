BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    function Invoke-TestCopy {
        param ([object]$Step, [string]$Destination, [string]$CachePath)
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Step = $Step; Destination = $Destination; CachePath = $CachePath } -ScriptBlock {
            param ($Step, $Destination, $CachePath)
            Copy-SqlWizardPackageStep -Step $Step -Destination $Destination -CachePath $CachePath
        }
    }
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Copy-SqlWizardPackageStep' -Tag 'Unit' {
    BeforeAll {
        $script:cache = Join-Path -Path $TestDrive -ChildPath 'cache'
        $script:stepFolder = Join-Path -Path $script:cache -ChildPath 'SqlInstallSteps.Test\1.2.0\Steps\Alpha'
        $null = New-Item -Path (Join-Path -Path $script:stepFolder -ChildPath 'docs') -ItemType Directory -Force
        [System.IO.File]::WriteAllText((Join-Path -Path $script:stepFolder -ChildPath 'step.psd1'), "@{ Name = 'Alpha' }`r`n")
        [System.IO.File]::WriteAllText((Join-Path -Path $script:stepFolder -ChildPath 'Alpha.ps1'), "function Test-SqlStepAlpha { `$true }`r`n")
        [System.IO.File]::WriteAllText((Join-Path -Path $script:stepFolder -ChildPath 'docs\README.md'), "# Alpha`n")
        $script:hash = InModuleScope -ModuleName $script:moduleName -Parameters @{ Path = $script:stepFolder } -ScriptBlock {
            param ($Path)
            (Get-SqlWizardContentHash -Path $Path).ContentHash
        }
        $script:step = [pscustomobject]@{ Name = 'Alpha'; ModuleName = 'SqlInstallSteps.Test'; ModuleVersion = '1.2.0'; Hash = $script:hash }
    }

    BeforeEach {
        $script:destination = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $null = New-Item -Path $script:destination -ItemType Directory
    }

    It 'Copies the step folder below Steps and returns the package paths' {
        $paths = Invoke-TestCopy -Step $script:step -Destination $script:destination -CachePath $script:cache

        @($paths | Sort-Object) | Should -Be @('Steps/Alpha/Alpha.ps1', 'Steps/Alpha/docs/README.md', 'Steps/Alpha/step.psd1')
        Get-Content -LiteralPath (Join-Path -Path $script:destination -ChildPath 'Steps\Alpha\Alpha.ps1') -Raw | Should -BeLike '*Test-SqlStepAlpha*'
    }

    It 'Refuses a step without a cache folder' {
        $missing = [pscustomobject]@{ Name = 'Beta'; ModuleName = 'SqlInstallSteps.Test'; ModuleVersion = '1.2.0'; Hash = $script:hash }

        { Invoke-TestCopy -Step $missing -Destination $script:destination -CachePath $script:cache } | Should -Throw -ExceptionType ([System.InvalidOperationException]) -ExpectedMessage '*step cache has no folder for step Beta of SqlInstallSteps.Test 1.2.0*'
    }

    It 'Refuses a step with the name of a built-in step' {
        $null = New-Item -Path (Join-Path -Path $script:destination -ChildPath 'Steps\Alpha') -ItemType Directory -Force

        { Invoke-TestCopy -Step $script:step -Destination $script:destination -CachePath $script:cache } | Should -Throw -ExceptionType ([System.InvalidOperationException]) -ExpectedMessage '*custom step Alpha has the name of a built-in step*'
    }

    It 'Refuses files that differ from the pinned ones' {
        $changed = [pscustomobject]@{ Name = 'Alpha'; ModuleName = 'SqlInstallSteps.Test'; ModuleVersion = '1.2.0'; Hash = ('0' * 64) }
        InModuleScope -ModuleName $script:moduleName -ScriptBlock { Mock -CommandName Write-PSFMessage -MockWith { } }

        { Invoke-TestCopy -Step $changed -Destination $script:destination -CachePath $script:cache } | Should -Throw -ExceptionType ([System.InvalidOperationException]) -ExpectedMessage '*files of step Alpha in the step cache differ from the ones the version pinned*'
        InModuleScope -ModuleName $script:moduleName -ScriptBlock {
            Should -Invoke -CommandName Write-PSFMessage -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warning' }
        }
    }
}
