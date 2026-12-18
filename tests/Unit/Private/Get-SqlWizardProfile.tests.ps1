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
Describe 'Get-SqlWizardProfile' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'profile-get.db')
        $script:ids = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $prod = New-SqlWizardProfile -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Prod' -Settings @{ maxDop = 8 } -Confirm:$false
            $site = New-SqlWizardProfile -Context $Data.Admin -EnvironmentProfileId $prod.Id -Name 'Frankfurt' -Confirm:$false
            $null = New-SqlWizardProfile -Context $Data.Admin -EnvironmentProfileId $prod.Id -Name 'Berlin' -Confirm:$false
            $null = New-SqlWizardProfile -Context $Data.Admin -CustomerId $Data.FabrikamId -Name 'Dev' -Confirm:$false
            $null = New-SqlWizardDefinition -Context $Data.ContosoAuthor -CustomerId $Data.ContosoId -Name 'OnSite' -Owner 'DBA team' -SiteProfileId $site.Id -Confirm:$false
            @{ Prod = $prod.Id; Site = $site.Id }
        }
    }

    It 'Returns the profiles of the caller''s customer only, to <User>' -ForEach @(
        @{ User = 'ContosoAuthor' }
        @{ User = 'ContosoReader' }
    ) {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; User = $User } -ScriptBlock {
            param ($Data, $User)
            $profiles = @(Get-SqlWizardProfile -Context $Data.$User)
            $profiles.Name | Should -Be @('Prod')
            $profiles[0].CustomerName | Should -Be 'Contoso'
            $profiles[0].Settings['maxDop'] | Should -Be 8
            $profiles[0].Sites.Name | Should -Be @('Berlin', 'Frankfurt')
        }
    }

    It 'Counts the definitions that use a site and its environment' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $prod = Get-SqlWizardProfile -Context $Data.ContosoAuthor
            ($prod.Sites | Where-Object -Property Name -EQ 'Frankfurt').DefinitionCount | Should -Be 1
            ($prod.Sites | Where-Object -Property Name -EQ 'Berlin').DefinitionCount | Should -Be 0
            $prod.DefinitionCount | Should -Be 1
        }
    }

    It 'Returns every customer''s profiles to an Administrator, filtered by customer on request' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            @(Get-SqlWizardProfile -Context $Data.Admin).CustomerName | Should -Be @('Contoso', 'Fabrikam')
            @(Get-SqlWizardProfile -Context $Data.Admin -CustomerId $Data.FabrikamId).Name | Should -Be @('Dev')
        }
    }

    It 'Returns nothing of another customer, also when asked by id' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Ids = $script:ids } -ScriptBlock {
            param ($Data, $Ids)
            Get-SqlWizardProfile -Context $Data.FabrikamAuthor -EnvironmentProfileId $Ids.Prod | Should -BeNullOrEmpty
            Get-SqlWizardProfile -Context $Data.NoCustomer | Should -BeNullOrEmpty
        }
    }
}