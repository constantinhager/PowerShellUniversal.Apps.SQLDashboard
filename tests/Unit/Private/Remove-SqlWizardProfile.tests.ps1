BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Remove-SqlWizardProfile' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'profile-remove.db')
        $script:ids = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Confirm:$false
            $test = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Test' -Settings @{ maxDop = 2 } -Confirm:$false
            $null = New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'SQL-B' -Owner 'x' -ProfileId $prod.Id -Confirm:$false
            $null = New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'SQL-A' -Owner 'x' -ProfileId $prod.Id -Confirm:$false
            @{ Prod = $prod.Id; Test = $test.Id }
        }
    }

    It 'Refuses a profile that definitions use and names them' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            { Remove-SqlWizardProfile -Context $Data.Admin -Id $Ids.Prod -Confirm:$false } | Should -Throw -ExceptionType ([System.InvalidOperationException]) -ExpectedMessage '*used by SQL-A, SQL-B*'
            Get-SqlWizardProfile -Context $Data.Admin -Id $Ids.Prod | Should -Not -BeNullOrEmpty
        }
    }

    It 'Refuses an Author, and a profile the caller cannot see like an unknown one' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            { Remove-SqlWizardProfile -Context $Data.ContosoAuthor -Id $Ids.Test -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
            { Remove-SqlWizardProfile -Context $Data.FabrikamAuthor -Id $Ids.Test -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
            { Remove-SqlWizardProfile -Context $Data.Admin -Id ([guid]::NewGuid().ToString()) -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }

    It 'Removes a profile no definition uses' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            Remove-SqlWizardProfile -Context $Data.Admin -Id $Ids.Test -Confirm:$false
            @(Get-SqlWizardProfile -Context $Data.Admin -CustomerId $Data.ContosoId).Name | Should -Be @('Prod')
        }
    }
}
