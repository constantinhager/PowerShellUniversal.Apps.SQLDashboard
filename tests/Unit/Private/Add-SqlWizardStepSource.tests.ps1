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
Describe 'Add-SqlWizardStepSource' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'source-add.db')
    }

    It 'Registers a repository and records who added it' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $source = Add-SqlWizardStepSource -Context $Data.Admin -Name 'Lab feed' -Kind Repository -Location ' SqlWizardFeed ' -Confirm:$false
            $source.Kind | Should -Be 'Repository'
            $source.Location | Should -Be 'SqlWizardFeed'
            $source.CreatedBy | Should -Be 'admin'
        }
    }

    It 'Refuses a second source with the same name' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Add-SqlWizardStepSource -Context $Data.Admin -Name 'lab feed' -Kind Folder -Location 'D:\Steps' -Confirm:$false } | Should -Throw -ExpectedMessage 'A step source named lab feed exists already.'
        }
    }

    It 'Refuses a folder that is not a full path and a repository name with spaces' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Add-SqlWizardStepSource -Context $Data.Admin -Name 'Relative' -Kind Folder -Location 'Steps' -Confirm:$false } | Should -Throw -ExpectedMessage 'Give the full path of the folder*'
            { Add-SqlWizardStepSource -Context $Data.Admin -Name 'Spaces' -Kind Repository -Location 'My Feed' -Confirm:$false } | Should -Throw -ExpectedMessage 'Name the repository as PSResourceGet knows it*'
        }
    }

    It 'Refuses a caller without the Administrator role' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Add-SqlWizardStepSource -Context $Data.ContosoAuthor -Name 'Mine' -Kind Folder -Location 'D:\Steps' -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }
}