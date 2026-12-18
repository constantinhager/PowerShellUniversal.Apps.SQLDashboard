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
Describe 'Set-SqlWizardProfile' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'profile-set.db')
        $script:ids = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $prod = New-SqlWizardProfile -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Prod' -Settings @{ maxDop = 8 } -Confirm:$false
            $dev = New-SqlWizardProfile -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Dev' -Confirm:$false
            $site = New-SqlWizardProfile -Context $Data.Admin -EnvironmentProfileId $prod.Id -Name 'Frankfurt' -Settings @{ domain = 'contoso.com' } -Confirm:$false
            @{ Prod = $prod.Id; Dev = $dev.Id; Site = $site.Id }
        }
    }

    It 'Renames an environment profile and keeps its settings' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            $environment = Set-SqlWizardProfile -Context $Data.Admin -Kind Environment -Id $Ids.Prod -Name 'Production' -Confirm:$false
            $environment.Name | Should -Be 'Production'
            $environment.Settings['maxDop'] | Should -Be 8
        }
    }

    It 'Replaces the settings and the media mode of an environment profile' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            $environment = Set-SqlWizardProfile -Context $Data.Admin -Kind Environment -Id $Ids.Prod -Settings @{ authenticationMode = 'Windows' } -MediaMode CredSsp -Confirm:$false
            $environment.Settings.Keys | Should -Be @('authenticationMode')
            $environment.MediaMode | Should -Be 'CredSsp'
            $environment.Name | Should -Be 'Production'
        }
    }

    It 'Changes a site profile, which the next merge of a definition on that site reads' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            $site = Set-SqlWizardProfile -Context $Data.Admin -Kind Site -Id $Ids.Site -Settings @{ domain = 'eu.contoso.com' } -Confirm:$false
            $site.Settings['domain'] | Should -Be 'eu.contoso.com'

            $definition = New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'OnSite' -Owner 'DBA team' -SiteProfileId $Ids.Site -Confirm:$false
            $layers = Get-SqlWizardProfileLayer -Context $Data.ContosoAuthor -DefinitionId $definition.Id
            $layers.Site['domain'] | Should -Be 'eu.contoso.com'
            $layers.Environment['authenticationMode'] | Should -Be 'Windows'
            $layers.MediaMode | Should -Be 'CredSsp'
        }
    }

    It 'Refuses <Case>' -ForEach @(
        @{ Case = 'the name of another profile of the customer'; Kind = 'Environment'; Key = 'Dev'; Change = @{ Name = 'PRODUCTION' }; Exception = [System.InvalidOperationException] }
        @{ Case = 'a media mode on a site profile'; Kind = 'Site'; Key = 'Site'; Change = @{ MediaMode = 'Copy' }; Exception = [System.ArgumentException] }
        @{ Case = 'invalid settings'; Kind = 'Site'; Key = 'Site'; Change = @{ Settings = @{ domain = 'not a domain' } }; Exception = [System.ArgumentException] }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids; Kind = $Kind; Key = $Key; Change = $Change; Exception = $Exception } -ScriptBlock {
            param ($Data, $Ids, $Kind, $Key, $Change, $Exception)
            { Set-SqlWizardProfile -Context $Data.Admin -Kind $Kind -Id $Ids[$Key] @Change -Confirm:$false } | Should -Throw -ExceptionType $Exception
        }
    }

    It 'Refuses an unknown profile and a profile of the wrong kind' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            { Set-SqlWizardProfile -Context $Data.Admin -Kind Environment -Id ([guid]::NewGuid().ToString()) -Name 'X' -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
            { Set-SqlWizardProfile -Context $Data.Admin -Kind Environment -Id $Ids.Site -Name 'X' -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }

    It 'Lets the customer''s Admin role rename its own profile' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-Admin' -Permission Admin -IdentityGroup 'LAB\Contoso-Admins'
            $contosoAdmin = New-SqlWizardDataContext -UserName 'erin' -Role 'SqlWizard-User', 'Contoso-Admin' -DatabasePath $Data.DatabasePath
            $environment = Set-SqlWizardProfile -Context $contosoAdmin -Kind Environment -Id $Ids.Dev -Name 'Development' -Confirm:$false
            $environment.Name | Should -Be 'Development'
            $environment.UpdatedBy | Should -Be 'erin'
        }
    }

    It 'Refuses an Author of the customer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            { Set-SqlWizardProfile -Context $Data.ContosoAuthor -Kind Environment -Id $Ids.Dev -Name 'Develop' -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }
}