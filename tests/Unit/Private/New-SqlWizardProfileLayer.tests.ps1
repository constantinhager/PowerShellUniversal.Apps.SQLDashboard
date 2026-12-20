BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'New-SqlWizardProfileLayer' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'layer-new.db')
    }

    It 'Adds layers at the end of the customer''s merge order' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $first = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $second = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Application' -Confirm:$false
            $first.PSObject.TypeNames | Should -Contain 'SqlWizard.ProfileLayer'
            $first.Position | Should -Be 1
            $second.Position | Should -Be 2
            $second.Profiles | Should -BeNullOrEmpty
            (New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.FabrikamId -Name 'Environment' -Confirm:$false).Position | Should -Be 1
        }
    }

    It 'Refuses <Case>' -ForEach @(
        @{ Case = 'a duplicate name in any letter case'; Name = 'environment'; Exception = [System.InvalidOperationException] }
        @{ Case = 'a name with a space'; Name = 'Data center'; Exception = [System.ArgumentException] }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Name = $Name; Exception = $Exception } -ScriptBlock {
            param ($Data, $Name, $Exception)
            { New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name $Name -Confirm:$false } | Should -Throw -ExceptionType $Exception
        }
    }

    It 'Refuses an Author, and an unknown customer like one the caller cannot see' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { New-SqlWizardProfileLayer -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'Site' -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
            { New-SqlWizardProfileLayer -Context $Data.FabrikamAuthor -CustomerId $Data.ContosoId -Name 'Site' -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
            { New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId ([guid]::NewGuid().ToString()) -Name 'Site' -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }
}
