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
Describe 'Get-SqlWizardAppProfileEditor' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:originalPath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'
    }

    AfterAll {
        if ($script:originalPath) {
            Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:originalPath
        }
    }

    BeforeEach {
        # Baseline tcpPort 1433 and engine account gMSA; Prod sets maxDop and the engine account; Frankfurt sets the domain.
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath "editor-$([guid]::NewGuid()).db")
        Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $script:data.DatabasePath
        $script:ids = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-Admin' -Permission Admin -IdentityGroup 'LAB\Contoso-Admins'
            $null = Set-SqlWizardBaselineProfile -Context $Data.Admin -Settings @{ tcpPort = 1433; engineAccount = @{ type = 'Gmsa'; name = 'LAB\sqlsvc$' } } -Confirm:$false
            $environmentProfile = New-SqlWizardProfile -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Prod' -Settings @{ maxDop = 4; engineAccount = @{ type = 'Gmsa'; name = 'LAB\prodsvc$' } } -Confirm:$false
            $site = New-SqlWizardProfile -Context $Data.Admin -EnvironmentProfileId $environmentProfile.Id -Name 'Frankfurt' -Settings @{ domain = 'fra.lab.local' } -Confirm:$false
            @{ Prod = $environmentProfile.Id; Frankfurt = $site.Id }
        }
    }

    It 'Shows an environment profile with its settings and what it inherits from the baseline' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        $editor = Get-SqlWizardAppProfileEditor -Kind Environment -Id $script:ids.Prod

        $editor.Name | Should -Be 'Prod'
        $editor.Path | Should -Be 'Profiles > Contoso > Prod'
        $editor.CanEdit | Should -BeTrue
        $editor.CustomerId | Should -Be $script:data.ContosoId
        $editor.MediaMode | Should -Be 'Copy'
        $editor.Fields.Count | Should -Be 23
        $editor.SetCount | Should -Be 1
        $maxDop = $editor.Fields | Where-Object -Property Name -EQ 'maxDop'
        $maxDop.IsSet | Should -BeTrue
        $maxDop.Value | Should -Be 4
        $tcpPort = $editor.Fields | Where-Object -Property Name -EQ 'tcpPort'
        $tcpPort.IsSet | Should -BeFalse
        $tcpPort.Inherited | Should -Be '1433'
        $tcpPort.InheritedFrom | Should -Be 'baseline'
    }

    It 'Shows a site profile with what it inherits from its environment before the baseline' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        $editor = Get-SqlWizardAppProfileEditor -Kind Site -Id $script:ids.Frankfurt

        $editor.Path | Should -Be 'Profiles > Contoso > Prod > Frankfurt'
        $editor.MediaMode | Should -BeNullOrEmpty
        @($editor.Fields).Name | Should -Be @('domain', 'mediaPath', 'updatePath', 'engineAccount', 'agentAccount', 'sysadminGroups', 'tlsThumbprint')
        ($editor.Fields | Where-Object -Property Name -EQ 'domain').Value | Should -Be 'fra.lab.local'
        $engine = $editor.Fields | Where-Object -Property Name -EQ 'engineAccount'
        $engine.InheritedFrom | Should -Be 'Prod'
        $engine.Inherited | Should -BeLike '*LAB\prodsvc$*'
    }

    It 'Shows every setting of the baseline, editable by an administrator only' -ForEach @(
        @{ User = 'admin'; Roles = @('Administrator'); CanEdit = $true }
        @{ User = 'erin'; Roles = @('SqlWizard-User', 'Contoso-Admin'); CanEdit = $false }
    ) {
        $editor = Get-SqlWizardAppProfileEditor -Kind Baseline

        $editor.Fields.Count | Should -Be 30
        $editor.SetCount | Should -Be 2
        $editor.CanEdit | Should -Be $CanEdit
        @($editor.Fields | Where-Object -Property Inherited) | Should -BeNullOrEmpty
    }

    It 'Lets <User> see the profile without the right to save' -ForEach @(
        @{ User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author') }
        @{ User = 'bob'; Roles = @('SqlWizard-User', 'Contoso-Reader') }
    ) {
        (Get-SqlWizardAppProfileEditor -Kind Site -Id $script:ids.Frankfurt).CanEdit | Should -BeFalse
    }

    It 'Refuses <Case>' -ForEach @(
        @{ Case = 'a profile of another customer'; User = 'carol'; Roles = @('SqlWizard-User', 'Fabrikam-Author'); Kind = 'Environment'; Key = 'Prod'; Exception = [System.Management.Automation.ItemNotFoundException] }
        @{ Case = 'a site ID as an environment'; User = 'admin'; Roles = @('Administrator'); Kind = 'Environment'; Key = 'Frankfurt'; Exception = [System.Management.Automation.ItemNotFoundException] }
        @{ Case = 'a missing ID'; User = 'admin'; Roles = @('Administrator'); Kind = 'Site'; Key = ''; Exception = [System.ArgumentException] }
    ) {
        $id = if ($Key) { $script:ids[$Key] } else { '' }

        { Get-SqlWizardAppProfileEditor -Kind $Kind -Id $id } | Should -Throw -ExceptionType $Exception
    }
}