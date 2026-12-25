BeforeAll {
    $script:moduleName = 'PowerShellUniversal.Apps.SQLDashboard'

    Get-Module -Name $script:moduleName -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module -Name $script:moduleName -Force -ErrorAction Stop

    . (Join-Path -Path $PSScriptRoot -ChildPath '..\SqlWizardTestHelper.ps1')

    # A further version of a definition with a package row, as Generate leaves it.
    function New-TestVersionPackage {
        param ($Data, $DefinitionId, [string]$PackageName)
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $Data; DefinitionId = $DefinitionId; Answers = (New-SqlWizardTestAnswers); Node = (New-SqlWizardTestNode -ComputerName 'SQLN1'); PackageName = $PackageName } -ScriptBlock {
            param ($Data, $DefinitionId, $Answers, $Node, $PackageName)
            $version = if ($DefinitionId) {
                Save-SqlWizardDefinitionVersion -Context $Data.Admin -DefinitionId $DefinitionId -Topology 'Standalone' -SqlVersion '2022' -Answers $Answers -Node @($Node)
            }
            else {
                $definition = New-SqlWizardDefinition -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'SQL-REQ' -Owner 'DBA team'
                Save-SqlWizardDefinitionVersion -Context $Data.Admin -DefinitionId $definition.Id -Topology 'Standalone' -SqlVersion '2022' -Answers $Answers -Node @($Node)
            }
            $package = Add-SqlWizardPackage -Context $Data.Admin -DefinitionVersionId $version.Id -ContentHash ([guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')) -GeneratorVersion '0.0.0' -FilePath "C:\packages\$PackageName"
            @{ Version = $version; PackageId = $package.Id }
        }
    }

    function Get-TestRequestRow {
        param ($Data)
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $Data } -ScriptBlock {
            param ($Data)
            $connection = Open-SqlWizardConnection -DatabasePath $Data.DatabasePath
            try {
                @(Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT r.Id, r.Title, r.Status, r.OwnerTeamId, r.TeamName, r.PackageId, r.DefinitionVersionId, (SELECT COUNT(*) FROM RequestEvent e WHERE e.RequestId = r.Id) AS Events FROM PrerequisiteRequest r ORDER BY r.Title;')
            }
            finally {
                $connection.Dispose()
            }
        }
    }

    function New-TestRequest {
        param ([string]$Title, [string]$Mode = 'Handoff', [string]$Team = 'AD')
        [pscustomobject]@{ Team = $Team; Step = 'GmsaAccount'; Mode = $Mode; Origin = 'Environment: Prod'; Title = $Title; Details = @('OU: OU=SQL gMSAs'); Script = "# $Title" }
    }
}

AfterAll {
    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue
}

# The bundled native SQLite library is the Windows x64 build.
Describe 'Sync-SqlWizardPrerequisiteRequest' -Tag 'Unit' -Skip:(-not $IsWindows) {
    BeforeEach {
        $script:data = Initialize-SqlWizardTestDatabase -DatabasePath (Join-Path -Path $TestDrive -ChildPath "sync-$([guid]::NewGuid()).db")
        $script:teamId = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data } -ScriptBlock {
            param ($Data)
            (New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'AD' -Confirm:$false).Id
        }
        $script:first = New-TestVersionPackage -Data $script:data -PackageName 'SQL-REQ-v1-A.zip'
    }

    It 'Stores each Handoff request as Sent with the events Created and Sent, and skips Verify' {
        $requests = @((New-TestRequest -Title 'Create the gMSA sqlreq$'), (New-TestRequest -Title 'Check it' -Mode 'Verify'))
        $result = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; First = $script:first; Requests = $requests } -ScriptBlock {
            param ($Data, $First, $Requests)
            Sync-SqlWizardPrerequisiteRequest -Context $Data.Admin -DefinitionVersionId $First.Version.Id -PackageId $First.PackageId -Request $Requests
        }

        @($result).Count | Should -Be 1
        $row = Get-TestRequestRow -Data $script:data
        $row.Status | Should -BeExactly 'Sent'
        $row.OwnerTeamId | Should -Be $script:teamId
        $row.TeamName | Should -BeExactly 'AD'
        $row.Events | Should -Be 2
    }

    It 'Changes nothing when the same package is generated again' {
        $requests = @(New-TestRequest -Title 'Create the gMSA sqlreq$')
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; First = $script:first; Requests = $requests } -ScriptBlock {
            param ($Data, $First, $Requests)
            $null = Sync-SqlWizardPrerequisiteRequest -Context $Data.Admin -DefinitionVersionId $First.Version.Id -PackageId $First.PackageId -Request $Requests
            $null = Sync-SqlWizardPrerequisiteRequest -Context $Data.Admin -DefinitionVersionId $First.Version.Id -PackageId $First.PackageId -Request $Requests
        }

        $rows = @(Get-TestRequestRow -Data $script:data)
        $rows.Count | Should -Be 1
        $rows[0].Events | Should -Be 2
    }

    It 'Carries a request to a newer version with its status, cancels an open one the version drops, and keeps a done one' {
        $requests = @((New-TestRequest -Title 'A stays'), (New-TestRequest -Title 'B goes'), (New-TestRequest -Title 'C done'))
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; First = $script:first; Requests = $requests } -ScriptBlock {
            param ($Data, $First, $Requests)
            $null = Sync-SqlWizardPrerequisiteRequest -Context $Data.Admin -DefinitionVersionId $First.Version.Id -PackageId $First.PackageId -Request $Requests
        }
        $before = @(Get-TestRequestRow -Data $script:data)
        $done = $before | Where-Object -Property Title -EQ 'C done'
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $done.Id } -ScriptBlock {
            param ($Data, $Id)
            $null = Complete-SqlWizardPrerequisiteRequest -Context $Data.Admin -Id $Id -Note 'Done.' -Confirm:$false
        }

        $second = New-TestVersionPackage -Data $script:data -DefinitionId $script:first.Version.DefinitionId -PackageName 'SQL-REQ-v2-B.zip'
        $newRequests = @((New-TestRequest -Title 'A stays'), (New-TestRequest -Title 'D new'))
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Second = $second; Requests = $newRequests } -ScriptBlock {
            param ($Data, $Second, $Requests)
            $null = Sync-SqlWizardPrerequisiteRequest -Context $Data.Admin -DefinitionVersionId $Second.Version.Id -PackageId $Second.PackageId -Request $Requests
        }

        $after = @(Get-TestRequestRow -Data $script:data)
        $after.Count | Should -Be 4
        $stays = $after | Where-Object -Property Title -EQ 'A stays'
        $stays.Id | Should -Be ($before | Where-Object -Property Title -EQ 'A stays').Id
        $stays.PackageId | Should -Be $second.PackageId
        $stays.Status | Should -BeExactly 'Sent'
        $stays.Events | Should -Be 3
        ($after | Where-Object -Property Title -EQ 'B goes').Status | Should -BeExactly 'Cancelled'
        ($after | Where-Object -Property Title -EQ 'C done').Status | Should -BeExactly 'Attested'
        ($after | Where-Object -Property Title -EQ 'C done').PackageId | Should -Be $script:first.PackageId
        ($after | Where-Object -Property Title -EQ 'D new').Status | Should -BeExactly 'Sent'

        $events = InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; Id = $stays.Id } -ScriptBlock {
            param ($Data, $Id)
            (Get-SqlWizardPrerequisiteRequest -Context $Data.Admin -Id $Id).Events
        }
        $events[-1].Message | Should -BeLike 'Carried to version 2, package SQL-REQ-v2-B.zip*'
    }

    It 'Leaves a request of a newer version alone when an older version is generated again' {
        $requests = @(New-TestRequest -Title 'A stays')
        $second = New-TestVersionPackage -Data $script:data -DefinitionId $script:first.Version.DefinitionId -PackageName 'SQL-REQ-v2-B.zip'
        InModuleScope -ModuleName $script:moduleName -Parameters @{ Data = $script:data; First = $script:first; Second = $second; Requests = $requests } -ScriptBlock {
            param ($Data, $First, $Second, $Requests)
            $null = Sync-SqlWizardPrerequisiteRequest -Context $Data.Admin -DefinitionVersionId $Second.Version.Id -PackageId $Second.PackageId -Request $Requests
            $null = Sync-SqlWizardPrerequisiteRequest -Context $Data.Admin -DefinitionVersionId $First.Version.Id -PackageId $First.PackageId -Request @()
        }

        $row = Get-TestRequestRow -Data $script:data
        $row.Status | Should -BeExactly 'Sent'
        $row.PackageId | Should -Be $second.PackageId
    }
}
