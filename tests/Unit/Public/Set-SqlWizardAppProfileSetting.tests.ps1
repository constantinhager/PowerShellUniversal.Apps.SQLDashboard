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
Describe 'Set-SqlWizardAppProfileSetting' -Tag 'Unit' -Skip:(-not $IsWindows) {    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    BeforeEach {
        # A fresh database per test, with Contoso's Admin role and its environment profile Prod with the site Frankfurt.
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath "profile-$([guid]::NewGuid()).db")
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        $script:ids = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-Admin' -Permission Admin -IdentityGroup 'LAB\Contoso-Admins'
            $environmentProfile = New-SqlWizardProfile -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Prod' -Settings @{ maxDop = 4 } -Confirm:$false
            $site = New-SqlWizardProfile -Context $Data.Admin -EnvironmentProfileId $environmentProfile.Id -Name 'Frankfurt' -Confirm:$false
            @{ Prod = $environmentProfile.Id; Frankfurt = $site.Id }
        }
    }
    It 'Sets a setting with the type the wizard stores and keeps the others' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        $environmentProfile = Set-SqlWizardAppProfileSetting -Kind Environment -Id $script:ids.Prod -Name 'tcpPort' -Value ' 1500 ' -Confirm:$false

        $environmentProfile.Settings['tcpPort'] | Should -Be 1500
        # A number, not text; read back from JSON it is a 64-bit integer, which the wizard's checks accept too.
        $environmentProfile.Settings['tcpPort'] | Should -BeOfType ([System.ValueType])
        $environmentProfile.Settings['maxDop'] | Should -Be 4
    }

    It 'Removes a setting when the value is empty' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        $environmentProfile = Set-SqlWizardAppProfileSetting -Kind Environment -Id $script:ids.Prod -Name 'maxDop' -Value '' -Confirm:$false

        $environmentProfile.Settings.ContainsKey('maxDop') | Should -BeFalse
    }

    It 'Sets a list in a site profile' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        $null = Set-SqlWizardAppProfileSetting -Kind Site -Id $script:ids.Frankfurt -Name 'sysadminGroups' -Value "LAB\SQL-Admins`nLAB\DBA" -Confirm:$false

        $site = @(Get-SqlWizardAppProfile)[0].Sites[0]
        $site.Settings['sysadminGroups'] | Should -Be @('LAB\SQL-Admins', 'LAB\DBA')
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

        { Set-SqlWizardAppProfileSetting -Kind Environment -Id $script:ids.Prod -Name 'maxDop' -Value '200' -Confirm:$false } | Should -Throw -ExceptionType ([System.ArgumentException])

        @(Get-SqlWizardAppProfile)[0].Settings['maxDop'] | Should -Be 4
    }

    It 'Saves all fields of the editor in one step and keeps what the editor does not show' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')
        $values = @{ maxDop = ''; tcpPort = '1500'; registerSpn = 'Inherit'; openFirewall = 'Yes'; optionalTools = @('(none)'); edition = $null }

        $environmentProfile = Set-SqlWizardAppProfileSetting -Kind Environment -Id $script:ids.Prod -Values $values -Confirm:$false

        $environmentProfile.Settings.ContainsKey('maxDop') | Should -BeFalse
        $environmentProfile.Settings['tcpPort'] | Should -Be 1500
        $environmentProfile.Settings['openFirewall'] | Should -BeTrue
        $environmentProfile.Settings.ContainsKey('registerSpn') | Should -BeFalse
        @($environmentProfile.Settings['optionalTools']).Count | Should -Be 0
        $environmentProfile.Settings.ContainsKey('optionalTools') | Should -BeTrue
    }

    It 'Refuses a setting the layer does not offer and changes nothing' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        { Set-SqlWizardAppProfileSetting -Kind Site -Id $script:ids.Frankfurt -Values @{ maxDop = '2' } -Confirm:$false } | Should -Throw -ExceptionType ([System.ArgumentException]) -ExpectedMessage '*does not offer*'

        @(Get-SqlWizardAppProfile)[0].Sites[0].Settings.Count | Should -Be 0
    }

    It 'Refuses <Case>' -ForEach @(
        @{ Case = 'an unknown site profile'; Kind = 'Site'; Id = [guid]::NewGuid().ToString(); Exception = [System.Management.Automation.ItemNotFoundException] }
        @{ Case = 'an environment profile without an ID'; Kind = 'Environment'; Id = ''; Exception = [System.ArgumentException] }
    ) {
        $User = 'admin'
        $Roles = @('Administrator')

        { Set-SqlWizardAppProfileSetting -Kind $Kind -Id $Id -Name 'maxDop' -Value '2' -Confirm:$false } | Should -Throw -ExceptionType $Exception
    }
}