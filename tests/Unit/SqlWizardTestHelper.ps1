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
        $CustomStep = @(),

        [Parameter()]
        [string[]]
        $ProfileId = @()
    )

    $answers = New-SqlWizardTestAnswers
    foreach ($key in $AnswerOverride.Keys) {
        $answers[$key] = $AnswerOverride[$key]
    }
    $node = New-SqlWizardTestNode -ComputerName "$Name-N1"

    InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Context = $Context; CustomerId = $CustomerId; Name = $Name; Answers = $answers; Node = $node; CustomStep = $CustomStep; ProfileId = $ProfileId } -ScriptBlock {
        param ($Context, $CustomerId, $Name, $Answers, $Node, $CustomStep, $ProfileId)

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
        if (@($ProfileId).Count -gt 0) {
            $saveParameters['ProfileId'] = @($ProfileId)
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
        [ValidateSet('Customer', 'CustomerRole', 'InstallDefinition', 'DefinitionDraft', 'DefinitionVersion', 'Node', 'Package', 'SqlVersion', 'BaselineProfile', 'SchemaVersion', 'SoftwareRequirement', 'ProfileLayer', 'Profile', 'DefinitionProfile', 'StepSource', 'StepModuleVersion', 'StepVersion', 'CustomerStep', 'StepSelection', 'OwnerTeam', 'PrerequisiteRequest', 'RequestEvent', 'SigningKey', 'CheckResult', 'VerificationRun', 'InventoryUpload', 'NodeInventory')]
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
        Stores a prerequisite request with the given status for an owner team
        straight in the database and returns its ID: on the given definition
        version, or on a new one, with a package row of that version. Slice 2
        of WP15 creates requests on Generate; this helper sets up a state.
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
        $Status = 'Sent',

        [Parameter()]
        [object]
        $Version,

        [Parameter()]
        [string]
        $Title = 'Create the gMSA',

        [Parameter()]
        [string]
        $Script = ''
    )

    if (-not $Version) {
        $Version = New-SqlWizardTestDefinitionVersion -Context $Context -CustomerId $CustomerId -Name "Req-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
    }
    InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Context = $Context; Version = $Version; OwnerTeamId = $OwnerTeamId; Status = $Status; Title = $Title; Script = $Script } -ScriptBlock {
        param ($Context, $Version, $OwnerTeamId, $Status, $Title, $Script)

        $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
        try {
            $now = [datetime]::UtcNow.ToString('o')
            $packageId = [string](Invoke-SqlWizardQuery -Connection $connection -As Scalar -Parameter @{ VersionId = $Version.Id } -CommandText 'SELECT Id FROM Package WHERE DefinitionVersionId = $VersionId LIMIT 1;')
            if (-not $packageId) {
                $packageId = [guid]::NewGuid().ToString()
                $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ Id = $packageId; VersionId = $Version.Id; Now = $now } -CommandText "INSERT INTO Package (Id, DefinitionVersionId, ContentHash, GeneratorVersion, FilePath, CreatedAt, CreatedBy) VALUES (`$Id, `$VersionId, 'HASH', '0.0.0', 'none.zip', `$Now, 'test');"
            }
            $requestId = [guid]::NewGuid().ToString()
            $teamName = [string](Invoke-SqlWizardQuery -Connection $connection -As Scalar -Parameter @{ Id = $OwnerTeamId } -CommandText 'SELECT Name FROM OwnerTeam WHERE Id = $Id;')
            $objects = ConvertTo-SqlWizardCanonicalJson -Value ([ordered]@{ title = $Title; details = @('OU: OU=SQL gMSAs') })
            $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ Id = $requestId; DefinitionId = $Version.DefinitionId; VersionId = $Version.Id; PackageId = $packageId; TeamId = $OwnerTeamId; TeamName = $teamName; Status = $Status; Key = $requestId; Title = $Title; Objects = $objects; Script = $Script; Now = $now } -CommandText "INSERT INTO PrerequisiteRequest (Id, DefinitionId, DefinitionVersionId, PackageId, OwnerTeamId, TeamName, StepName, Status, RequestKey, Title, Objects, Markdown, Script, CreatedAt, UpdatedAt) VALUES (`$Id, `$DefinitionId, `$VersionId, `$PackageId, `$TeamId, `$TeamName, 'GmsaAccount', `$Status, `$Key, `$Title, `$Objects, '', `$Script, `$Now, `$Now);"
            $requestId
        }
        finally {
            $connection.Dispose()
        }
    }
}

function Initialize-SqlWizardTestRequestData {
    <#
        Creates a test database where Contoso has the owner teams AD (role
        Contoso-OwnerTeam-AD) and Network (role Contoso-OwnerTeam-Network),
        the role Contoso-Admin, and one definition version with the requests
        GmsaRequest and SpnRequest of AD (Sent, with commands), IpRequest of
        Network (Sent, no commands), and DoneRequest of AD (Attested).
        Returns the database data with the contexts AdMember, NetworkMember,
        and ContosoAdmin, the team IDs, the version, and the request IDs.
    #>
    param (
        [Parameter(Mandatory)]
        [string]
        $DatabasePath
    )

    $data = Initialize-SqlWizardTestDatabase -DatabasePath $DatabasePath
    $teams = InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Data = $data } -ScriptBlock {
        param ($Data)
        $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-Admin' -Permission Admin -IdentityGroup 'LAB\Contoso-Admins'
        $ad = New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'AD' -Confirm:$false
        $network = New-SqlWizardOwnerTeam -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Network' -Confirm:$false
        $null = Set-SqlWizardOwnerTeamGroup -Context $Data.Admin -Id $ad.Id -IdentityGroup 'LAB\AD-Team' -Confirm:$false
        $null = Set-SqlWizardOwnerTeamGroup -Context $Data.Admin -Id $network.Id -IdentityGroup 'LAB\Network-Team' -Confirm:$false
        @{ AdId = $ad.Id; NetworkId = $network.Id }
    }
    $version = New-SqlWizardTestDefinitionVersion -Context $data.Admin -CustomerId $data.ContosoId -Name 'SQL-REQ'
    $requestIds = @{
        GmsaRequest = New-SqlWizardTestRequest -Context $data.Admin -CustomerId $data.ContosoId -OwnerTeamId $teams.AdId -Version $version -Title 'Create the gMSA sqlreq$' -Script "Write-Output 'gmsa'"
        SpnRequest  = New-SqlWizardTestRequest -Context $data.Admin -CustomerId $data.ContosoId -OwnerTeamId $teams.AdId -Version $version -Title 'Register the SPNs on sqlreq$' -Script "Write-Output 'spn'"
        IpRequest   = New-SqlWizardTestRequest -Context $data.Admin -CustomerId $data.ContosoId -OwnerTeamId $teams.NetworkId -Version $version -Title 'Reserve the IP address'
        DoneRequest = New-SqlWizardTestRequest -Context $data.Admin -CustomerId $data.ContosoId -OwnerTeamId $teams.AdId -Version $version -Title 'Old request' -Status 'Attested' -Script "Write-Output 'old'"
    }
    $contexts = InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ DatabasePath = $DatabasePath } -ScriptBlock {
        param ($DatabasePath)
        @{
            AdMember      = New-SqlWizardDataContext -UserName 'adteam1' -Role 'SqlWizard-User', 'Contoso-OwnerTeam-AD' -DatabasePath $DatabasePath
            NetworkMember = New-SqlWizardDataContext -UserName 'net1' -Role 'SqlWizard-User', 'Contoso-OwnerTeam-Network' -DatabasePath $DatabasePath
            ContosoAdmin  = New-SqlWizardDataContext -UserName 'erin' -Role 'SqlWizard-User', 'Contoso-Admin' -DatabasePath $DatabasePath
        }
    }
    foreach ($name in $contexts.Keys) {
        $data | Add-Member -NotePropertyName $name -NotePropertyValue $contexts[$name]
    }
    $data | Add-Member -NotePropertyName 'AdTeamId' -NotePropertyValue $teams.AdId
    $data | Add-Member -NotePropertyName 'NetworkTeamId' -NotePropertyValue $teams.NetworkId
    $data | Add-Member -NotePropertyName 'Version' -NotePropertyValue $version
    $data | Add-Member -NotePropertyName 'RequestIds' -NotePropertyValue $requestIds -PassThru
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

function New-SqlWizardTestCheckResult {
    <#
        Writes the text of a result file of -CheckOnly as the package's
        ConvertTo-SqlInstallCheckResult does: a body and the HMAC-SHA256
        signature over its exact text, with the given base64 key. Each
        request is a hashtable with requestKey, team, step, title, and
        outcome. -Unsigned leaves the signature empty.
    #>
    param (
        [Parameter(Mandatory)]
        [string]
        $DefinitionName,

        [Parameter()]
        [int]
        $Version = 1,

        [Parameter()]
        [string]
        $ContentHash = 'HASH',

        [Parameter()]
        [hashtable[]]
        $Request = @(),

        [Parameter()]
        [string]
        $Key,

        [Parameter()]
        [string]
        $KeyId = '',

        [Parameter()]
        [datetime]
        $CollectedAt = [datetime]::UtcNow,

        [Parameter()]
        [string]
        $Nonce = [guid]::NewGuid().ToString(),

        [Parameter()]
        [switch]
        $Unsigned
    )

    $body = [ordered]@{
        definitionName = $DefinitionName
        version        = $Version
        contentHash    = $ContentHash
        collectedAt    = $CollectedAt.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
        collector      = 'LAB\sqlinstall on RUN1'
        nonce          = $Nonce
        keyId          = $KeyId
        status         = 'Fulfilled'
        requests       = @(foreach ($item in $Request) {
                [ordered]@{
                    requestKey = $item.requestKey
                    team       = $item.team
                    step       = $item.step
                    title      = $item.title
                    outcome    = $item.outcome
                    observed   = @([ordered]@{ computerName = 'SQLN1'; status = $item.outcome; message = "$($item.title): $($item.outcome)" })
                }
            })
        results        = @()
    }
    $bodyText = ((ConvertTo-Json -InputObject $body -Depth 8) -split '\r?\n') -join "`n  "
    $signature = ''
    if (-not $Unsigned) {
        $hmac = [System.Security.Cryptography.HMACSHA256]::new([System.Convert]::FromBase64String($Key))
        try {
            $signature = 'HMACSHA256:' + [System.Convert]::ToHexString($hmac.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($bodyText))).ToLowerInvariant()
        }
        finally {
            $hmac.Dispose()
        }
    }
    "{`n  `"format`": `"SqlWizardCheckResult/1`",`n  `"signature`": `"$signature`",`n  `"body`": $bodyText`n}`n"
}

function Initialize-SqlWizardTestSigningData {
    <#
        Adds to Initialize-SqlWizardTestDatabase the layer Environment of
        Contoso with the profiles Prod (channel Manual) and Dev (no channel),
        and the role Contoso-Admin. Returns the profile IDs and the context
        ContosoAdmin (erin) next to the contexts of the database.
    #>
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Data
    )

    InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Data = $Data } -ScriptBlock {
        param ($Data)

        $null = Add-SqlWizardCustomerRole -Context $Data.Admin -CustomerId $Data.ContosoId -RoleName 'Contoso-Admin' -Permission Admin -IdentityGroup 'LAB\Contoso-Admins'
        $environment = New-SqlWizardProfileLayer -Context $Data.Admin -CustomerId $Data.ContosoId -Name 'Environment' -Confirm:$false
        $prod = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Prod' -Confirm:$false
        $null = Set-SqlWizardProfile -Context $Data.Admin -Id $prod.Id -VerificationChannel Manual -Confirm:$false
        $dev = New-SqlWizardProfile -Context $Data.Admin -LayerId $environment.Id -Name 'Dev' -Confirm:$false
        [pscustomobject]@{
            ProdId       = $prod.Id
            DevId        = $dev.Id
            ContosoAdmin = New-SqlWizardDataContext -UserName 'erin' -Role 'SqlWizard-User', 'Contoso-Admin' -DatabasePath $Data.DatabasePath
        }
    }
}

function New-SqlWizardTestInventory {
    <#
        Writes the text of an inventory file as the package's
        ConvertTo-SqlInstallInventory does: a body with one entry per node
        and the HMAC-SHA256 signature over its exact text, with the given
        base64 key. Each node is a hashtable with computerName and optional
        ssms (version strings), instances (hashtables), and error; a string
        is taken as the computer name with SSMS 22.13.2. -Unsigned leaves
        the signature empty.
    #>
    param (
        [Parameter(Mandatory)]
        [string]
        $DefinitionName,

        [Parameter()]
        [int]
        $Version = 1,

        [Parameter()]
        [string]
        $ContentHash = 'HASH',

        [Parameter()]
        [object[]]
        $Node = @(),

        [Parameter()]
        [string]
        $Key,

        [Parameter()]
        [string]
        $KeyId = '',

        [Parameter()]
        [datetime]
        $CollectedAt = [datetime]::UtcNow,

        [Parameter()]
        [string]
        $Nonce = [guid]::NewGuid().ToString(),

        [Parameter()]
        [switch]
        $Unsigned
    )

    $nodes = @(foreach ($item in $Node) {
            $spec = if ($item -is [string]) { @{ computerName = $item } } else { $item }
            [ordered]@{
                computerName = $spec.computerName
                os           = 'Windows Server 2025 Datacenter'
                osBuild      = 26100
                ssms         = @(foreach ($text in $(if ($spec.ContainsKey('ssms')) { @($spec.ssms) } else { @('22.13.2') })) { if ($text) { [ordered]@{ version = $text } } })
                instances    = @(if ($spec.ContainsKey('instances')) { $spec.instances } else { [ordered]@{ name = 'MSSQLSERVER'; build = '17.0.4015.4'; edition = 'Developer Edition (64-bit)'; level = 'RTM-CU2'; tools = @([ordered]@{ name = 'WhoIsActive'; version = '12.00' }); error = '' } })
                error        = if ($spec.error) { $spec.error } else { '' }
            }
        })
    $body = [ordered]@{
        definitionName = $DefinitionName
        version        = $Version
        contentHash    = $ContentHash
        collectedAt    = $CollectedAt.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
        collector      = 'LAB\sqlinstall on RUN1'
        nonce          = $Nonce
        keyId          = $KeyId
        nodes          = $nodes
    }
    $bodyText = ((ConvertTo-Json -InputObject $body -Depth 10) -split '\r?\n') -join "`n  "
    $signature = ''
    if (-not $Unsigned) {
        $hmac = [System.Security.Cryptography.HMACSHA256]::new([System.Convert]::FromBase64String($Key))
        try {
            $signature = 'HMACSHA256:' + [System.Convert]::ToHexString($hmac.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($bodyText))).ToLowerInvariant()
        }
        finally {
            $hmac.Dispose()
        }
    }
    "{`n  `"format`": `"SqlWizardInventory/1`",`n  `"signature`": `"$signature`",`n  `"body`": $bodyText`n}`n"
}

function New-SqlWizardTestInventoryPackage {
    <#
        Creates on Contoso a definition version with the profile that holds
        the signing key, a package row of that version with the given
        content hash, and one request of the AD team, so both an Author and
        the AD team may upload for it. Returns the version with its node
        name (<Name>-N1). Needs the data of Initialize-SqlWizardTestRequestData.
    #>
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Data,

        [Parameter(Mandatory)]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [string]
        $ProfileId,

        [Parameter(Mandatory)]
        [string]
        $ContentHash
    )

    $version = New-SqlWizardTestDefinitionVersion -Context $Data.Admin -CustomerId $Data.ContosoId -Name $Name -ProfileId $ProfileId
    $null = New-SqlWizardTestRequest -Context $Data.Admin -CustomerId $Data.ContosoId -OwnerTeamId $Data.AdTeamId -Version $version -Title "Seed $Name"
    InModuleScope -ModuleName 'PowerShellUniversal.Apps.SQLDashboard' -Parameters @{ Context = $Data.Admin; VersionId = $version.Id; Hash = $ContentHash } -ScriptBlock {
        param ($Context, $VersionId, $Hash)
        $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
        try {
            $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -Parameter @{ VersionId = $VersionId; Hash = $Hash } -CommandText 'UPDATE Package SET ContentHash = $Hash WHERE DefinitionVersionId = $VersionId;'
        }
        finally {
            $connection.Dispose()
        }
    }
    $version | Add-Member -NotePropertyName 'NodeName' -NotePropertyValue "$Name-N1" -PassThru -Force
}

function Get-SqlWizardTestUdSignature {
    <#
    .SYNOPSIS
        Returns the parameter block for the stand-in of a PowerShell Universal command.

    .DESCRIPTION
        Build agents have no PowerShell Universal, so the UI tests define stand-ins and mock them.
        Pester keeps the parameters of the first stand-in of a command for the whole run, so every
        test file must use the same, complete parameter list; this function holds that list. A
        command not listed here keeps the block the test file passes as Fallback.
    #>
    param (
        [Parameter(Mandatory)]
        [string]
        $Name,

        [Parameter()]
        [scriptblock]
        $Fallback = { }
    )

    $signatures = @{
        'New-UDAlert'      = { param ($Severity, $Text, [switch]$Dense) }
        'New-UDButton'     = { param ($Text, $Icon, $Variant, $Size, $Color, $Style, $OnClick) }
        'New-UDChip'       = { param ($Label, $Size, $Variant, $Color, $Icon) }
        'New-UDGrid'       = { param ([switch]$Container, [switch]$Item, $Spacing, $AlignItems, $ExtraSmallSize, $MediumSize, $Style, $Children) }
        'New-UDIcon'       = { param ($Icon, $Size) }
        'New-UDSelect'     = { param ($Id, $Variant, [switch]$FullWidth, [switch]$Multiple, [switch]$Checkbox, [switch]$Disabled, $DefaultValue, $Sx, $Option, $OnChange) }
        'New-UDTextbox'    = { param ($Id, $Variant, [switch]$Multiline, $Rows, [switch]$FullWidth, [switch]$Disabled, $Placeholder, $Value, $Sx, $Style) }
        'New-UDTypography' = { param ($Text, $Variant, $Sx, [switch]$GutterBottom) }
    }
    if ($signatures.ContainsKey($Name)) {
        return $signatures[$Name]
    }
    $Fallback
}