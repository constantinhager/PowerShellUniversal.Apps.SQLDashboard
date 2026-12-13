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
Describe 'Add-SqlWizardPackage' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'package.db')
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-Package'
    }

    It 'Records a package with the hash in upper case' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Version = $script:version } -ScriptBlock {
            param ($Data, $Version)
            $package = Add-SqlWizardPackage -Context $Data.ContosoAuthor -DefinitionVersionId $Version.Id -ContentHash ('ab' * 32) -GeneratorVersion '0.2.0' -FilePath 'C:\ProgramData\SqlInstallWizard\Packages\p.zip'

            $package.ContentHash | Should -BeExactly ('AB' * 32)
            $package.CustomerId | Should -Be $Data.ContosoId
        }
    }

    It 'Refuses a reader' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Version = $script:version } -ScriptBlock {
            param ($Data, $Version)
            { Add-SqlWizardPackage -Context $Data.ContosoReader -DefinitionVersionId $Version.Id -ContentHash ('ab' * 32) -GeneratorVersion '0.2.0' -FilePath 'x.zip' } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }
}
