BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

Describe 'Set-SqlWizardProfile' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'profile-set.db')
        $script:ids = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $site = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Site' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Settings @{ maxDop = 8 } -Confirm:$false
            $dev = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Dev' -Confirm:$false
            $frankfurt = New-SqlWizardProfile -Context $Data.Admin -LayerId $site.Id -Name 'Frankfurt' -Settings @{ domain = 'contoso.com' } -Confirm:$false
            @{ Prod = $prod.Id; Dev = $dev.Id; Site = $frankfurt.Id }
        }
    }

    It 'Renames a profile and keeps its settings' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            $changed = Set-SqlWizardProfile -Context $Data.Admin -Id $Ids.Prod -Name 'Production' -Confirm:$false
            $changed.Name | Should -Be 'Production'
            $changed.Settings['maxDop'] | Should -Be 8
        }
    }

    It 'Replaces the settings of a profile as a whole' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            $changed = Set-SqlWizardProfile -Context $Data.Admin -Id $Ids.Prod -Settings @{ authenticationMode = 'Windows'; mediaMode = 'CredSsp' } -Confirm:$false
            @($changed.Settings.Keys | Sort-Object) | Should -Be @('authenticationMode', 'mediaMode')
            $changed.Name | Should -Be 'Production'
        }
    }

    It 'Changes a profile, which the next merge of a definition that chose it reads' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            $null = Set-SqlWizardProfile -Context $Data.Admin -Id $Ids.Site -Settings @{ domain = 'eu.contoso.com' } -Confirm:$false
            $definition = New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'OnSite' -Owner 'DBA team' -ProfileId $Ids.Prod, $Ids.Site -Confirm:$false
            $layers = Get-SqlWizardDefinitionLayer -Context $Data.ContosoAuthor -DefinitionId $definition.Id
            $layers.Profiles.Origin | Should -Be @('Environment Production', 'Site Frankfurt')
            $layers.Profiles[1].Settings['domain'] | Should -Be 'eu.contoso.com'
            $layers.Profiles[0].Settings['mediaMode'] | Should -Be 'CredSsp'
        }
    }

    It 'Refuses <Case>' -ForEach @(
        @{ Case = 'the name of another profile of the layer'; Key = 'Dev'; Change = @{ Name = 'PRODUCTION' }; Exception = [System.InvalidOperationException] }
        @{ Case = 'invalid settings'; Key = 'Site'; Change = @{ Settings = @{ domain = 'not a domain' } }; Exception = [System.ArgumentException] }
        @{ Case = 'an unknown setting'; Key = 'Site'; Change = @{ Settings = @{ colour = 'blue' } }; Exception = [System.ArgumentException] }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids; Key = $Key; Change = $Change; Exception = $Exception } -ScriptBlock {
            param ($Data, $Ids, $Key, $Change, $Exception)
            { Set-SqlWizardProfile -Context $Data.Admin -Id $Ids[$Key] @Change -Confirm:$false } | Should -Throw -ExceptionType $Exception
        }
    }

    It 'Refuses an unknown profile' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { Set-SqlWizardProfile -Context $Data.Admin -Id ([guid]::NewGuid().ToString()) -Name 'X' -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }

    It 'Lets the customer''s Admin role rename its own profile' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-Admin' -Permission Admin -IdentityGroup 'LAB\Contoso-Admins'
            $contosoAdmin = New-SqlWizardDataContext -UserName 'erin' -Role 'SqlWizard-User', 'Contoso-Admin' -DatabasePath $Data.DatabasePath
            $changed = Set-SqlWizardProfile -Context $contosoAdmin -Id $Ids.Dev -Name 'Development' -Confirm:$false
            $changed.Name | Should -Be 'Development'
            $changed.UpdatedBy | Should -Be 'erin'
        }
    }

    It 'Refuses an Author of the customer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            { Set-SqlWizardProfile -Context $Data.ContosoAuthor -Id $Ids.Dev -Name 'Develop' -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }
}
