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
Describe 'New-SqlWizardProfile' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'profile-new.db')
    }

    It 'Adds an environment profile with its settings and the default media mode' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $environment = New-SqlWizardProfile -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Prod' -Settings @{ authenticationMode = 'Windows' } -Confirm:$false
            $environment.PSObject.TypeNames | Should -Contain 'SqlWizard.EnvironmentProfile'
            $environment.Name | Should -Be 'Prod'
            $environment.CustomerId | Should -Be $Data.ContosoId
            $environment.MediaMode | Should -Be 'Copy'
            $environment.Settings['authenticationMode'] | Should -Be 'Windows'
            $environment.UpdatedBy | Should -Be 'admin'
            $environment.Sites | Should -BeNullOrEmpty
        }
    }

    It 'Adds a site profile under an environment profile' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $environment = Get-SqlWizardProfile -Context $Data.Admin -CustomerId $Data.ContosoId | Where-Object -Property Name -EQ 'Prod'
            $site = New-SqlWizardProfile -Context $Data.Admin -EnvironmentProfileId $environment.Id -Name 'Frankfurt' -Settings @{ domain = 'contoso.com' } -Confirm:$false
            $site.PSObject.TypeNames | Should -Contain 'SqlWizard.SiteProfile'
            $site.EnvironmentProfileId | Should -Be $environment.Id
            $site.Settings['domain'] | Should -Be 'contoso.com'
            (Get-SqlWizardProfile -Context $Data.Admin -EnvironmentProfileId $environment.Id).Sites.Name | Should -Be @('Frankfurt')
        }
    }

    It 'Takes the same name for another customer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            (New-SqlWizardProfile -Context $Data.Admin -CustomerId $Data.FabrikamId -Name 'Prod' -MediaMode CredSsp -Confirm:$false).MediaMode | Should -Be 'CredSsp'
        }
    }

    It 'Refuses <Case>' -ForEach @(
        @{ Case = 'a duplicate name in any letter case'; Name = 'PROD'; Settings = @{}; Exception = [System.InvalidOperationException]; Message = '*exists already*' }
        @{ Case = 'a name with a space'; Name = 'Prod West'; Settings = @{}; Exception = [System.ArgumentException]; Message = 'Profile name:*' }
        @{ Case = 'invalid settings'; Name = 'Test'; Settings = @{ tcpPort = 0 }; Exception = [System.ArgumentException]; Message = 'The profile settings are not valid:*tcpPort*' }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Name = $Name; Settings = $Settings; Exception = $Exception; Message = $Message } -ScriptBlock {
            param ($Data, $Name, $Settings, $Exception, $Message)
            { New-SqlWizardProfile -Context $Data.Admin -CustomerId $Data.ContosoId -Name $Name -Settings $Settings -Confirm:$false } | Should -Throw -ExceptionType $Exception -ExpectedMessage $Message
        }
    }

    It 'Refuses an unknown customer or environment profile' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { New-SqlWizardProfile -Context $Data.Admin -CustomerId ([guid]::NewGuid().ToString()) -Name 'Dev' -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
            { New-SqlWizardProfile -Context $Data.Admin -EnvironmentProfileId ([guid]::NewGuid().ToString()) -Name 'Berlin' -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }

    It 'Refuses an Author of the customer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            { New-SqlWizardProfile -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'Dev' -Confirm:$false } | Should -Throw -ExceptionType ([System.UnauthorizedAccessException])
        }
    }

    It 'Lets the customer''s Admin role add profiles to its own customer only' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-Admin' -Permission Admin -IdentityGroup 'LAB\Contoso-Admins'
            $contosoAdmin = New-SqlWizardDataContext -UserName 'erin' -Role 'SqlWizard-User', 'Contoso-Admin' -DatabasePath $Data.DatabasePath
            (New-SqlWizardProfile -Context $contosoAdmin -CustomerId $Data.ContosoId -Name 'Dev' -Confirm:$false).UpdatedBy | Should -Be 'erin'
            { New-SqlWizardProfile -Context $contosoAdmin -CustomerId $Data.FabrikamId -Name 'Dev2' -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }

    It 'Refuses a deactivated customer' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $null = Set-SqlWizardCustomerState -Context $Data.Admin -Id $Data.FabrikamId -State Deactivated -Confirm:$false
            { New-SqlWizardProfile -Context $Data.Admin -CustomerId $Data.FabrikamId -Name 'Dev' -Confirm:$false } | Should -Throw -ExceptionType ([System.Management.Automation.ItemNotFoundException])
        }
    }
}