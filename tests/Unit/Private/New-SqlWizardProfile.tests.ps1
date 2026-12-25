BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'New-SqlWizardProfile' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'profile-new.db')
        $script:ids = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            @{
                Contoso  = (New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false).Id
                Fabrikam = (New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.FabrikamId -Name 'Environment' -Confirm:$false).Id
            }
        }
    }

    It 'Adds a profile with any setting, the media mode included' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            $created = New-SqlWizardProfile -Context $Data.Admin -LayerId $Ids.Contoso -Name 'Prod' -Settings @{ authenticationMode = 'Windows'; domain = 'contoso.com'; mediaMode = 'CredSsp' } -Confirm:$false
            $created.PSObject.TypeNames | Should -Contain 'SqlWizard.Profile'
            $created.Name | Should -Be 'Prod'
            $created.LayerName | Should -Be 'Environment'
            $created.CustomerId | Should -Be $Data.ContosoId
            $created.Settings['authenticationMode'] | Should -Be 'Windows'
            $created.Settings['domain'] | Should -Be 'contoso.com'
            $created.Settings['mediaMode'] | Should -Be 'CredSsp'
            $created.UpdatedBy | Should -Be 'admin'
        }
    }

    It 'Takes the same name in another layer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            (New-SqlWizardProfile -Context $Data.Admin -LayerId $Ids.Fabrikam -Name 'Prod' -Confirm:$false).Name | Should -Be 'Prod'
        }
    }

    It 'Refuses <Case>' -ForEach @(
        @{ Case = 'a duplicate name in any letter case'; Name = 'PROD'; Settings = @{}; Exception = [System.InvalidOperationException]; Message = '*already*' }
        @{ Case = 'a name with a space'; Name = 'Prod West'; Settings = @{}; Exception = [System.ArgumentException]; Message = 'Profile name:*' }
        @{ Case = 'invalid settings'; Name = 'Test'; Settings = @{ tcpPort = 0 }; Exception = [System.ArgumentException]; Message = 'The profile settings are not valid:*tcpPort*' }
        @{ Case = 'an unknown media mode'; Name = 'Test'; Settings = @{ mediaMode = 'Smb' }; Exception = [System.ArgumentException]; Message = '*mediaMode*' }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids; Name = $Name; Settings = $Settings; Exception = $Exception; Message = $Message } -ScriptBlock {
            param ($Data, $Ids, $Name, $Settings, $Exception, $Message)
            { New-SqlWizardProfile -Context $Data.Admin -LayerId $Ids.Contoso -Name $Name -Settings $Settings -Confirm:$false } | Should -Throw -ExceptionType $Exception -ExpectedMessage $Message
        }
    }

    It 'Refuses an unknown layer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { New-SqlWizardProfile -Context $Data.Admin -LayerId ([guid]::NewGuid().ToString()) -Name 'Dev' -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }

    It 'Refuses an Author of the customer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            { New-SqlWizardProfile -Context $Data.ContosoAuthor -LayerId $Ids.Contoso -Name 'Dev' -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }

    It 'Lets the customer''s Admin role add profiles to its own customer only' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-Admin' -Permission Admin -IdentityGroup 'LAB\Contoso-Admins'
            $contosoAdmin = New-SqlWizardDataContext -UserName 'erin' -Role 'SqlWizard-User', 'Contoso-Admin' -DatabasePath $Data.DatabasePath
            (New-SqlWizardProfile -Context $contosoAdmin -LayerId $Ids.Contoso -Name 'Dev' -Confirm:$false).UpdatedBy | Should -Be 'erin'
            { New-SqlWizardProfile -Context $contosoAdmin -LayerId $Ids.Fabrikam -Name 'Dev2' -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }

    It 'Refuses a deactivated customer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            $null = Set-SqlWizardCustomerState -Context $Data.Admin -Id $Data.FabrikamId -State Deactivated -Confirm:$false
            { New-SqlWizardProfile -Context $Data.Admin -LayerId $Ids.Fabrikam -Name 'Dev' -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }
}
