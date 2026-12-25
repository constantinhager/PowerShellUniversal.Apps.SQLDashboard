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
Describe 'Get-SqlWizardPrerequisiteRequest' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeAll {
        $script:data = Initialize-SqlWizardTestRequestData -DatabasePath (Join-Path -Path $TestDrive -ChildPath 'requests.db')
    }

    It 'Shows <Name> the requests <Expected>' -ForEach @(
        @{ Name = 'a Contoso reader'; Caller = 'ContosoReader'; Expected = @('Create the gMSA sqlreq$', 'Old request', 'Register the SPNs on sqlreq$', 'Reserve the IP address') }
        @{ Name = 'an AD team member'; Caller = 'AdMember'; Expected = @('Create the gMSA sqlreq$', 'Old request', 'Register the SPNs on sqlreq$') }
        @{ Name = 'a Network team member'; Caller = 'NetworkMember'; Expected = @('Reserve the IP address') }
        @{ Name = 'a Fabrikam author'; Caller = 'FabrikamAuthor'; Expected = @() }
        @{ Name = 'a user without a role'; Caller = 'NoCustomer'; Expected = @() }
    ) {
        $titles = InModuleScope -ModuleName $script:moduleName -Parameters @{ Context = $script:data.$Caller } -ScriptBlock {
            param ($Context)
            @(Get-SqlWizardPrerequisiteRequest -Context $Context).Title
        }
        @($titles | Sort-Object) | Should -Be $Expected
    }

    It 'Filters by status' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            @(Get-SqlWizardPrerequisiteRequest -Context $Data.Admin -CustomerId $Data.ContosoId -Status Open).Count | Should -Be 3
            @(Get-SqlWizardPrerequisiteRequest -Context $Data.Admin -CustomerId $Data.ContosoId -Status Done).Title | Should -Be @('Old request')
            @(Get-SqlWizardPrerequisiteRequest -Context $Data.Admin -CustomerId $Data.ContosoId -Status Cancelled).Count | Should -Be 0
            @(Get-SqlWizardPrerequisiteRequest -Context $Data.Admin -CustomerId $Data.FabrikamId).Count | Should -Be 0
            @(Get-SqlWizardPrerequisiteRequest -Context $Data.Admin -DefinitionId $Data.Version.DefinitionId).Count | Should -Be 4
            @(Get-SqlWizardPrerequisiteRequest -Context $Data.Admin -DefinitionId ([guid]::NewGuid().ToString())).Count | Should -Be 0
        }
    }

    It 'Lets the team, the customer''s Admin, and an Administrator mark an open request done, not a reader' {
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            $id = $Data.RequestIds.GmsaRequest
            (Get-SqlWizardPrerequisiteRequest -Context $Data.AdMember -Id $id).CanMarkDone | Should -BeTrue
            (Get-SqlWizardPrerequisiteRequest -Context $Data.ContosoAdmin -Id $id).CanMarkDone | Should -BeTrue
            (Get-SqlWizardPrerequisiteRequest -Context $Data.Admin -Id $id).CanMarkDone | Should -BeTrue
            (Get-SqlWizardPrerequisiteRequest -Context $Data.ContosoReader -Id $id).CanMarkDone | Should -BeFalse
            (Get-SqlWizardPrerequisiteRequest -Context $Data.ContosoAuthor -Id $id).CanMarkDone | Should -BeFalse
            (Get-SqlWizardPrerequisiteRequest -Context $Data.AdMember -Id $Data.RequestIds.DoneRequest).CanMarkDone | Should -BeFalse
        }
    }

    It 'Returns the definition, the package, and the details of a request' {
        $request = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            Get-SqlWizardPrerequisiteRequest -Context $Data.AdMember -Id $Data.RequestIds.GmsaRequest
        }
        $request.DefinitionName | Should -BeExactly 'SQL-REQ'
        $request.Version | Should -Be 1
        $request.PackageName | Should -BeExactly 'none.zip'
        $request.TeamName | Should -BeExactly 'AD'
        $request.Details | Should -Be @('OU: OU=SQL gMSAs')
        $request.Open | Should -BeTrue
    }
}
