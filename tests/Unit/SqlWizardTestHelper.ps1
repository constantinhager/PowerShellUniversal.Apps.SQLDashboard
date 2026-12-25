# Shared setup for the data access tests. Dot-source it in BeforeAll after
# importing the module.

function Initialize-SqlWizardTestDatabase {
    <#
        Creates a migrated database with the customers Contoso and Fabrikam and
        returns caller contexts: Admin (PSU Administrator), ContosoAuthor,
        ContosoReader, FabrikamAuthor, and NoCustomer (no customer role).
    #>
    param (
        [Parameter(Mandatory)]
        [string]
        $DatabasePath
    )

    InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ DatabasePath = $DatabasePath } -ScriptBlock {
        param ($DatabasePath)

        $null = Update-SqlWizardDatabase -DatabasePath $DatabasePath
        $admin = New-SqlWizardDataContext -UserName 'admin' -Role 'Administrator' -DatabasePath $DatabasePath
        $contoso = New-SqlWizardCustomer -Context $admin -Name 'Contoso'
        $fabrikam = New-SqlWizardCustomer -Context $admin -Name 'Fabrikam'

        $null = Add-SqlWizardCustomerRole -Context $admin -CustomerId $contoso.Id -RoleName 'Contoso-Author' -Permission Author -IdentityGroup 'LAB\Contoso-Authors'
        $null = Add-SqlWizardCustomerRole -Context $admin -CustomerId $contoso.Id -RoleName 'Contoso-Reader' -Permission Read -IdentityGroup 'LAB\Contoso-Readers'
        $null = Add-SqlWizardCustomerRole -Context $admin -CustomerId $fabrikam.Id -RoleName 'Fabrikam-Author' -Permission Author -IdentityGroup 'LAB\Fabrikam-Authors'

        [pscustomobject]@{
            DatabasePath   = $DatabasePath
            ContosoId      = $contoso.Id
            FabrikamId     = $fabrikam.Id
            Admin          = $admin
            ContosoAuthor  = New-SqlWizardDataContext -UserName 'alice' -Role 'SqlWizard-User', 'Contoso-Author' -DatabasePath $DatabasePath
            ContosoReader  = New-SqlWizardDataContext -UserName 'bob' -Role 'SqlWizard-User', 'Contoso-Reader' -DatabasePath $DatabasePath
            FabrikamAuthor = New-SqlWizardDataContext -UserName 'carol' -Role 'SqlWizard-User', 'Fabrikam-Author' -DatabasePath $DatabasePath
            NoCustomer     = New-SqlWizardDataContext -UserName 'dave' -Role 'SqlWizard-User' -DatabasePath $DatabasePath
        }
    }
}

function New-SqlWizardTestAnswers {
    <#
        Returns a complete, valid set of standalone answers with every path on
        drive S, matching the volumes of New-SqlWizardTestNode.
    #>
    @{
        domain             = 'contoso.com'
        edition            = 'Developer'
        mediaPath          = '\\fileserver\media\SQL2022'
        features           = @('Engine')
        instanceName       = 'MSSQLSERVER'
        collation          = 'Latin1_General_CI_AS'
        engineAccount      = @{ type = 'Gmsa'; name = 'CONTOSO\sqldev01$' }
        agentAccount       = @{ type = 'Gmsa'; name = 'CONTOSO\sqldev01$' }
        authenticationMode = 'Windows'
        sysadminGroups     = @('CONTOSO\SQL-Admins')
        dataPath           = 'S:\MSSQL\Data'
        logPath            = 'S:\MSSQL\Log'
        tempDbPath         = 'S:\MSSQL\TempDB'
        backupPath         = 'S:\MSSQL\Backup'
        tcpPort            = 1433
        openFirewall       = $true
    }
}

function New-SqlWizardTestNode {
    <#
        Returns a valid node with 32 GB, 8 cores, and one 40 GB volume S.
    #>
    param (
        [Parameter(Mandatory)]
        [string]
        $ComputerName
    )

    @{ ComputerName = $ComputerName; MemoryGB = 32; LogicalCores = 8; Volumes = @(@{ Letter = 'S'; SizeGB = 40 }) }
}

function New-SqlWizardTestDefinitionVersion {
    <#
        Creates an install definition with one saved standalone version for the
        context's customer and returns the version.
    #>
    param (
        [Parameter(Mandatory)]
        [object]
        $Context,

        [Parameter(Mandatory)]
        [string]
        $CustomerId,

        [Parameter(Mandatory)]
        [string]
        $Name,

        [Parameter()]
        [hashtable]
        $AnswerOverride = @{},

        [Parameter()]
        [object[]]
        $CustomStep = @()
    )

    $answers = New-SqlWizardTestAnswers
    foreach ($key in $AnswerOverride.Keys) {
        $answers[$key] = $AnswerOverride[$key]
    }
    $node = New-SqlWizardTestNode -ComputerName "$Name-N1"

    InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Context = $Context; CustomerId = $CustomerId; Name = $Name; Answers = $answers; Node = $node; CustomStep = $CustomStep } -ScriptBlock {
        param ($Context, $CustomerId, $Name, $Answers, $Node, $CustomStep)

        $definition = New-SqlWizardDefinition -Context $Context -CustomerId $CustomerId -Name $Name -Owner 'DBA team'
        $saveParameters = @{
            Context      = $Context
            DefinitionId = $definition.Id
            Topology     = 'Standalone'
            SqlVersion   = '2022'
            Answers      = $Answers
            Node         = @($Node)
        }
        if (@($CustomStep).Count -gt 0) {
            $saveParameters['CustomStep'] = @($CustomStep)
        }
        Save-SqlWizardDefinitionVersion @saveParameters
    }
}

function Get-SqlWizardTestRowCount {
    <#
        Returns the number of rows of a table, read directly from the database.
    #>
    param (
        [Parameter(Mandatory)]
        [string]
        $DatabasePath,

        [Parameter(Mandatory)]
        [ValidateSet('Customer', 'CustomerRole', 'InstallDefinition', 'DefinitionDraft', 'DefinitionVersion', 'Node', 'Package', 'SqlVersion', 'BaselineProfile', 'SchemaVersion', 'SoftwareRequirement', 'ProfileLayer', 'Profile', 'DefinitionProfile', 'StepSource', 'StepModuleVersion', 'StepVersion', 'CustomerStep', 'StepSelection', 'OwnerTeam', 'PrerequisiteRequest', 'RequestEvent')]
        [string]
        $Table
    )

    InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ DatabasePath = $DatabasePath; Table = $Table } -ScriptBlock {
        param ($DatabasePath, $Table)

        $connection = Open-SqlWizardConnection -DatabasePath $DatabasePath
        try {
            # The table name comes from the ValidateSet above, never from input.
            [int](Invoke-SqlWizardQuery -Connection $connection -As Scalar -CommandText "SELECT COUNT(*) FROM $Table;")
        }
        finally {
            $connection.Dispose()
        }
    }
}

function New-SqlWizardTestRequest {
    <#
        Stores a prerequisite request with the given status for an owner team,
        on a new definition version with a package row, straight in the
        database, and returns its ID. Slice 2 of WP15 creates them on Generate.
    #>
    param (
        [Parameter(Mandatory)]
        [object]
        $Context,

        [Parameter(Mandatory)]
        [string]
        $CustomerId,

        [Parameter(Mandatory)]
        [string]
        $OwnerTeamId,

        [Parameter()]
        [string]
        $Status = 'Sent'
    )

    $version = New-SqlWizardTestDefinitionVersion -Context $Context -CustomerId $CustomerId -Name "Req-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
    InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Context = $Context; Version = $version; OwnerTeamId = $OwnerTeamId; Status = $Status } -ScriptBlock {
        param ($Context, $Version, $OwnerTeamId, $Status)

        $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
        try {
            $now = [datetime]::UtcNow.ToString('o')
            $packageId = [guid]::NewGuid().ToString()
            $requestId = [guid]::NewGuid().ToString()
            $teamName = [string](Invoke-SqlWizardQuery -Connection $connection -As Scalar -Parameter @{ Id = $OwnerTeamId } -CommandText 'SELECT Name FROM OwnerTeam WHERE Id = $Id;')
            $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ Id = $packageId; VersionId = $Version.Id; Now = $now } -CommandText "INSERT INTO Package (Id, DefinitionVersionId, ContentHash, GeneratorVersion, FilePath, CreatedAt, CreatedBy) VALUES (`$Id, `$VersionId, 'HASH', '0.0.0', 'none.zip', `$Now, 'test');"
            $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ Id = $requestId; DefinitionId = $Version.DefinitionId; VersionId = $Version.Id; PackageId = $packageId; TeamId = $OwnerTeamId; TeamName = $teamName; Status = $Status; Now = $now } -CommandText "INSERT INTO PrerequisiteRequest (Id, DefinitionId, DefinitionVersionId, PackageId, OwnerTeamId, TeamName, StepName, Status, RequestKey, Title, Objects, Markdown, Script, CreatedAt, UpdatedAt) VALUES (`$Id, `$DefinitionId, `$VersionId, `$PackageId, `$TeamId, `$TeamName, 'GmsaAccount', `$Status, 'key', 'Create the gMSA', '{}', '', '', `$Now, `$Now);"
            $requestId
        }
        finally {
            $connection.Dispose()
        }
    }
}

function New-SqlWizardTestStepModule {
    <#
        Writes a step module to <Root>\<ModuleName>\<Version> with one valid
        step per name, and returns that folder. Manifest overrides and a
        Script replace the parts of one step, so a test can break one rule.
    #>
    param (
        [Parameter(Mandatory)]
        [string]
        $Root,

        [Parameter()]
        [string]
        $ModuleName = 'SqlInstallSteps.Test',

        [Parameter()]
        [string]
        $Version = '1.0.0',

        [Parameter()]
        [string[]]
        $StepName = @('First'),

        [Parameter()]
        [hashtable]
        $ManifestOverride = @{},

        [Parameter()]
        [hashtable]
        $Script = @{}
    )

    $folder = Join-Path -Path $Root -ChildPath "$ModuleName\$Version"
    $null = New-Item -Path $folder -ItemType Directory -Force
    Set-Content -LiteralPath (Join-Path -Path $folder -ChildPath "$ModuleName.psd1") -Value "@{ ModuleVersion = '$Version'; GUID = '$([guid]::NewGuid())'; Author = 'Test'; Description = 'Test steps'; FunctionsToExport = @() }"
    foreach ($name in $StepName) {
        $stepFolder = Join-Path -Path $folder -ChildPath "Steps\$name"
        $null = New-Item -Path $stepFolder -ItemType Directory -Force
        $manifest = [ordered]@{
            Name            = "'$name'"
            Version         = "'1.0.0'"
            Owner           = "'Test'"
            OwnerTeam       = "'SQL'"
            Description     = "'Test step $name.'"
            Phase           = "'PostInstall'"
            Order           = '500'
            Scope           = "'EveryNode'"
            Topologies      = "@('Standalone')"
            Parameters      = "@(@{ Name = 'Text'; Type = 'string'; Required = `$false })"
            DependsOn       = '@()'
            RequiresReboot  = '$false'
            Idempotent      = '$true'
            ExecutionModes  = "@('Execute', 'Handoff')"
            RequestTemplate = "'Please do $name.'"
        }
        if ($ManifestOverride.ContainsKey($name)) {
            foreach ($key in $ManifestOverride[$name].Keys) {
                if ($null -eq $ManifestOverride[$name][$key]) { $manifest.Remove($key) } else { $manifest[$key] = $ManifestOverride[$name][$key] }
            }
        }
        $lines = foreach ($key in $manifest.Keys) { "    $key = $($manifest[$key])" }
        Set-Content -LiteralPath (Join-Path -Path $stepFolder -ChildPath 'step.psd1') -Value (@('@{') + $lines + '}')
        $code = if ($Script.ContainsKey($name)) { $Script[$name] } else {
            @"
function Test-SqlStep$name {
    [CmdletBinding()]
    [OutputType([bool])]
    param ([Parameter(Mandatory)][object]`$Context)
    [bool]`$Context.Done
}

function Set-SqlStep$name {
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param ([Parameter(Mandatory)][object]`$Context)
    if (`$PSCmdlet.ShouldProcess(`$Context.ComputerName, 'Do $name')) { @{ Status = 'Succeeded' } }
}
"@
        }
        Set-Content -LiteralPath (Join-Path -Path $stepFolder -ChildPath "$name.ps1") -Value $code
    }
    $folder
}
function Initialize-SqlWizardTestStepChoice {
    <#
        Fills the step library of a test database for step 9: the sample
        module (MarkerFile, off), SqlInstallSteps.Test 1.0.0 with First
        (Standalone, optional Text) and Second (FCI only), and 1.1.0 with
        First 1.1.0 (adds the required int Count). First 1.0.0, First 1.1.0,
        and Second are enabled for Contoso. Returns the step version IDs.
    #>
    param (
        [Parameter(Mandatory)]
        [object]
        $Data,

        [Parameter(Mandatory)]
        [string]
        $Root
    )

    $modules = Join-Path -Path $Root -ChildPath 'modules'
    $null = New-SqlWizardTestStepModule -Root $modules -Version '1.0.0' -StepName 'First', 'Second' -ManifestOverride @{ Second = @{ Topologies = "@('FCI')" } }
    $null = New-SqlWizardTestStepModule -Root $modules -Version '1.1.0' -StepName 'First' -ManifestOverride @{ First = @{ Version = "'1.1.0'"; Parameters = "@(@{ Name = 'Text'; Type = 'string'; Required = `$false }, @{ Name = 'Count'; Type = 'int'; Required = `$true; Label = 'How many' })" } }
    InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Data = $Data; Root = $Root; Modules = $modules } -ScriptBlock {
        param ($Data, $Root, $Modules)
        $cache = Join-Path -Path $Root -ChildPath 'cache'
        $null = Initialize-SqlWizardStepLibrary -DatabasePath $Data.DatabasePath -CachePath $cache -Confirm:$false
        $sourceId = (Add-SqlWizardStepSource -Context $Data.Admin -Name 'Folder' -Kind Folder -Location $Modules -Confirm:$false).Id
        foreach ($version in '1.0.0', '1.1.0') {
            $null = Import-SqlWizardStepModule -Context $Data.Admin -SourceId $sourceId -ModuleName 'SqlInstallSteps.Test' -Version $version -CachePath $cache -Confirm:$false
        }
        $ids = @{}
        foreach ($module in @(Get-SqlWizardStepLibrary -Context $Data.Admin)) {
            foreach ($step in @($module.Steps)) {
                $ids["$($step.Name) $($step.Version)"] = $step.Id
            }
        }
        foreach ($name in 'First 1.0.0', 'First 1.1.0', 'Second 1.0.0') {
            $null = Set-SqlWizardCustomerStep -Context $Data.Admin -CustomerId $Data.ContosoId -StepVersionId $ids[$name] -State Enabled -Confirm:$false
        }
        $ids
    }
}

function Initialize-SqlWizardTestTeamStep {
    <#
        Imports SqlInstallSteps.Team 1.0.0 with the step AdThing of the owner
        team AD (Execute, Verify, Handoff; PreInstall) and Verifier of the
        team AD that offers Execute only, enables both for Contoso, and
        returns their step version IDs by name.
    #>
    param (
        [Parameter(Mandatory)]
        [object]
        $Data,

        [Parameter(Mandatory)]
        [string]
        $Root
    )

    $modules = Join-Path -Path $Root -ChildPath 'team-modules'
    $override = @{
        AdThing  = @{ OwnerTeam = "'AD'"; Phase = "'PreInstall'"; ExecutionModes = "@('Execute', 'Verify', 'Handoff')" }
        Verifier = @{ OwnerTeam = "'AD'"; ExecutionModes = "@('Execute')" }
    }
    $null = New-SqlWizardTestStepModule -Root $modules -ModuleName 'SqlInstallSteps.Team' -StepName 'AdThing', 'Verifier' -ManifestOverride $override
    InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Data = $Data; Root = $Root; Modules = $modules } -ScriptBlock {
        param ($Data, $Root, $Modules)
        $cache = Join-Path -Path $Root -ChildPath 'team-cache'
        $null = Initialize-SqlWizardStepLibrary -DatabasePath $Data.DatabasePath -CachePath $cache -Confirm:$false
        $sourceId = (Add-SqlWizardStepSource -Context $Data.Admin -Name 'TeamFolder' -Kind Folder -Location $Modules -Confirm:$false).Id
        $null = Import-SqlWizardStepModule -Context $Data.Admin -SourceId $sourceId -ModuleName 'SqlInstallSteps.Team' -Version '1.0.0' -CachePath $cache -Confirm:$false
        $ids = @{}
        foreach ($module in @(Get-SqlWizardStepLibrary -Context $Data.Admin | Where-Object -Property ModuleName -EQ 'SqlInstallSteps.Team')) {
            foreach ($step in @($module.Steps)) {
                $ids[$step.Name] = $step.Id
                $null = Set-SqlWizardCustomerStep -Context $Data.Admin -CustomerId $Data.ContosoId -StepVersionId $step.Id -State Enabled -Confirm:$false
            }
        }
        $ids
    }
}
