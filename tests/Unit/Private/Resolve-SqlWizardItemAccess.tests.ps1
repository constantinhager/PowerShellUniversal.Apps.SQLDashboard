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
Describe 'Resolve-SqlWizardItemAccess' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'resolve.db')
        $script:version = New-SqlWizardTestDefinitionVersion -Context $script:data.ContosoAuthor -CustomerId $script:data.ContosoId -Name 'SQL-Resolve'
    }

    It 'Returns the customer of an accessible <ItemType>' -ForEach @(
        @{ ItemType = 'Customer'; IdProperty = 'CustomerId' }
        @{ ItemType = 'Definition'; IdProperty = 'DefinitionId' }
        @{ ItemType = 'DefinitionVersion'; IdProperty = 'Id' }
    ) {
        $result = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; ItemType = $ItemType; Id = $script:version.$IdProperty } -ScriptBlock {
            param ($Data, $ItemType, $Id)
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                Resolve-SqlWizardItemAccess -Context $Data.ContosoReader -Connection $connection -ItemType $ItemType -Id $Id -Permission Read
            }
            finally {
                $connection.Dispose()
            }
        }

        $result | Should -Be $script:data.ContosoId
    }

    It 'Returns nothing for an ID that does not exist' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                Resolve-SqlWizardItemAccess -Context $Data.Admin -Connection $connection -ItemType Definition -Id ([guid]::NewGuid().ToString()) -Permission Read | Should -BeNullOrEmpty
            }
            finally {
                $connection.Dispose()
            }
        }
    }

    It 'Throws when a reader needs Author' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $script:version.DefinitionId } -ScriptBlock {
            param ($Data, $Id)
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                { Resolve-SqlWizardItemAccess -Context $Data.ContosoReader -Connection $connection -ItemType Definition -Id $Id -Permission Author } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
            }
            finally {
                $connection.Dispose()
            }
        }
    }
}
