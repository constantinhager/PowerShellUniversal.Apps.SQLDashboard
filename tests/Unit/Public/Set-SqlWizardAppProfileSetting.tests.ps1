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
Describe 'Set-SqlWizardAppProfileSetting' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    BeforeEach {
        # A fresh database per test, with Contoso's Admin role, the layer Environment with Prod, and the layer Site with Frankfurt.
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath "profile-$([guid]::NewGuid()).db")
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        $script:ids = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-Admin' -Permission Admin -IdentityGroup 'LAB\Contoso-Admins'
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $site = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Site' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Settings @{ maxDop = 4 } -Confirm:$false
            $frankfurt = New-SqlWizardProfile -Context $Data.Admin -LayerId $site.Id -Name 'Frankfurt' -Confirm:$false
            @{ Environment = $environment.Id; Site = $site.Id; Prod = $prod.Id; Frankfurt = $frankfurt.Id }
        }
    }

    It 'Sets a setting with the type the wizard stores and keeps the others' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        $changed = Set-SqlWizardAppProfileSetting -Kind Profile -Id $script:ids.Prod -Name 'tcpPort' -Value ' 1500 ' -Confirm:$false

        $changed.Settings['tcpPort'] | Should -Be 1500
        # A number, not text; read back from JSON it is a 64-bit integer, which the wizard's checks accept too.
        $changed.Settings['tcpPort'] | Should -BeOfType ([System.ValueType])
        $changed.Settings['maxDop'] | Should -Be 4
    }

    It 'Removes a setting when the value is empty' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        $changed = Set-SqlWizardAppProfileSetting -Kind Profile -Id $script:ids.Prod -Name 'maxDop' -Value '' -Confirm:$false

        $changed.Settings.ContainsKey('maxDop') | Should -BeFalse
    }

    It 'Sets a list and the media mode in any profile' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        $null = Set-SqlWizardAppProfileSetting -Kind Profile -Id $script:ids.Frankfurt -Name 'sysadminGroups' -Value "LAB\SQL-Admins`nLAB\DBA" -Confirm:$false
        $null = Set-SqlWizardAppProfileSetting -Kind Profile -Id $script:ids.Prod -Values @{ mediaMode = 'CredSsp'; engineAccount = @{ type = 'Gmsa'; name = 'LAB\prodsvc$'; secretName = '' } } -Confirm:$false

        $layers = @(Get-SqlWizardAppProfileLayer)
        $layers[1].Profiles[0].Settings['sysadminGroups'] | Should -Be @('LAB\SQL-Admins', 'LAB\DBA')
        $layers[0].Profiles[0].Settings['mediaMode'] | Should -Be 'CredSsp'
        $layers[0].Profiles[0].Settings['engineAccount']['name'] | Should -Be 'LAB\prodsvc$'
    }

    It 'Lets an administrator set a baseline setting' {
        $User = 'admin'
        $Roles = @('Administrator')

        $baseline = Set-SqlWizardAppProfileSetting -Kind Baseline -Name 'installSsms' -Value $true -Confirm:$false

        $baseline.Settings['installSsms'] | Should -BeTrue
    }

    It 'Refuses a value the wizard would refuse and changes nothing' {
        $User = 'admin'
        $Roles = @('Administrator')

        { Set-SqlWizardAppProfileSetting -Kind Profile -Id $script:ids.Prod -Name 'maxDop' -Value '200' -Confirm:$false } | Should -Throw -ExceptionType ([System.ArgumentException])

        @(Get-SqlWizardAppProfileLayer)[0].Profiles[0].Settings['maxDop'] | Should -Be 4
    }

    It 'Saves all fields of the editor in one step' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')
        $values = @{ maxDop = ''; tcpPort = '1500'; registerSpn = 'Inherit'; openFirewall = 'Yes'; optionalTools = @('(none)'); edition = $null }

        $changed = Set-SqlWizardAppProfileSetting -Kind Profile -Id $script:ids.Prod -Values $values -Confirm:$false

        $changed.Settings.ContainsKey('maxDop') | Should -BeFalse
        $changed.Settings['tcpPort'] | Should -Be 1500
        $changed.Settings['openFirewall'] | Should -BeTrue
        $changed.Settings.ContainsKey('registerSpn') | Should -BeFalse
        @($changed.Settings['optionalTools']).Count | Should -Be 0
        $changed.Settings.ContainsKey('optionalTools') | Should -BeTrue
    }

    It 'Saves the rules of the editor with the fields and keeps them when no rules are passed' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        $changed = Set-SqlWizardAppProfileSetting -Kind Profile -Id $script:ids.Prod -Values @{ tcpPort = '1500' } -Policy @(@{ setting = 'tcpPort'; type = 'Lock'; reason = 'Firewall rule' }, @{ setting = 'authenticationMode'; type = 'Forbidden'; values = @('Mixed') }) -Confirm:$false
        $lock = $changed.Policies | Where-Object -FilterScript { $_['type'] -eq 'Lock' }
        $lock['value'] | Should -Be 1500
        $lock['reason'] | Should -Be 'Firewall rule'

        $kept = Set-SqlWizardAppProfileSetting -Kind Profile -Id $script:ids.Prod -Name 'tcpPort' -Value '1600' -Confirm:$false
        @($kept.Policies).Count | Should -Be 2
        ($kept.Policies | Where-Object -FilterScript { $_['type'] -eq 'Lock' })['value'] | Should -Be 1600

        { Set-SqlWizardAppProfileSetting -Kind Profile -Id $script:ids.Prod -Values @{} -Policy @(@{ setting = 'maxDop'; type = 'Range' }) -Confirm:$false } | Should -Throw -ExceptionType ([System.ArgumentException])
        $cleared = Set-SqlWizardAppProfileSetting -Kind Profile -Id $script:ids.Prod -Values @{} -Policy @() -Confirm:$false
        @($cleared.Policies).Count | Should -Be 0
    }

    It 'Refuses a setting no profile offers and changes nothing' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        { Set-SqlWizardAppProfileSetting -Kind Profile -Id $script:ids.Frankfurt -Values @{ colour = 'blue' } -Confirm:$false } | Should -Throw -ExceptionType ([System.ArgumentException]) -ExpectedMessage '*does not offer*'

        @(Get-SqlWizardAppProfileLayer)[1].Profiles[0].Settings.Count | Should -Be 0
    }

    It 'Refuses <Case>' -ForEach @(
        @{ Case = 'an unknown profile'; Id = [guid]::NewGuid().ToString(); Exception = [System.Management.Automation.ItemNotFoundException] }
        @{ Case = 'a profile without an ID'; Id = ''; Exception = [System.ArgumentException] }
    ) {
        $User = 'admin'
        $Roles = @('Administrator')

        { Set-SqlWizardAppProfileSetting -Kind Profile -Id $Id -Name 'maxDop' -Value '2' -Confirm:$false } | Should -Throw -ExceptionType $Exception
    }

    It 'Saves the execution modes of a profile with its fields, and refuses them for the baseline (P43)' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')
        $null = New-SqlWizardAppOwnerTeam -CustomerId $script:data.ContosoId -Name 'AD' -Confirm:$false

        $changed = Set-SqlWizardAppProfileSetting -Kind Profile -Id $script:ids.Prod -Values @{ maxDop = '4' } -ExecutionMode @{ AD = 'Handoff' } -Confirm:$false

        $changed.ExecutionModes['AD'] | Should -Be 'Handoff'
        $changed.Settings['maxDop'] | Should -Be 4
        $User = 'admin'
        $Roles = @('Administrator')
        { Set-SqlWizardAppProfileSetting -Kind Baseline -Values @{} -ExecutionMode @{ AD = 'Handoff' } -Confirm:$false } | Should -Throw -ExpectedMessage 'The baseline has no execution modes*'
    }
}
