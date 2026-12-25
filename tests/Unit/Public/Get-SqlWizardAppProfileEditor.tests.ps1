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
            $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
            $site = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Site' -Confirm:$false
            $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Settings @{ maxDop = 4; engineAccount = @{ type = 'Gmsa'; name = 'LAB\prodsvc$' } } -Confirm:$false
            $frankfurt = New-SqlWizardProfile -Context $Data.Admin -LayerId $site.Id -Name 'Frankfurt' -Settings @{ domain = 'fra.lab.local' } -Confirm:$false
            @{ Prod = $prod.Id; Frankfurt = $frankfurt.Id }
        }
    }

    It 'Shows a profile with every setting and the value of the baseline' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        $editor = Get-SqlWizardAppProfileEditor -Kind Profile -Id $script:ids.Prod

        $editor.Name | Should -Be 'Prod'
        $editor.LayerName | Should -Be 'Environment'
        $editor.Path | Should -Be 'Profiles > Contoso > Environment > Prod'
        $editor.CanEdit | Should -BeTrue
        $editor.CustomerId | Should -Be $script:data.ContosoId
        $editor.Fields.Count | Should -Be 33
        $editor.SetCount | Should -Be 2
        $maxDop = $editor.Fields | Where-Object -Property Name -EQ 'maxDop'
        $maxDop.IsSet | Should -BeTrue
        $maxDop.Value | Should -Be 4
        $tcpPort = $editor.Fields | Where-Object -Property Name -EQ 'tcpPort'
        $tcpPort.IsSet | Should -BeFalse
        $tcpPort.Inherited | Should -Be '1433'
        $tcpPort.PolicyTypes | Should -Be @('Lock', 'Range', 'Required')
        $memory = $editor.Fields | Where-Object -Property Name -EQ 'memoryLeftMB'
        $memory.Kind | Should -Be 'Computed'
        $memory.Step | Should -Be 8
        $tcpPort.InheritedFrom | Should -Be 'baseline'
    }

    It 'Shows the baseline, not another layer, as what a profile inherits' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')

        $editor = Get-SqlWizardAppProfileEditor -Kind Profile -Id $script:ids.Frankfurt

        $editor.Path | Should -Be 'Profiles > Contoso > Site > Frankfurt'
        ($editor.Fields | Where-Object -Property Name -EQ 'domain').Value | Should -Be 'fra.lab.local'
        $engine = $editor.Fields | Where-Object -Property Name -EQ 'engineAccount'
        $engine.InheritedFrom | Should -Be 'baseline'
        $engine.Inherited | Should -BeLike '*LAB\sqlsvc$*'
        ($editor.Fields | Where-Object -Property Name -EQ 'mediaMode').IsSet | Should -BeFalse
    }

    It 'Shows every setting of the baseline, editable by an administrator only' -ForEach @(
        @{ User = 'admin'; Roles = @('Administrator'); CanEdit = $true }
        @{ User = 'erin'; Roles = @('SqlWizard-User', 'Contoso-Admin'); CanEdit = $false }
    ) {
        $editor = Get-SqlWizardAppProfileEditor -Kind Baseline

        $editor.Fields.Count | Should -Be 33
        $editor.SetCount | Should -Be 2
        $editor.CanEdit | Should -Be $CanEdit
        @($editor.Fields | Where-Object -Property Inherited) | Should -BeNullOrEmpty
    }

    It 'Lets <User> see the profile without the right to save' -ForEach @(
        @{ User = 'alice'; Roles = @('SqlWizard-User', 'Contoso-Author') }
        @{ User = 'bob'; Roles = @('SqlWizard-User', 'Contoso-Reader') }
    ) {
        (Get-SqlWizardAppProfileEditor -Kind Profile -Id $script:ids.Frankfurt).CanEdit | Should -BeFalse
    }

    It 'Refuses <Case>' -ForEach @(
        @{ Case = 'a profile of another customer'; User = 'carol'; Roles = @('SqlWizard-User', 'Fabrikam-Author'); Key = 'Prod'; Exception = [System.Management.Automation.ItemNotFoundException] }
        @{ Case = 'an unknown ID'; User = 'admin'; Roles = @('Administrator'); Key = 'Unknown'; Exception = [System.Management.Automation.ItemNotFoundException] }
        @{ Case = 'a missing ID'; User = 'admin'; Roles = @('Administrator'); Key = ''; Exception = [System.ArgumentException] }
    ) {
        $id = if ($Key -eq 'Unknown') { [guid]::NewGuid().ToString() } elseif ($Key) { $script:ids[$Key] } else { '' }

        { Get-SqlWizardAppProfileEditor -Kind Profile -Id $id } | Should -Throw -ExceptionType $Exception
    }

    It 'Lists the customer''s owner teams and the modes the profile sets, and none for the baseline' {
        $User = 'erin'
        $Roles = @('SqlWizard-User', 'Contoso-Admin')
        $null = New-SqlWizardAppOwnerTeam -CustomerId $script:data.ContosoId -Name 'Network' -Confirm:$false
        $null = New-SqlWizardAppOwnerTeam -CustomerId $script:data.ContosoId -Name 'AD' -Confirm:$false
        $null = Set-SqlWizardAppProfileSetting -Kind Profile -Id $script:ids.Prod -Values @{} -ExecutionMode @{ AD = 'Verify' } -Confirm:$false

        $editor = Get-SqlWizardAppProfileEditor -Kind Profile -Id $script:ids.Prod

        $editor.OwnerTeams | Should -Be @('AD', 'Network')
        $editor.ExecutionModes['AD'] | Should -Be 'Verify'
        $User = 'admin'
        $Roles = @('Administrator')
        (Get-SqlWizardAppProfileEditor -Kind Baseline).OwnerTeams | Should -BeNullOrEmpty
    }
}
