#Requires -Version 7.4

Set-StrictMode -Version 1.0

$script:PhaseName = @('PreInstall', 'Cluster', 'Install', 'HighAvailability', 'PostInstall', 'Validate')
$script:PackageRoot = [System.IO.Path]::GetFullPath((Join-Path -Path $PSScriptRoot -ChildPath '..\..'))

# Run-host settings; a run host administrator overrides them with Set-PSFConfig and Register-PSFConfig.
# What is installed comes only from the package data, never from these settings.
Set-PSFConfig -Module 'SqlInstall' -Name 'RunRoot' -Value (Join-Path -Path ([System.Environment]::GetFolderPath('CommonApplicationData')) -ChildPath 'SqlInstallWizard\runs') -Initialize -Validation 'string' -Description 'Folder below which each package run keeps its logs, checkpoints, and test results.'
Set-PSFConfig -Module 'SqlInstall' -Name 'ResultKeySecret' -Value 'SqlWizardResultKey' -Initialize -Validation 'string' -Description 'SecretManagement secret that holds the key PSU showed for the profile of this run host; -CheckOnly signs its result with it.'
Set-PSFConfig -Module 'SqlInstall' -Name 'ThrottleLimit' -Value 8 -Initialize -Validation 'integerpositive' -Description 'Number of nodes that install at the same time.'
Set-PSFConfig -Module 'SqlInstall' -Name 'Restart.TimeoutSeconds' -Value 1800 -Initialize -Validation 'integerpositive' -Description 'Seconds to wait for a node to answer over WinRM after a restart.'
Set-PSFConfig -Module 'SqlInstall' -Name 'Node.MediaRoot' -Value 'C:\SqlInstallWizard\Media' -Initialize -Validation 'string' -Description 'Folder on each node that receives the copied setup and update media.'
Set-PSFConfig -Module 'SqlInstall' -Name 'Setup.TimeoutMinutes' -Value 90 -Initialize -Validation 'integerpositive' -Description 'Minutes to wait for SQL Server setup on a node before the install step fails.'
Set-PSFConfig -Module 'SqlInstall' -Name 'Ssms.TimeoutMinutes' -Value 60 -Initialize -Validation 'integerpositive' -Description 'Minutes to wait for the SSMS installer on a node before the Ssms step fails.'

# Every step is Steps/<Name>/<Name>.ps1; its functions become private functions of this module.
foreach ($stepScript in Get-ChildItem -Path (Join-Path -Path $script:PackageRoot -ChildPath 'Steps') -Filter '*.ps1' -Recurse -File -ErrorAction SilentlyContinue) {
    if ($stepScript.BaseName -ceq $stepScript.Directory.Name) {
        . $stepScript.FullName
    }
}

#region Package

function Get-SqlInstallContentHash {
    <#
    .SYNOPSIS
        Computes the content hash of a package folder.

    .DESCRIPTION
        Lists every file except manifest.json at the root as "<relative path
        with /> <SHA-256>", sorts the lines ordinally, joins them with LF, and
        returns the SHA-256 of that text. The generator uses the same rule.

    .PARAMETER Path
        Folder of the extracted package.

    .EXAMPLE
        (Get-SqlInstallContentHash -Path .).ContentHash
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Path
    )

    $rootPath = [System.IO.Path]::GetFullPath($Path).TrimEnd([System.IO.Path]::DirectorySeparatorChar)
    $lineList = foreach ($file in Get-ChildItem -LiteralPath $rootPath -Recurse -File -Force) {
        $relativePath = $file.FullName.Substring($rootPath.Length + 1).Replace('\', '/')
        if ($relativePath -ceq 'manifest.json') {
            continue
        }
        '{0} {1}' -f $relativePath, (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    }

    $lines = [string[]]@($lineList)
    [System.Array]::Sort($lines, [System.StringComparer]::Ordinal)
    [pscustomobject]@{
        ContentHash = [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($lines -join "`n")))
        Lines       = $lines
    }
}

function Get-SqlInstallStep {
    <#
    .SYNOPSIS
        Reads and checks the step manifests of a package.

    .DESCRIPTION
        Reads Steps/<Name>/step.psd1 with Import-PowerShellDataFile, checks
        the required fields, the phase, the scope (EveryNode, FirstNode, or
        Cluster), the idempotence promise, and that the step script defines
        Test-SqlStep<Name> and Set-SqlStep<Name>. Returns the steps for the
        topology in run order: phase, then Order, then name.

        A custom step takes its execution mode and parameter values from the
        definition's CustomSteps; a built-in step runs as Execute without
        parameters. When the definition's ExecutionModes set a mode for the
        step's owner team (plan P43, P44), that mode wins for built-in and
        custom steps; the team SQL always runs as Execute. The function
        refuses a mode the step does not offer, a chosen custom step the
        package lacks, and a DependsOn step that is missing or runs later.

    .PARAMETER Path
        Steps folder of the package.

    .PARAMETER Topology
        Topology of the definition; steps that do not list it are left out.

    .PARAMETER CustomStep
        CustomSteps of Definition.psd1: per step name a table with Mode and
        Parameters.

    .PARAMETER ExecutionMode
        ExecutionModes of Definition.psd1: per owner team the mode the
        chosen profiles set.

    .EXAMPLE
        Get-SqlInstallStep -Path .\Steps -Topology Standalone -CustomStep $definition.CustomSteps -ExecutionMode $definition.ExecutionModes
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Path,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Topology,

        [Parameter()]
        [AllowNull()]
        [System.Collections.IDictionary]
        $CustomStep,

        [Parameter()]
        [AllowNull()]
        [System.Collections.IDictionary]
        $ExecutionMode
    )

    if ($null -eq $CustomStep) {
        $CustomStep = @{}
    }
    $teamModes = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    if ($null -ne $ExecutionMode) {
        foreach ($team in $ExecutionMode.Keys) {
            if ([string]$team -ine 'SQL' -and $ExecutionMode[$team]) {
                $teamModes[[string]$team] = [string]$ExecutionMode[$team]
            }
        }
    }
    $requiredField = @('Name', 'Version', 'Owner', 'Description', 'Phase', 'Order', 'Scope', 'Topologies', 'RequiresReboot', 'Idempotent')
    $stepList = foreach ($folder in Get-ChildItem -LiteralPath $Path -Directory) {
        $manifestPath = Join-Path -Path $folder.FullName -ChildPath 'step.psd1'
        if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
            throw "The step folder '$($folder.Name)' has no step.psd1."
        }
        $manifest = Import-PowerShellDataFile -LiteralPath $manifestPath

        $missing = @($requiredField | Where-Object -FilterScript { -not $manifest.ContainsKey($_) })
        if ($missing.Count -gt 0) {
            throw "The step '$($folder.Name)' misses the manifest field(s) $($missing -join ', ')."
        }
        if ($manifest.Name -cne $folder.Name -or $manifest.Name -cnotmatch '^[A-Za-z][A-Za-z0-9]{1,40}$') {
            throw "The step '$($folder.Name)' must have a name of letters and digits equal to its folder name."
        }
        if ($manifest.Phase -cnotin $script:PhaseName) {
            throw "The step '$($manifest.Name)' has the unknown phase '$($manifest.Phase)'."
        }
        if ($manifest.Order -isnot [int]) {
            throw "The step '$($manifest.Name)' must have a whole number as Order."
        }
        if ($manifest.Scope -cnotin 'EveryNode', 'FirstNode', 'Cluster') {
            throw "The step '$($manifest.Name)' has the unknown scope '$($manifest.Scope)'; a step runs on EveryNode, the FirstNode, or once for the Cluster."
        }
        if ($manifest.Idempotent -ne $true) {
            throw "The step '$($manifest.Name)' is not marked idempotent; every step must be safe to run again."
        }
        foreach ($verb in 'Test', 'Set') {
            if (-not (Get-Command -Name "$verb-SqlStep$($manifest.Name)" -CommandType Function -ErrorAction SilentlyContinue)) {
                throw "The step '$($manifest.Name)' does not define the function $verb-SqlStep$($manifest.Name)."
            }
        }

        if ($Topology -cnotin @($manifest.Topologies)) {
            continue
        }

        $choice = $CustomStep[$manifest.Name]
        $ownerTeam = if ($manifest.ContainsKey('OwnerTeam') -and $manifest.OwnerTeam) { [string]$manifest.OwnerTeam } else { 'SQL' }
        $modes = if ($manifest.ContainsKey('ExecutionModes')) { [string[]]@($manifest.ExecutionModes) } else { [string[]]@('Execute') }
        $teamMode = $null
        $mode = if ($teamModes.TryGetValue($ownerTeam, [ref]$teamMode)) {
            $teamMode
        }
        elseif ($choice -is [System.Collections.IDictionary] -and $choice['Mode']) {
            [string]$choice['Mode']
        }
        else {
            'Execute'
        }
        if ($mode -cnotin $modes) {
            if ($teamMode) {
                throw "The profiles set the team $ownerTeam to $mode, and the step '$($manifest.Name)' offers only $($modes -join ', ')."
            }
            throw "The step '$($manifest.Name)' is chosen in the mode '$mode', and it offers only $($modes -join ', ')."
        }
        $parameters = if ($choice -is [System.Collections.IDictionary] -and $choice['Parameters'] -is [System.Collections.IDictionary]) { $choice['Parameters'] } else { @{} }

        [pscustomobject]@{
            PSTypeName      = 'SqlInstall.Step'
            Name            = [string]$manifest.Name
            Version         = [string]$manifest.Version
            Phase           = [string]$manifest.Phase
            PhaseIndex      = [array]::IndexOf($script:PhaseName, $manifest.Phase)
            Order           = [int]$manifest.Order
            Scope           = [string]$manifest.Scope
            RequiresReboot  = [bool]$manifest.RequiresReboot
            Description     = [string]$manifest.Description
            OwnerTeam       = $ownerTeam
            DependsOn       = [string[]]@($manifest['DependsOn'] | Where-Object -FilterScript { $_ })
            Mode            = $mode
            Parameters      = $parameters
            RequestTemplate = [string]$manifest['RequestTemplate']
        }
    }

    $ordered = @(@($stepList) | Sort-Object -Property PhaseIndex, Order, Name)
    $names = [string[]]@($ordered | ForEach-Object -Process { $_.Name })
    foreach ($chosenName in @($CustomStep.Keys)) {
        if ($chosenName -cnotin $names) {
            throw "The definition chooses the custom step '$chosenName', and the package has no such step for the topology $Topology."
        }
    }
    for ($index = 0; $index -lt $ordered.Count; $index++) {
        foreach ($dependency in $ordered[$index].DependsOn) {
            $dependencyIndex = [array]::IndexOf($names, $dependency)
            if ($dependencyIndex -lt 0) {
                throw "The step '$($ordered[$index].Name)' needs the step '$dependency', and the package does not have it."
            }
            if ($dependencyIndex -gt $index) {
                throw "The step '$($ordered[$index].Name)' needs the step '$dependency', which runs after it."
            }
        }
    }
    foreach ($orderedStep in $ordered) {
        $orderedStep
    }
}

function Import-SqlInstallPackage {
    <#
    .SYNOPSIS
        Reads an extracted install package after checking its content hash.

    .DESCRIPTION
        Recomputes the content hash and refuses a package whose files differ
        from manifest.json. Reads Definition.psd1, the node files, and
        RequiredModules.psd1 only with Import-PowerShellDataFile, so package
        data can never run as code, and reads the step manifests.

    .PARAMETER Path
        Folder of the extracted package.

    .EXAMPLE
        Import-SqlInstallPackage -Path C:\Packages\Payroll-v3
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Path
    )

    $rootPath = [System.IO.Path]::GetFullPath($Path)
    $manifestPath = Join-Path -Path $rootPath -ChildPath 'manifest.json'
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
        throw "There is no manifest.json in '$rootPath'. Run the orchestrator from an extracted package."
    }
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json

    $actual = Get-SqlInstallContentHash -Path $rootPath
    if ($actual.ContentHash -ne $manifest.contentHash) {
        throw "The package in '$rootPath' differs from its manifest: files were added, removed, or changed after generation. Extract the package again."
    }

    $definition = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $rootPath -ChildPath 'Definition.psd1')
    if ($definition.PackageFormat -ne 1) {
        throw "The package format $($definition.PackageFormat) is not supported by this orchestrator."
    }

    $nodeList = foreach ($nodeName in @($definition.Nodes)) {
        if ($nodeName -cnotmatch '^[A-Za-z0-9][A-Za-z0-9-]{0,14}$') {
            throw "The package lists the invalid computer name '$nodeName'."
        }
        Import-PowerShellDataFile -LiteralPath (Join-Path -Path $rootPath -ChildPath "Nodes\$nodeName.psd1")
    }

    [pscustomobject]@{
        PSTypeName      = 'SqlInstall.Package'
        Path            = $rootPath
        ContentHash     = $actual.ContentHash
        Definition      = $definition
        Nodes           = @($nodeList)
        RequiredModules = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $rootPath -ChildPath 'RequiredModules.psd1')
        Steps           = @(Get-SqlInstallStep -Path (Join-Path -Path $rootPath -ChildPath 'Steps') -Topology $definition.Topology -CustomStep $definition['CustomSteps'] -ExecutionMode $definition['ExecutionModes'])
    }
}

function Select-SqlInstallModuleVersion {
    <#
    .SYNOPSIS
        Picks the module version a package requirement allows.

    .DESCRIPTION
        A requirement is a hashtable with RequiredVersion (exactly this
        version) or MinimumVersion (the newest version at least this one).
        Returns the best match among the given modules, or nothing.

    .PARAMETER Specification
        Requirement from RequiredModules.psd1.

    .PARAMETER Module
        Installed or loaded versions of the module; anything with a Version.

    .EXAMPLE
        Select-SqlInstallModuleVersion -Specification @{ MinimumVersion = '2.9.3' } -Module (Get-Module dbatools -ListAvailable)
    #>
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Specification,

        [Parameter()]
        [AllowEmptyCollection()]
        [System.Object[]]
        $Module = @()
    )

    $matching = if ($Specification['RequiredVersion']) {
        $Module | Where-Object -FilterScript { $_.Version -eq [version]$Specification['RequiredVersion'] }
    }
    elseif ($Specification['MinimumVersion']) {
        $Module | Where-Object -FilterScript { $_.Version -ge [version]$Specification['MinimumVersion'] }
    }
    else {
        throw 'A module requirement needs RequiredVersion or MinimumVersion.'
    }
    $matching | Sort-Object -Property Version -Descending | Select-Object -First 1
}

function Import-SqlInstallRequiredModule {
    <#
    .SYNOPSIS
        Imports the modules the package requires.

    .DESCRIPTION
        Imports every module of RequiredModules.psd1 into the global scope:
        exactly the RequiredVersion, or the newest installed version at least
        the MinimumVersion (plan P13). Keeps a loaded module that already
        meets the requirement, and fails fast when no installed version does.

    .PARAMETER RequiredModules
        Module requirements from RequiredModules.psd1.

    .EXAMPLE
        Import-SqlInstallRequiredModule -RequiredModules @{ dbatools = @{ MinimumVersion = '2.9.3' } }
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $RequiredModules
    )

    $moduleNames = [string[]]@($RequiredModules.Keys)
    [System.Array]::Sort($moduleNames, [System.StringComparer]::Ordinal)
    foreach ($moduleName in $moduleNames) {
        $specification = $RequiredModules[$moduleName]
        # Reloading a loaded module, PSFramework above all, would reset its state.
        if (Select-SqlInstallModuleVersion -Specification $specification -Module @(Get-Module -Name $moduleName)) {
            continue
        }
        $available = Select-SqlInstallModuleVersion -Specification $specification -Module @(Get-Module -Name $moduleName -ListAvailable)
        if (-not $available) {
            $installCommand = if ($specification['RequiredVersion']) { "Install-PSResource -Name $moduleName -Version $($specification['RequiredVersion'])" } else { "Install-PSResource -Name $moduleName" }
            throw "The run host needs the module $moduleName $(if ($specification['RequiredVersion']) { $specification['RequiredVersion'] } else { "$($specification['MinimumVersion']) or later" }). Install it with: $installCommand"
        }
        Import-Module -Name $available.Path -Global -ErrorAction Stop
    }
}
#endregion

#region Secrets

function Resolve-SqlInstallSecret {
    <#
    .SYNOPSIS
        Turns the secret references of a node into credentials in memory.

    .DESCRIPTION
        Reads every secret the node settings reference through
        Microsoft.PowerShell.SecretManagement and returns the engine, agent,
        and sa credentials and the product key. A gMSA becomes a credential
        with an empty password, a virtual account none. Nothing is written to
        disk. Resolved values are kept in the cache so each secret is read
        once and the log scan can look for them.

    .PARAMETER Settings
        Effective settings of one node.

    .PARAMETER Cache
        Secret values by name, shared between the nodes of a run.

    .EXAMPLE
        Resolve-SqlInstallSecret -Settings $node.Settings -Cache @{}
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Settings,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [hashtable]
        $Cache
    )

    $secretCache = $Cache
    $readSecret = {
        param ([string]$Name)
        if ($secretCache.ContainsKey($Name)) {
            return $secretCache[$Name]
        }
        if (-not (Get-Command -Name 'Get-Secret' -ErrorAction SilentlyContinue)) {
            throw "The definition references the secret '$Name', but Microsoft.PowerShell.SecretManagement is not available on the run host. Install it and register a vault that holds the secret."
        }
        $value = Get-Secret -Name $Name -ErrorAction Stop
        $secureValue = if ($value -is [pscredential]) {
            $value.Password
        }
        elseif ($value -is [securestring]) {
            $value
        }
        else {
            throw "The secret '$Name' must be stored as a SecureString or a PSCredential."
        }
        $secretCache[$Name] = $secureValue
        $secureValue
    }

    $readAccount = {
        param ($Account)
        if ($Account -isnot [System.Collections.IDictionary]) {
            return $null
        }
        switch -CaseSensitive ($Account['type']) {
            'Gmsa' {
                [pscredential]::new([string]$Account['name'], [securestring]::new())
            }
            'DomainUser' {
                [pscredential]::new([string]$Account['name'], (& $readSecret ([string]$Account['secretName'])))
            }
            default {
                $null
            }
        }
    }

    [pscustomobject]@{
        PSTypeName = 'SqlInstall.Secrets'
        Engine     = & $readAccount $Settings['engineAccount']
        Agent      = if ($Settings['edition'] -cne 'Express') { & $readAccount $Settings['agentAccount'] } else { $null }
        Sa         = if ($Settings['authenticationMode'] -ceq 'Mixed') { [pscredential]::new('sa', (& $readSecret ([string]$Settings['saSecretName']))) } else { $null }
        ProductKey = if ($Settings['productKeySecret']) { & $readSecret ([string]$Settings['productKeySecret']) } else { $null }
    }
}

function Find-SqlInstallLogSecret {
    <#
    .SYNOPSIS
        Scans the run logs for secrets.

    .DESCRIPTION
        Looks in every log file for the plain values of the secrets resolved
        in this run and for private keys, passwords in connection strings,
        AWS keys, GitHub tokens, and JSON web tokens. Returns the file and the
        rule of each finding, never the value.

    .PARAMETER Path
        Logs folder of the run.

    .PARAMETER SecretValue
        Plain values of the secrets resolved in this run.

    .EXAMPLE
        Find-SqlInstallLogSecret -Path $runRoot\logs -SecretValue @()
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Path,

        [Parameter()]
        [AllowEmptyCollection()]
        [string[]]
        $SecretValue = @()
    )

    $rules = [ordered]@{
        PrivateKey               = '-----BEGIN (RSA |EC |DSA |OPENSSH |ENCRYPTED )?PRIVATE KEY-----'
        ConnectionStringPassword = '(?i)\b(password|pwd)\s*=\s*[^;''"\s$]{4,}\s*;'
        AwsAccessKey             = '\bAKIA[0-9A-Z]{16}\b'
        GitHubToken              = '\bgh[pousr]_[A-Za-z0-9]{36,}\b'
        JsonWebToken             = '\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}'
    }

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        return
    }

    foreach ($file in Get-ChildItem -LiteralPath $Path -Recurse -File) {
        # A logging provider may still hold the file open for writing.
        $stream = [System.IO.FileStream]::new($file.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try {
            $text = [System.IO.StreamReader]::new($stream).ReadToEnd()
        }
        finally {
            $stream.Dispose()
        }
        $foundRule = [System.Collections.Generic.List[string]]::new()
        foreach ($value in $SecretValue) {
            if ($value.Length -ge 4 -and $text.Contains($value, [System.StringComparison]::Ordinal)) {
                $foundRule.Add('ResolvedSecret')
                break
            }
        }
        foreach ($ruleName in $rules.Keys) {
            if ($text -match $rules[$ruleName]) {
                $foundRule.Add($ruleName)
            }
        }
        foreach ($ruleName in $foundRule) {
            [pscustomobject]@{
                PSTypeName = 'SqlInstall.SecretFinding'
                File       = $file.Name
                Rule       = $ruleName
            }
        }
    }
}

#endregion

#region Node access

function Open-SqlInstallSession {
    <#
    .SYNOPSIS
        Opens a WinRM session to a node, retrying while it starts up.

    .PARAMETER ComputerName
        Node to connect to.

    .PARAMETER Credential
        Credential for WinRM; the run identity when omitted.

    .PARAMETER RetryCount
        Number of attempts before the error is reported.

    .EXAMPLE
        Open-SqlInstallSession -ComputerName SQL1
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.Runspaces.PSSession])]
    param (
        [Parameter(Mandatory)]
        [string]
        $ComputerName,

        [Parameter()]
        [pscredential]
        $Credential,

        [Parameter()]
        [ValidateRange(1, 60)]
        [int]
        $RetryCount = 1
    )

    $sessionParameters = @{ ComputerName = $ComputerName; ErrorAction = 'Stop' }
    if ($Credential) {
        $sessionParameters['Credential'] = $Credential
    }

    for ($attempt = 1; ; $attempt++) {
        try {
            return New-PSSession @sessionParameters
        }
        catch {
            if ($attempt -ge $RetryCount) {
                throw
            }
            Start-Sleep -Seconds 15
        }
    }
}

function Restart-SqlInstallNode {
    <#
    .SYNOPSIS
        Restarts a node, waits for WinRM and SQL Server, and reopens the context's session.

    .DESCRIPTION
        After WinRM answers, waits until the services of the instance that
        start automatically run again (Wait-SqlInstallInstanceService). A
        service that logs on with a gMSA starts only when the node reaches a
        domain controller, which took two minutes after a restart on LAB, so
        a later step or the end-state tests would find SQL Server down.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Restart-SqlInstallNode -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    if (-not $PSCmdlet.ShouldProcess($Context.ComputerName, 'Restart the computer')) {
        return
    }

    if ($Context.Session) {
        Remove-PSSession -Session $Context.Session -ErrorAction SilentlyContinue -WhatIf:$false
        $Context.Session = $null
    }

    $restartParameters = @{
        ComputerName = $Context.ComputerName
        Wait         = $true
        For          = 'WinRM'
        Timeout      = [int](Get-PSFConfigValue -FullName 'SqlInstall.Restart.TimeoutSeconds')
        Delay        = 15
        Force        = $true
        ErrorAction  = 'Stop'
    }
    if ($Context.Credential) {
        $restartParameters['Credential'] = $Context.Credential
    }
    Restart-Computer @restartParameters
    $Context.Session = Open-SqlInstallSession -ComputerName $Context.ComputerName -Credential $Context.Credential -RetryCount 20
    Wait-SqlInstallInstanceService -Context $Context -TimeoutSeconds $restartParameters['Timeout']
}

function Wait-SqlInstallInstanceService {
    <#
    .SYNOPSIS
        Waits until the automatic services of the node's instance run.

    .DESCRIPTION
        Looks for the engine and agent services of the definition's instance
        (MSSQLSERVER and SQLSERVERAGENT, or MSSQL$<name> and
        SQLAgent$<name>) and waits until every one of them that starts
        automatically runs. A service that does not exist yet, before setup,
        or that is not set to start automatically is not waited for. Throws
        when a service does not run within the timeout.

    .PARAMETER Context
        Run context of the node.

    .PARAMETER TimeoutSeconds
        Seconds to wait for the services.

    .EXAMPLE
        Wait-SqlInstallInstanceService -Context $Context -TimeoutSeconds 1800
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidateRange(1, 86400)]
        [int]
        $TimeoutSeconds
    )

    $instance = [string]$Context.Settings['instanceName']
    $names = if (-not $instance -or $instance -ceq 'MSSQLSERVER') { 'MSSQLSERVER', 'SQLSERVERAGENT' } else { "MSSQL`$$instance", "SQLAgent`$$instance" }
    # Two arguments: the name list goes in as it is. A leading comma would wrap it once more, and the node would get one joined name.
    $waiting = Invoke-Command -Session $Context.Session -ErrorAction Stop -ArgumentList ([string[]]$names), $TimeoutSeconds -ScriptBlock {
        param ([string[]]$Names, [int]$TimeoutSeconds)
        $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
        do {
            $notRunning = @(Get-Service -Name $Names -ErrorAction SilentlyContinue | Where-Object -FilterScript { $_.StartType -eq 'Automatic' -and $_.Status -ne 'Running' } | ForEach-Object -Process { $_.Name })
            if ($notRunning.Count -eq 0) {
                return
            }
            Start-Sleep -Seconds 5
        } while ((Get-Date) -lt $deadline)
        $notRunning
    }
    if (@($waiting).Count -gt 0) {
        throw "After the restart, $(@($waiting) -join ' and ') did not run on $($Context.ComputerName) within $TimeoutSeconds seconds."
    }
    Write-PSFMessage -Level Verbose -Message "[$($Context.ComputerName)] The instance services run after the restart." -Tag $Context.ComputerName, 'Restart'
}

function Get-SqlInstallCredentialParameter {
    <#
    .SYNOPSIS
        Returns the -Credential splat for computer-level dbatools commands.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        $credential = Get-SqlInstallCredentialParameter -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $splat = @{}
    if ($Context.Credential) {
        $splat['Credential'] = $Context.Credential
    }
    $splat
}

function Get-SqlInstallNodeInfo {
    <#
    .SYNOPSIS
        Reads operating system, hardware, volumes, and pending restarts of a node.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        (Get-SqlInstallNodeInfo -Context $Context).LogicalProcessors
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    Invoke-Command -Session $Context.Session -ErrorAction Stop -ScriptBlock {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem
        $computer = Get-CimInstance -ClassName Win32_ComputerSystem
        $renameOperation = Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name 'PendingFileRenameOperations' -ErrorAction SilentlyContinue
        $pendingReboot = (Test-Path -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
            (Test-Path -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
            ($null -ne $renameOperation)
        $volumes = foreach ($disk in Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType = 3') {
            [pscustomobject]@{
                Letter = $disk.DeviceID.Substring(0, 1)
                FreeGB = [long][math]::Floor($disk.FreeSpace / 1GB)
                SizeGB = [long][math]::Floor($disk.Size / 1GB)
            }
        }
        [pscustomobject]@{
            OsBuild           = [int]$os.BuildNumber
            OsCaption         = [string]$os.Caption
            LogicalProcessors = [int]$computer.NumberOfLogicalProcessors
            TotalMemoryMB     = [long]($computer.TotalPhysicalMemory / 1MB)
            PendingReboot     = [bool]$pendingReboot
            Volumes           = @($volumes)
        }
    }
}

function Get-SqlInstallWindowsFeature {
    <#
    .SYNOPSIS
        Tests whether a Windows feature is installed on a node.

    .PARAMETER Context
        Run context of the node.

    .PARAMETER Name
        Name of the Windows feature.

    .EXAMPLE
        Get-SqlInstallWindowsFeature -Context $Context -Name RSAT-AD-PowerShell
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [string]
        $Name
    )

    [bool](Invoke-Command -Session $Context.Session -ErrorAction Stop -ArgumentList $Name -ScriptBlock {
            param ($FeatureName)
            (Get-WindowsFeature -Name $FeatureName).Installed
        })
}

function Install-SqlInstallWindowsFeature {
    <#
    .SYNOPSIS
        Installs a Windows feature on a node.

    .PARAMETER Context
        Run context of the node.

    .PARAMETER Name
        Name of the Windows feature.

    .EXAMPLE
        Install-SqlInstallWindowsFeature -Context $Context -Name RSAT-AD-PowerShell
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [string]
        $Name
    )

    Invoke-Command -Session $Context.Session -ErrorAction Stop -ArgumentList $Name -ScriptBlock {
        param ($FeatureName)
        $result = Install-WindowsFeature -Name $FeatureName -ErrorAction Stop
        [pscustomobject]@{ Success = [bool]$result.Success; RebootRequired = [string]$result.RestartNeeded -eq 'Yes' }
    }
}

function Get-SqlInstallGmsaName {
    <#
    .SYNOPSIS
        Returns the distinct gMSA names of the engine and agent accounts.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlInstallGmsaName -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $names = foreach ($field in 'engineAccount', 'agentAccount') {
        $account = $Context.Settings[$field]
        if ($account -is [System.Collections.IDictionary] -and $account['type'] -ceq 'Gmsa') {
            [string]$account['name']
        }
    }
    foreach ($name in @($names | Sort-Object -Unique)) {
        $name
    }
}

function Test-SqlInstallGmsa {
    <#
    .SYNOPSIS
        Tests on the node whether it can retrieve a gMSA password.

    .PARAMETER Context
        Run context of the node.

    .PARAMETER Name
        gMSA as DOMAIN\name$.

    .EXAMPLE
        Test-SqlInstallGmsa -Context $Context -Name 'CONTOSO\sqlsvc$'
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [string]
        $Name
    )

    $identity = $Name -replace '^.*\\', ''
    if ($identity -cnotmatch '^[A-Za-z0-9][A-Za-z0-9_-]{0,14}\$$') {
        throw "'$Name' is not a gMSA name."
    }
    # A WinRM session cannot pass the user's credentials on to the domain controller (double hop),
    # and only the computer account matters here, so the test runs as SYSTEM in a scheduled task.
    $result = Invoke-Command -Session $Context.Session -ErrorAction Stop -ArgumentList $identity -ScriptBlock {
        param ($Identity)
        $taskName = 'SqlInstallWizard-GmsaTest'
        $resultPath = Join-Path -Path $env:ProgramData -ChildPath 'SqlInstallWizard\gmsa-test.txt'
        $null = New-Item -Path (Split-Path -Path $resultPath -Parent) -ItemType Directory -Force
        Remove-Item -LiteralPath $resultPath -Force -ErrorAction SilentlyContinue

        $command = "`$result = try { Import-Module ActiveDirectory -ErrorAction Stop; [string](Test-ADServiceAccount -Identity '$Identity' -ErrorAction Stop) } catch { 'Error: ' + `$_.Exception.Message }; Set-Content -LiteralPath '$resultPath' -Value `$result"
        $encoded = [System.Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($command))
        $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -NonInteractive -EncodedCommand $encoded"
        $null = Register-ScheduledTask -TaskName $taskName -Action $action -User 'NT AUTHORITY\SYSTEM' -RunLevel Highest -Force
        try {
            Start-ScheduledTask -TaskName $taskName
            $deadline = (Get-Date).AddMinutes(2)
            while (-not (Test-Path -LiteralPath $resultPath) -and (Get-Date) -lt $deadline) {
                Start-Sleep -Seconds 2
            }
            if (-not (Test-Path -LiteralPath $resultPath)) {
                throw 'The gMSA test task gave no result within 2 minutes.'
            }
            (Get-Content -LiteralPath $resultPath -Raw).Trim()
        }
        finally {
            Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
            Remove-Item -LiteralPath $resultPath -Force -ErrorAction SilentlyContinue
        }
    }
    if ($result -like 'Error: *') {
        throw "The gMSA test on $($Context.ComputerName) failed: $($result.Substring(7))"
    }
    $result -eq 'True'
}

function ConvertTo-SqlInstallLdapValue {
    <#
    .SYNOPSIS
        Escapes a value for an LDAP search filter.

    .DESCRIPTION
        Escapes the characters an LDAP filter value must not hold
        literally (RFC 4515): backslash, asterisk, parentheses, and NUL.

    .PARAMETER Value
        Value to escape.

    .EXAMPLE
        ConvertTo-SqlInstallLdapValue -Value 'MSSQLSvc/SQL01.contoso.com:1433'
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Value
    )

    $Value -replace '\\', '\5c' -replace '\*', '\2a' -replace '\(', '\28' -replace '\)', '\29' -replace "`0", '\00'
}

function Get-SqlInstallDomainPath {
    <#
    .SYNOPSIS
        Returns the distinguished name of a DNS domain name.

    .PARAMETER Domain
        DNS name of the domain, such as contoso.com.

    .EXAMPLE
        Get-SqlInstallDomainPath -Domain 'contoso.com'

        Returns DC=contoso,DC=com.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Domain
    )

    (@($Domain.Trim('.').Split('.') | ForEach-Object -Process { "DC=$_" }) -join ',')
}

function Get-SqlInstallDirectoryEntry {
    <#
    .SYNOPSIS
        Opens an LDAP entry of the definition's domain from the run host.

    .DESCRIPTION
        Binds as the run identity, or with the -Credential of the run. The
        caller disposes the entry.

    .PARAMETER Context
        Run context of the node.

    .PARAMETER DistinguishedName
        Object to open; empty opens the domain.

    .EXAMPLE
        Get-SqlInstallDirectoryEntry -Context $Context -DistinguishedName 'CN=sqlsvc,CN=Managed Service Accounts,DC=contoso,DC=com'
    #>
    [CmdletBinding()]
    [OutputType([System.DirectoryServices.DirectoryEntry])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context,

        [Parameter()]
        [string]
        $DistinguishedName
    )

    $path = "LDAP://$($Context.Settings['domain'])"
    if ($DistinguishedName) {
        $path = "$path/$DistinguishedName"
    }
    if ($Context.Credential) {
        return [System.DirectoryServices.DirectoryEntry]::new($path, $Context.Credential.UserName, $Context.Credential.GetNetworkCredential().Password)
    }
    [System.DirectoryServices.DirectoryEntry]::new($path)
}

function Search-SqlInstallDirectory {
    <#
    .SYNOPSIS
        Searches the definition's domain over LDAP from the run host.

    .DESCRIPTION
        Runs the filter below the domain as the run identity, or with the
        -Credential of the run, and returns one object per entry with the
        requested properties, each as an array of its values, plus the
        distinguished name. Reading needs no rights beyond a domain account.

    .PARAMETER Context
        Run context of the node.

    .PARAMETER Filter
        LDAP filter; escape values with ConvertTo-SqlInstallLdapValue.

    .PARAMETER Property
        Attributes to read.

    .EXAMPLE
        Search-SqlInstallDirectory -Context $Context -Filter '(sAMAccountName=sqlsvc$)' -Property 'objectSid'
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Filter,

        [Parameter()]
        [string[]]
        $Property = @()
    )

    $root = Get-SqlInstallDirectoryEntry -Context $Context
    $searcher = [System.DirectoryServices.DirectorySearcher]::new($root, $Filter, [string[]](@($Property) + 'distinguishedName'))
    $searcher.PageSize = 500
    try {
        foreach ($entry in $searcher.FindAll()) {
            $record = [ordered]@{ DistinguishedName = [string]@($entry.Properties['distinguishedname'])[0] }
            foreach ($name in $Property) {
                $record[$name] = [object[]]@($entry.Properties[$name.ToLowerInvariant()])
            }
            [pscustomobject]$record
        }
    }
    finally {
        $searcher.Dispose()
        $root.Dispose()
    }
}

function Get-SqlInstallMediaPath {
    <#
    .SYNOPSIS
        Returns the setup and update folders that setup uses on the node.

    .DESCRIPTION
        In media mode Copy the folders are below C:\SqlInstallWizard\Media on
        the node; otherwise setup reads the shares directly.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        (Get-SqlInstallMediaPath -Context $Context).Setup
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $settings = $Context.Settings
    if ($settings['mediaMode'] -ceq 'Copy') {
        $versionRoot = Join-Path -Path $Context.NodeMediaRoot -ChildPath "SQL$($Context.SqlVersion)"
        @{
            Setup   = Join-Path -Path $versionRoot -ChildPath 'Setup'
            Updates = if ($settings['updatePath']) { Join-Path -Path $versionRoot -ChildPath 'Updates' } else { $null }
        }
    }
    else {
        @{
            Setup   = [string]$settings['mediaPath']
            Updates = if ($settings['updatePath']) { [string]$settings['updatePath'] } else { $null }
        }
    }
}

function ConvertTo-SqlInstallSetupIni {
    <#
    .SYNOPSIS
        Renders SQL Server setup options as the text of a configuration file.

    .DESCRIPTION
        Writes the [OPTIONS] section with one KEY="value" line per option, in
        the given order. A list becomes space-separated quoted values, as
        SQLSYSADMINACCOUNTS expects. Setup's file format has no escape for a
        double quote, so a value with a double quote or a control character
        is refused.

    .PARAMETER Option
        Ordered setup options, for example ACTION = 'Install'.

    .EXAMPLE
        ConvertTo-SqlInstallSetupIni -Option ([ordered]@{ ACTION = 'Install'; FEATURES = 'SQLENGINE' })
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Option
    )

    $quote = {
        param ([string]$Key, [string]$Value)
        if ($Value -match '["\x00-\x1F]') {
            throw "The setup option $Key contains a double quote or a control character, which SQL Server setup's configuration file cannot hold."
        }
        '"' + $Value + '"'
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('[OPTIONS]')
    foreach ($key in $Option.Keys) {
        $value = $Option[$key]
        $text = if ($value -is [System.Collections.IEnumerable] -and $value -isnot [string]) {
            (@($value) | ForEach-Object -Process { & $quote $key ([string]$_) }) -join ' '
        }
        else {
            & $quote $key ([string]$value)
        }
        $lines.Add("$key=$text")
    }
    ($lines -join "`r`n") + "`r`n"
}

function Invoke-SqlInstallSetup {
    <#
    .SYNOPSIS
        Runs SQL Server setup on the node as SYSTEM and returns its exit code.

    .DESCRIPTION
        Setup started in a WinRM session cannot reach Active Directory with
        the user's credentials (double hop), so it fails to validate gMSAs and
        groups with "Access is denied". This function writes the
        configuration file to a folder only SYSTEM and administrators can
        read, runs setup.exe as SYSTEM in a scheduled task, which acts as the
        computer account in Active Directory and on the media share, deletes
        the configuration file right after setup, and returns the exit code
        and the exit message of Summary.txt. No credential is delegated and
        CredSSP stays off. Waits at most SqlInstall.Setup.TimeoutMinutes.

    .PARAMETER Context
        Run context of the node.

    .PARAMETER Option
        Ordered setup options for the configuration file.

    .EXAMPLE
        Invoke-SqlInstallSetup -Context $Context -Option $option
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Option
    )

    $iniText = ConvertTo-SqlInstallSetupIni -Option $Option
    $setupPath = Join-Path -Path (Get-SqlInstallMediaPath -Context $Context).Setup -ChildPath 'setup.exe'
    $logFolder = @{ '2017' = '140'; '2019' = '150'; '2022' = '160'; '2025' = '170' }[$Context.SqlVersion]
    $timeoutMinutes = [int](Get-PSFConfigValue -FullName 'SqlInstall.Setup.TimeoutMinutes')

    Invoke-Command -Session $Context.Session -ErrorAction Stop -ArgumentList $iniText, $setupPath, $logFolder, $timeoutMinutes -ScriptBlock {
        param ($IniText, $SetupPath, $LogFolder, $TimeoutMinutes)
        $taskName = 'SqlInstallWizard-Setup'
        $workPath = Join-Path -Path $env:ProgramData -ChildPath 'SqlInstallWizard\Setup'
        $iniPath = Join-Path -Path $workPath -ChildPath 'ConfigurationFile.ini'
        $resultPath = Join-Path -Path $workPath -ChildPath 'setup-result.txt'

        # The configuration file can hold service passwords: only SYSTEM and administrators may read the folder.
        $null = New-Item -Path $workPath -ItemType Directory -Force
        $acl = New-Object -TypeName System.Security.AccessControl.DirectorySecurity
        $acl.SetAccessRuleProtection($true, $false)
        foreach ($sid in 'S-1-5-18', 'S-1-5-32-544') {
            $identity = New-Object -TypeName System.Security.Principal.SecurityIdentifier -ArgumentList $sid
            $acl.AddAccessRule((New-Object -TypeName System.Security.AccessControl.FileSystemAccessRule -ArgumentList $identity, 'FullControl', 'ContainerInherit, ObjectInherit', 'None', 'Allow'))
        }
        Set-Acl -LiteralPath $workPath -AclObject $acl
        Remove-Item -LiteralPath $resultPath -Force -ErrorAction SilentlyContinue
        [System.IO.File]::WriteAllText($iniPath, $IniText, [System.Text.Encoding]::Unicode)

        $wrapper = @"
try {
    `$process = Start-Process -FilePath '$($SetupPath.Replace("'", "''"))' -ArgumentList '/ConfigurationFile="$iniPath"' -Wait -PassThru -WindowStyle Hidden
    `$result = [string]`$process.ExitCode
}
catch {
    `$result = 'Error: ' + `$_.Exception.Message
}
finally {
    Remove-Item -LiteralPath '$iniPath' -Force -ErrorAction SilentlyContinue
}
Set-Content -LiteralPath '$resultPath' -Value `$result
"@
        $encoded = [System.Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($wrapper))
        $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -NonInteractive -EncodedCommand $encoded"
        $taskSettings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Minutes ($TimeoutMinutes + 5))
        $null = Register-ScheduledTask -TaskName $taskName -Action $action -Settings $taskSettings -User 'NT AUTHORITY\SYSTEM' -RunLevel Highest -Force
        try {
            Start-ScheduledTask -TaskName $taskName
            $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
            while (-not (Test-Path -LiteralPath $resultPath) -and (Get-Date) -lt $deadline) {
                Start-Sleep -Seconds 10
            }
            if (-not (Test-Path -LiteralPath $resultPath)) {
                Stop-ScheduledTask -TaskName $taskName
                throw "SQL Server setup did not finish within $TimeoutMinutes minutes."
            }

            $summaryPath = "C:\Program Files\Microsoft SQL Server\$LogFolder\Setup Bootstrap\Log\Summary.txt"
            $exitMessage = $null
            if (Test-Path -LiteralPath $summaryPath) {
                $match = Select-String -LiteralPath $summaryPath -Pattern '^\s*Exit message:\s*(.+)$' | Select-Object -First 1
                if ($match) {
                    $exitMessage = $match.Matches[0].Groups[1].Value.Trim()
                }
            }
            [pscustomobject]@{
                Result      = (Get-Content -LiteralPath $resultPath -Raw).Trim()
                ExitMessage = $exitMessage
                SummaryPath = $summaryPath
            }
        }
        finally {
            Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
            Remove-Item -LiteralPath $iniPath, $resultPath -Force -ErrorAction SilentlyContinue
        }
    }
}

function Invoke-SqlInstallSystemCommand {
    <#
    .SYNOPSIS
        Runs a program on the node as SYSTEM and returns its exit code.

    .DESCRIPTION
        A program started in a WinRM session cannot read a share with the
        user's credentials (double hop). This function runs it as SYSTEM in a
        scheduled task instead, which reads shares as the computer account,
        as Invoke-SqlInstallSetup does for SQL Server setup. It waits until
        the program ends or the timeout passes, removes the task, and
        returns the exit code. The command line must hold no secret: the
        task definition is readable by administrators of the node.

    .PARAMETER Context
        Run context of the node.

    .PARAMETER Name
        Short name for the task and its result file, for example Ssms.

    .PARAMETER FilePath
        Program to run, for example a UNC path on the media share.

    .PARAMETER ArgumentList
        Command line arguments of the program, as one string.

    .PARAMETER TimeoutMinutes
        Minutes to wait before the task is stopped and the function throws.

    .EXAMPLE
        Invoke-SqlInstallSystemCommand -Context $Context -Name 'Ssms' -FilePath '\\fs\media\SSMS\vs_SSMS.exe' -ArgumentList '--noWeb --quiet --wait' -TimeoutMinutes 60
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Za-z0-9]+$')]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [string]
        $FilePath,

        [Parameter()]
        [string]
        $ArgumentList = '',

        [Parameter(Mandatory)]
        [ValidateRange(1, 1440)]
        [int]
        $TimeoutMinutes
    )

    $result = Invoke-Command -Session $Context.Session -ErrorAction Stop -ArgumentList $Name, $FilePath, $ArgumentList, $TimeoutMinutes -ScriptBlock {
        param ($Name, $FilePath, $ArgumentList, $TimeoutMinutes)
        $taskName = "SqlInstallWizard-$Name"
        $workPath = Join-Path -Path $env:ProgramData -ChildPath 'SqlInstallWizard\Tasks'
        $resultPath = Join-Path -Path $workPath -ChildPath "$Name-result.txt"
        $null = New-Item -Path $workPath -ItemType Directory -Force
        Remove-Item -LiteralPath $resultPath -Force -ErrorAction SilentlyContinue
        $quote = { param ([string]$Text) "'" + $Text.Replace("'", "''") + "'" }
        $argumentPart = if ($ArgumentList) { " -ArgumentList $(& $quote $ArgumentList)" } else { '' }
        $wrapper = @"
try {
    `$process = Start-Process -FilePath $(& $quote $FilePath)$argumentPart -Wait -PassThru -WindowStyle Hidden
    `$result = [string]`$process.ExitCode
}
catch {
    `$result = 'Error: ' + `$_.Exception.Message
}
Set-Content -LiteralPath $(& $quote $resultPath) -Value `$result
"@
        $encoded = [System.Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($wrapper))
        $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -NonInteractive -EncodedCommand $encoded"
        $taskSettings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Minutes ($TimeoutMinutes + 5))
        $null = Register-ScheduledTask -TaskName $taskName -Action $action -Settings $taskSettings -User 'NT AUTHORITY\SYSTEM' -RunLevel Highest -Force
        try {
            Start-ScheduledTask -TaskName $taskName
            $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
            while (-not (Test-Path -LiteralPath $resultPath) -and (Get-Date) -lt $deadline) {
                Start-Sleep -Seconds 10
            }
            if (-not (Test-Path -LiteralPath $resultPath)) {
                Stop-ScheduledTask -TaskName $taskName
                return "Timeout"
            }
            (Get-Content -LiteralPath $resultPath -Raw).Trim()
        }
        finally {
            Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $resultPath -Force -ErrorAction SilentlyContinue
        }
    }

    $text = [string]$result
    if ($text -ceq 'Timeout') {
        throw "$FilePath did not finish within $TimeoutMinutes minutes on $($Context.ComputerName)."
    }
    if ($text -notmatch '^-?\d+$') {
        throw "$FilePath could not be started on $($Context.ComputerName): $text"
    }
    [int]$text
}

function Connect-SqlInstallInstance {
    <#
    .SYNOPSIS
        Opens an encrypted SMO connection to the instance for SQL-level commands.

    .DESCRIPTION
        Connects to SqlConnection (NODE,port). dbatools encrypts connections
        and validates the server certificate by default. Without a configured
        TLS certificate (tlsThumbprint), SQL Server only has its self-signed
        certificate, which no client can validate, so this connection trusts
        it while staying encrypted. With a tlsThumbprint the certificate is
        validated. The trust applies to this connection only, never to the
        dbatools defaults of the process.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-DbaSpConfigure -SqlInstance (Connect-SqlInstallInstance -Context $Context)
    #>
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $trustCertificate = [string]::IsNullOrEmpty([string]$Context.Settings['tlsThumbprint'])
    Connect-DbaInstance -SqlInstance $Context.SqlConnection -TrustServerCertificate:$trustCertificate
}

function Get-SqlInstallSourceFileHash {
    <#
    .SYNOPSIS
        Returns relative path and SHA-256 of every file below a folder on the run host.

    .PARAMETER Path
        Folder on the run host or a share.

    .EXAMPLE
        Get-SqlInstallSourceFileHash -Path \\fileserver\media\SQL2022
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [string]
        $Path
    )

    $rootPath = $Path.TrimEnd('\')
    $hashes = @{}
    foreach ($file in Get-ChildItem -LiteralPath $rootPath -Recurse -File -ErrorAction Stop) {
        $hashes[$file.FullName.Substring($rootPath.Length + 1)] = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    }
    $hashes
}

function Get-SqlInstallNodeFileHash {
    <#
    .SYNOPSIS
        Returns relative path and SHA-256 of every file below a folder on the node.

    .PARAMETER Context
        Run context of the node.

    .PARAMETER Path
        Folder on the node.

    .EXAMPLE
        Get-SqlInstallNodeFileHash -Context $Context -Path C:\SqlInstallWizard\Media\SQL2022\Setup
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [string]
        $Path
    )

    $pairs = Invoke-Command -Session $Context.Session -ErrorAction Stop -ArgumentList $Path -ScriptBlock {
        param ($RootPath)
        if (Test-Path -LiteralPath $RootPath -PathType Container) {
            foreach ($file in Get-ChildItem -LiteralPath $RootPath -Recurse -File) {
                [pscustomobject]@{
                    Path = $file.FullName.Substring($RootPath.TrimEnd('\').Length + 1)
                    Hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
                }
            }
        }
    }

    $hashes = @{}
    foreach ($pair in $pairs) {
        $hashes[$pair.Path] = $pair.Hash
    }
    $hashes
}

function Copy-SqlInstallMedia {
    <#
    .SYNOPSIS
        Copies a media folder from the run host to the node over the WinRM session.

    .PARAMETER Context
        Run context of the node.

    .PARAMETER Source
        Folder on the run host or a share.

    .PARAMETER Destination
        Folder on the node.

    .EXAMPLE
        Copy-SqlInstallMedia -Context $Context -Source \\fs\SQL2022 -Destination C:\SqlInstallWizard\Media\SQL2022\Setup
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [string]
        $Source,

        [Parameter(Mandatory)]
        [string]
        $Destination
    )

    Invoke-Command -Session $Context.Session -ErrorAction Stop -ArgumentList $Destination -ScriptBlock {
        param ($TargetPath)
        $null = New-Item -Path $TargetPath -ItemType Directory -Force
    }
    Copy-Item -Path (Join-Path -Path $Source -ChildPath '*') -Destination $Destination -ToSession $Context.Session -Recurse -Force -ErrorAction Stop
}

function Get-SqlInstallSqlService {
    <#
    .SYNOPSIS
        Returns the engine service of the instance on the node, or nothing.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlInstallSqlService -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    Invoke-Command -Session $Context.Session -ErrorAction Stop -ArgumentList ([string]$Context.Settings['instanceName']) -ScriptBlock {
        param ($InstanceName)
        $serviceName = if ($InstanceName -eq 'MSSQLSERVER') { 'MSSQLSERVER' } else { 'MSSQL$' + $InstanceName }
        $service = Get-Service -Name $serviceName -ErrorAction SilentlyContinue
        if ($service) {
            [pscustomobject]@{ Name = $service.Name; Status = [string]$service.Status }
        }
    }
}

function Get-SqlInstallTcpPort {
    <#
    .SYNOPSIS
        Reads the static and dynamic TCP ports of the instance from the node registry.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        (Get-SqlInstallTcpPort -Context $Context).TcpPort
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    Invoke-Command -Session $Context.Session -ErrorAction Stop -ArgumentList ([string]$Context.Settings['instanceName']) -ScriptBlock {
        param ($InstanceName)
        $instanceId = (Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\Instance Names\SQL' -ErrorAction SilentlyContinue).$InstanceName
        if ($instanceId) {
            $ipAll = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\$instanceId\MSSQLServer\SuperSocketNetLib\Tcp\IPAll"
            [pscustomobject]@{ TcpPort = [string]$ipAll.TcpPort; TcpDynamicPorts = [string]$ipAll.TcpDynamicPorts }
        }
    }
}

#endregion

#region Run

function Get-SqlInstallInstanceName {
    <#
    .SYNOPSIS
        Returns the instance name for computer-level commands and the address for SQL connections.

    .DESCRIPTION
        SqlInstance is NODE for the default instance and NODE\NAME for a
        named one. SqlConnection is NODE,port, which reaches the instance
        even on a non-default port without SQL Server Browser.

    .PARAMETER ComputerName
        Node name.

    .PARAMETER Settings
        Effective settings of the node.

    .EXAMPLE
        Get-SqlInstallInstanceName -ComputerName SQL1 -Settings $node.Settings
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [string]
        $ComputerName,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Settings
    )

    [pscustomobject]@{
        SqlInstance   = if ($Settings['instanceName'] -eq 'MSSQLSERVER') { $ComputerName } else { "$ComputerName\$($Settings['instanceName'])" }
        SqlConnection = "$ComputerName,$($Settings['tcpPort'])"
    }
}

function Initialize-SqlInstallContext {
    <#
    .SYNOPSIS
        Creates the run context that every step receives.

    .PARAMETER Package
        Package from Import-SqlInstallPackage.

    .PARAMETER Node
        Node data from Nodes/<ComputerName>.psd1.

    .PARAMETER Secrets
        Credentials from Resolve-SqlInstallSecret.

    .PARAMETER Credential
        WinRM credential; the run identity when omitted.

    .PARAMETER Session
        Open WinRM session to the node.

    .PARAMETER State
        Checkpoint state of the node.

    .EXAMPLE
        Initialize-SqlInstallContext -Package $package -Node $node -Secrets $secrets -Session $session -State $state
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Package,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Node,

        [Parameter(Mandatory)]
        [System.Object]
        $Secrets,

        [Parameter()]
        [pscredential]
        $Credential,

        [Parameter()]
        [System.Object]
        $Session,

        [Parameter(Mandatory)]
        [hashtable]
        $State
    )

    $names = Get-SqlInstallInstanceName -ComputerName $Node['ComputerName'] -Settings $Node['Settings']
    # The first node runs the FirstNode and Cluster steps; it is the node with the lowest NodeOrder of the package.
    $packageNodes = @($Package.PSObject.Properties['Nodes'] | ForEach-Object -Process { $_.Value } | Where-Object -FilterScript { $_ -is [System.Collections.IDictionary] })
    $orderedNodes = @($packageNodes | Sort-Object -Property { [int]$_['NodeOrder'] }, { [string]$_['ComputerName'] })
    $firstNode = if ($orderedNodes.Count -gt 0) { [string]$orderedNodes[0]['ComputerName'] } else { [string]$Node['ComputerName'] }
    # A step that runs once for all nodes, such as GmsaAccount, needs the names of every node of the package.
    $nodeNames = if ($orderedNodes.Count -gt 0) { [string[]]@($orderedNodes | ForEach-Object -Process { [string]$_['ComputerName'] }) } else { [string[]]@([string]$Node['ComputerName']) }
    [pscustomobject]@{
        PSTypeName    = 'SqlInstall.Context'
        ComputerName  = [string]$Node['ComputerName']
        FirstNode     = $firstNode
        NodeNames     = $nodeNames
        Settings      = $Node['Settings']
        Origin        = $Node['Origin']
        Facts         = $Node['Facts']
        SqlVersion    = [string]$Package.Definition['SqlVersion']
        Topology      = [string]$Package.Definition['Topology']
        SqlInstance   = $names.SqlInstance
        SqlConnection = $names.SqlConnection
        NodeMediaRoot = [string](Get-PSFConfigValue -FullName 'SqlInstall.Node.MediaRoot')
        PackageRoot   = $script:PackageRoot
        Session       = $Session
        Credential    = $Credential
        Secrets       = $Secrets
        State         = $State
        Cache         = @{}
        Parameters    = @{}
    }
}

function Get-SqlInstallRequestText {
    <#
    .SYNOPSIS
        Fills the RequestTemplate of a step for one node.

    .DESCRIPTION
        A built-in step may define Get-SqlStep<Name>Request, which words the
        request from the state it finds; its text is used when it returns
        one. Otherwise replaces {ComputerName}, {<parameter name>}, and
        {<setting name>} in the RequestTemplate with the node's values; a
        list is joined with commas. A placeholder without a value stays as
        it is.

    .PARAMETER Step
        Step from Get-SqlInstallStep.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlInstallRequestText -Step $step -Context $context
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Step,

        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    # A built-in step words its request from the state it finds, for example the SPNs that are still missing.
    $requestCommand = "Get-SqlStep$($Step.Name)Request"
    if (Get-Command -Name $requestCommand -ErrorAction SilentlyContinue) {
        $text = [string](& $requestCommand -Context $Context)
        if (-not [string]::IsNullOrWhiteSpace($text)) {
            return $text
        }
    }
    $template = [string]$Step.RequestTemplate
    if ([string]::IsNullOrWhiteSpace($template)) {
        return "Bring step $($Step.Name) into its desired state on $($Context.ComputerName)."
    }
    [regex]::Replace($template, '\{([A-Za-z][A-Za-z0-9]*)\}', {
            param ($match)
            $name = $match.Groups[1].Value
            $value = if ($name -ceq 'ComputerName') {
                $Context.ComputerName
            }
            elseif ($Step.Parameters -is [System.Collections.IDictionary] -and $Step.Parameters.Contains($name)) {
                $Step.Parameters[$name]
            }
            elseif ($Context.Settings -is [System.Collections.IDictionary] -and $Context.Settings.Contains($name)) {
                $Context.Settings[$name]
            }
            if ($null -eq $value -or "$value" -eq '') { $match.Value } else { @($value) -join ', ' }
        })
}

function Get-SqlInstallCheckpoint {
    <#
    .SYNOPSIS
        Reads the checkpoint of a node, or starts a new one.

    .DESCRIPTION
        A checkpoint resumes only an unfinished run of the same package
        content, one that stopped without a result (for example because the
        run host restarted). After a completed or a failed run, or for other
        content, every step is tested again: the node may have been fixed or
        restored since. A failed run of the same content still passes on a
        pending SQL Server service restart.

    .PARAMETER Path
        Checkpoint file of the node.

    .PARAMETER ContentHash
        Content hash of the package.

    .EXAMPLE
        Get-SqlInstallCheckpoint -Path $statePath -ContentHash $package.ContentHash
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [string]
        $Path,

        [Parameter(Mandatory)]
        [string]
        $ContentHash
    )

    $state = @{
        ContentHash       = $ContentHash
        Status            = 'InProgress'
        CompletedSteps    = [System.Collections.Generic.List[string]]::new()
        RestartSqlService = $false
        Resumed           = $false
    }

    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        $saved = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable
        if ($saved['ContentHash'] -eq $ContentHash -and $saved['Status'] -eq 'InProgress') {
            foreach ($stepName in @($saved['CompletedSteps'])) {
                if ($stepName) {
                    $state.CompletedSteps.Add([string]$stepName)
                }
            }
            $state.RestartSqlService = [bool]$saved['RestartSqlService']
            $state.Resumed = $true
        }
        elseif ($saved['ContentHash'] -eq $ContentHash -and $saved['Status'] -eq 'Failed') {
            $state.RestartSqlService = [bool]$saved['RestartSqlService']
        }
    }
    $state
}

function Save-SqlInstallCheckpoint {
    <#
    .SYNOPSIS
        Writes the checkpoint of a node atomically.

    .PARAMETER Path
        Checkpoint file of the node.

    .PARAMETER State
        Checkpoint state to write.

    .EXAMPLE
        Save-SqlInstallCheckpoint -Path $statePath -State $state
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]
        $Path,

        [Parameter(Mandatory)]
        [hashtable]
        $State
    )

    $null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($Path))
    $data = [ordered]@{
        ContentHash       = $State.ContentHash
        Status            = $State.Status
        CompletedSteps    = @($State.CompletedSteps)
        RestartSqlService = [bool]$State.RestartSqlService
    }
    $temporaryPath = "$Path.tmp"
    [System.IO.File]::WriteAllText($temporaryPath, (ConvertTo-Json -InputObject $data -Depth 4))
    [System.IO.File]::Move($temporaryPath, $Path, $true)
}

function Open-SqlInstallLog {
    <#
    .SYNOPSIS
        Starts the PSFramework logfile instances of a run.

    .DESCRIPTION
        Starts one instance that writes every message of this module to
        run-<RunId>.jsonl and one per node that writes the messages tagged
        with the node name to <ComputerName>.jsonl, all as JSON lines with
        UTC ISO 8601 times. PSFramework collects messages from every thread
        job of the process, so parallel nodes log safely. Returns the
        instance names for Close-SqlInstallLog.

    .PARAMETER LogRoot
        Logs folder of the run.

    .PARAMETER ComputerName
        Nodes of the run.

    .PARAMETER RunId
        Identifier of the run, part of the file and instance names.

    .EXAMPLE
        $instances = Open-SqlInstallLog -LogRoot $logRoot -ComputerName SQL1, SQL2 -RunId 20261213-120000
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [string]
        $LogRoot,

        [Parameter(Mandatory)]
        [string[]]
        $ComputerName,

        [Parameter(Mandatory)]
        [string]
        $RunId
    )

    $null = [System.IO.Directory]::CreateDirectory($LogRoot)
    $common = @{
        Name           = 'logfile'
        FileType       = 'Json'
        JsonCompress   = $true
        JsonNoComma    = $true
        UTC            = $true
        TimeFormat     = 'yyyy-MM-ddTHH:mm:ss.fffZ'
        Headers        = @('Timestamp', 'Level', 'Message', 'Tags', 'Data', 'FunctionName')
        IncludeModules = @('SqlInstall')
        Enabled        = $true
        Wait           = $true
    }

    $runInstance = "SqlInstall-$RunId-run"
    Set-PSFLoggingProvider @common -InstanceName $runInstance -FilePath (Join-Path -Path $LogRoot -ChildPath "run-$RunId.jsonl")
    $runInstance

    foreach ($name in $ComputerName) {
        $nodeInstance = "SqlInstall-$RunId-$name"
        Set-PSFLoggingProvider @common -InstanceName $nodeInstance -FilePath (Join-Path -Path $LogRoot -ChildPath "$name.jsonl") -IncludeTags $name
        $nodeInstance
    }
}

function Close-SqlInstallLog {
    <#
    .SYNOPSIS
        Flushes and stops the logfile instances of a run.

    .DESCRIPTION
        Waits until PSFramework has written every queued message, disables
        the instances, and waits up to 30 seconds until their files are
        closed, so the log scan and a cleanup can read and delete them.

    .PARAMETER InstanceName
        Instance names from Open-SqlInstallLog.

    .PARAMETER LogRoot
        Logs folder of the run.

    .EXAMPLE
        Close-SqlInstallLog -InstanceName $instances -LogRoot $logRoot
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]]
        $InstanceName,

        [Parameter(Mandatory)]
        [string]
        $LogRoot
    )

    Wait-PSFMessage
    foreach ($name in $InstanceName) {
        Set-PSFLoggingProvider -Name 'logfile' -InstanceName $name -Enabled $false
    }
    Wait-PSFMessage

    $deadline = [datetime]::UtcNow.AddSeconds(30)
    foreach ($file in Get-ChildItem -LiteralPath $LogRoot -Filter '*.jsonl' -File -ErrorAction SilentlyContinue) {
        while ([datetime]::UtcNow -lt $deadline) {
            try {
                [System.IO.File]::Open($file.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None).Dispose()
                break
            }
            catch {
                Start-Sleep -Milliseconds 250
            }
        }
    }
}

function Invoke-SqlInstallStep {
    <#
    .SYNOPSIS
        Runs one step on one node: test, and set only when the test fails.

    .DESCRIPTION
        Skips a step whose Test-SqlStep<Name>Applicable function returns
        false, and a FirstNode or Cluster step on every node but the first.
        Calls Set-SqlStep<Name> only when Test-SqlStep<Name> returns false,
        the step runs in the mode Execute, and -WhatIf is not set; restarts
        the node when the step needs it, and tests again to prove the
        desired state. In the modes Verify and Handoff only the test runs: a
        missing state fails the step, in Handoff with the filled request
        for the owner team. The step's parameter values are in
        Context.Parameters while it runs. Never throws; a failure is
        returned as the status Failed.

        A step may define Get-SqlStep<Name>Report, which returns a line about
        the node, such as the installed SSMS version, as a string or as a
        hashtable with Text and Attention. The result carries it as Report
        and Attention whatever the status, also NotApplicable, so a fact is
        reported without counting as a change.

    .PARAMETER Step
        Step from Get-SqlInstallStep.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Invoke-SqlInstallStep -Step $step -Context $context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Step,

        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $reportCommand = "Get-SqlStep$($Step.Name)Report"
    $newResult = {
        param ([string]$Status, [string]$Message)
        $report = $null
        if ($Status -cne 'Unknown' -and (Get-Command -Name $reportCommand -ErrorAction SilentlyContinue)) {
            try {
                $report = & $reportCommand -Context $Context
            }
            catch {
                $report = @{ Text = "The step could not report: $($_.Exception.Message)"; Attention = $true }
            }
            if ($report -is [string]) {
                $report = @{ Text = $report; Attention = $false }
            }
        }
        [pscustomobject]@{
            PSTypeName = 'SqlInstall.StepResult'
            Step       = $Step.Name
            Phase      = $Step.Phase
            Status     = $Status
            Message    = $Message
            Report     = if ($report) { [string]$report['Text'] } else { $null }
            Attention  = [bool]($report -and $report['Attention'])
            DurationMs = [long]$watch.ElapsedMilliseconds
        }
    }

    $testCommand = "Test-SqlStep$($Step.Name)"
    $setCommand = "Set-SqlStep$($Step.Name)"
    $stepParameters = if ($Step.PSObject.Properties['Parameters'] -and $Step.Parameters -is [System.Collections.IDictionary]) { $Step.Parameters } else { @{} }
    $Context | Add-Member -NotePropertyName 'Parameters' -NotePropertyValue $stepParameters -Force
    $mode = if ($Step.PSObject.Properties['Mode'] -and $Step.Mode) { [string]$Step.Mode } else { 'Execute' }
    $scope = if ($Step.PSObject.Properties['Scope'] -and $Step.Scope) { [string]$Step.Scope } else { 'EveryNode' }
    try {
        if ($scope -cne 'EveryNode' -and $Context.PSObject.Properties['FirstNode'] -and $Context.FirstNode -and $Context.FirstNode -cne $Context.ComputerName) {
            return & $newResult 'NotApplicable' "Runs once, on the first node $($Context.FirstNode)."
        }
        $applicableCommand = "Test-SqlStep$($Step.Name)Applicable"
        if ((Get-Command -Name $applicableCommand -ErrorAction SilentlyContinue) -and -not (& $applicableCommand -Context $Context)) {
            return & $newResult 'NotApplicable' $null
        }

        try {
            $inDesiredState = [bool](& $testCommand -Context $Context)
        }
        catch {
            if ($WhatIfPreference) {
                return & $newResult 'Unknown' "Cannot be tested before the earlier changes are made: $($_.Exception.Message)"
            }
            throw
        }
        if ($inDesiredState) {
            return & $newResult 'NoChange' $null
        }
        $ownerTeam = if ($Step.PSObject.Properties['OwnerTeam'] -and $Step.OwnerTeam) { [string]$Step.OwnerTeam } else { 'SQL' }
        if ($mode -ceq 'Verify') {
            return & $newResult 'Failed' "The step runs in the mode Verify and finds the state missing: the $ownerTeam team provides it. Run the package again when it is there."
        }
        if ($mode -ceq 'Handoff') {
            return & $newResult 'Failed' "Waiting for the $ownerTeam team: $(Get-SqlInstallRequestText -Step $Step -Context $Context) The request is in prerequisites/requests.md. Run the package again when it is done."
        }
        if (-not $PSCmdlet.ShouldProcess($Context.ComputerName, "Run step $($Step.Name)")) {
            return & $newResult 'WouldChange' $null
        }

        $setResult = & $setCommand -Context $Context -Confirm:$false
        if ($setResult -isnot [System.Collections.IDictionary]) {
            $setResult = @{}
        }
        if ($setResult['RestartSqlService']) {
            $Context.State.RestartSqlService = $true
        }
        if ($Step.RequiresReboot -or $setResult['RebootRequired']) {
            Restart-SqlInstallNode -Context $Context -Confirm:$false
        }
        if ($setResult['Status'] -ceq 'Warning') {
            return & $newResult 'Warning' ([string]$setResult['Message'])
        }
        if (-not [bool](& $testCommand -Context $Context)) {
            return & $newResult 'Failed' 'The step ran, but its test still finds a difference on the node.'
        }
        & $newResult 'Changed' ([string]$setResult['Message'])
    }
    catch {
        $message = $_.Exception.Message
        $stepTeam = if ($Step.PSObject.Properties['OwnerTeam'] -and $Step.OwnerTeam) { [string]$Step.OwnerTeam } else { 'SQL' }
        # Plan P46: a team's step that the run identity may not do names the way out, a request for that team.
        if ($mode -ceq 'Execute' -and $stepTeam -cne 'SQL' -and (Test-SqlInstallAccessDenied -ErrorRecord $_)) {
            $message = "$message The run identity lacks the rights of the $stepTeam team for this step: have them delegated to it, or set the team $stepTeam to Handoff in the profile, so the package carries a request and a script for that team."
        }
        & $newResult 'Failed' $message
    }
}

function Test-SqlInstallAccessDenied {
    <#
    .SYNOPSIS
        Tests whether an error is an access denied from Windows or Active Directory.

    .DESCRIPTION
        Walks the exception and its inner exceptions and recognizes an
        UnauthorizedAccessException, an AD access denied, the HRESULT
        0x80070005, and the LDAP result insufficient access rights.

    .PARAMETER ErrorRecord
        Error record of the failed step.

    .EXAMPLE
        Test-SqlInstallAccessDenied -ErrorRecord $_
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Management.Automation.ErrorRecord]
        $ErrorRecord
    )

    $exception = $ErrorRecord.Exception
    while ($exception) {
        if ($exception -is [System.UnauthorizedAccessException] -or $exception.HResult -eq -2147024891 -or
            $exception.GetType().Name -ceq 'ADAccessDeniedException' -or $exception.Message -match 'access (is )?denied|insufficient access rights|INSUFF_ACCESS_RIGHTS') {
            return $true
        }
        $exception = $exception.InnerException
    }
    $false
}

function Invoke-SqlInstallNode {
    <#
    .SYNOPSIS
        Runs every step of the package on one node.

    .DESCRIPTION
        Opens a WinRM session, resumes from the node's checkpoint when an
        earlier run of the same package stopped, and runs the steps in order.
        Stops at the first failed step. Writes one JSON log line per step and
        saves the checkpoint after each step unless -WhatIf is set. Returns a
        summary and never throws.

    .PARAMETER Package
        Package from Import-SqlInstallPackage.

    .PARAMETER Node
        Node data from Nodes/<ComputerName>.psd1.

    .PARAMETER Secrets
        Credentials from Resolve-SqlInstallSecret.

    .PARAMETER Credential
        WinRM credential; the run identity when omitted.

    .PARAMETER RunRoot
        Folder for logs and checkpoints on the run host.

    .EXAMPLE
        Invoke-SqlInstallNode -Package $package -Node $package.Nodes[0] -Secrets $secrets -RunRoot C:\Runs\Payroll
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Package,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Node,

        [Parameter(Mandatory)]
        [System.Object]
        $Secrets,

        [Parameter()]
        [pscredential]
        $Credential,

        [Parameter(Mandatory)]
        [string]
        $RunRoot
    )

    $computerName = [string]$Node['ComputerName']
    $preview = [bool]$WhatIfPreference
    $statePath = Join-Path -Path $RunRoot -ChildPath "state\$computerName.json"
    $results = [System.Collections.Generic.List[object]]::new()
    $status = 'Succeeded'
    $errorMessage = $null
    $context = $null

    $state = Get-SqlInstallCheckpoint -Path $statePath -ContentHash $Package.ContentHash
    try {
        $session = Open-SqlInstallSession -ComputerName $computerName -Credential $Credential -RetryCount 3
        $context = Initialize-SqlInstallContext -Package $Package -Node $Node -Secrets $Secrets -Credential $Credential -Session $session -State $state
        Write-PSFMessage -Level Verbose -Message "[$computerName] Started$(if ($state.Resumed) { ', resuming an interrupted run' })$(if ($preview) { ', preview only' })." -Tag $computerName, 'NodeStart' -Data @{ Event = 'NodeStart'; ComputerName = $computerName; ContentHash = $Package.ContentHash; Preview = $preview; Resumed = $state.Resumed }

        foreach ($step in $Package.Steps) {
            $result = if ($state.CompletedSteps -ccontains $step.Name) {
                [pscustomobject]@{
                    PSTypeName = 'SqlInstall.StepResult'
                    Step       = $step.Name
                    Phase      = $step.Phase
                    Status     = 'Resumed'
                    Message    = 'Completed in an earlier, interrupted run of this package.'
                    Report     = $null
                    Attention  = $false
                    DurationMs = [long]0
                }
            }
            else {
                Invoke-SqlInstallStep -Step $step -Context $context
            }

            $results.Add($result)
            $stepLevel = if ($result.Status -cin 'Failed', 'Warning' -or $result.Attention) { 'Warning' } else { 'Host' }
            $stepMessage = '[{0}] {1}/{2}: {3}{4}{5}' -f $computerName, $result.Phase, $result.Step, $result.Status, $(if ($result.Message) { " - $($result.Message)" }), $(if ($result.Report) { " ($($result.Report))" })
            Write-PSFMessage -Level $stepLevel -Message $stepMessage -Tag $computerName, 'Step' -Data @{ Event = 'Step'; ComputerName = $computerName; Step = $result.Step; Phase = $result.Phase; Mode = $(if ($step.PSObject.Properties['Mode'] -and $step.Mode) { [string]$step.Mode } else { 'Execute' }); Status = $result.Status; Message = $result.Message; Report = $result.Report; Attention = $result.Attention; DurationMs = $result.DurationMs }

            if ($result.Status -ceq 'Failed') {
                $status = 'Failed'
                $errorMessage = "Step $($result.Step) failed: $($result.Message)"
                break
            }
            if (-not $preview -and $result.Status -cne 'Resumed') {
                $state.CompletedSteps.Add($step.Name)
                Save-SqlInstallCheckpoint -Path $statePath -State $state
            }
        }

        if ($status -ceq 'Succeeded' -and -not $preview) {
            $state.Status = 'Completed'
            Save-SqlInstallCheckpoint -Path $statePath -State $state
        }
    }
    catch {
        $status = 'Failed'
        $errorMessage = $_.Exception.Message
    }
    finally {
        # A failed run is finished: the next run tests every step again instead of resuming.
        if ($status -ceq 'Failed' -and -not $preview) {
            $state.Status = 'Failed'
            try {
                Save-SqlInstallCheckpoint -Path $statePath -State $state
            }
            catch {
                Write-PSFMessage -Level Warning -Message "[$computerName] Could not write the checkpoint: $($_.Exception.Message)" -Tag $computerName
            }
        }
        if ($context -and $context.Session) {
            Remove-PSSession -Session $context.Session -ErrorAction SilentlyContinue -WhatIf:$false
        }
    }

    $endLevel = if ($status -ceq 'Succeeded') { 'Verbose' } else { 'Warning' }
    Write-PSFMessage -Level $endLevel -Message "[$computerName] $status$(if ($errorMessage) { ": $errorMessage" })" -Tag $computerName, 'NodeEnd' -Data @{ Event = 'NodeEnd'; ComputerName = $computerName; Status = $status; Error = $errorMessage }
    $changeStatus = if ($preview) { 'WouldChange' } else { 'Changed' }
    [pscustomobject]@{
        PSTypeName   = 'SqlInstall.NodeResult'
        ComputerName = $computerName
        Status       = $status
        Changed      = @($results | Where-Object -FilterScript { $_.Status -ceq $changeStatus -or $_.Status -ceq 'Warning' }).Count
        Error        = $errorMessage
        Steps        = $results.ToArray()
    }
}

function Invoke-SqlInstallPrerequisite {
    <#
    .SYNOPSIS
        Runs the prerequisites stage: tests what other teams provide before anything changes.

    .DESCRIPTION
        Plan P21 and P45. Tests every step that runs in the mode Verify or
        Handoff in the phases PreInstall and Validate on every node, over
        its own WinRM session, and changes nothing. A step that does not
        apply, or that runs once on another node, is left out. A Verify or
        Handoff step of a later phase is not tested here: it waits in its
        place, because its test may need the installed instance. Returns
        one result per node and step with the status Fulfilled, Open (with
        the request for the owner team), or Error. Never throws.

    .PARAMETER Package
        Package from Import-SqlInstallPackage.

    .PARAMETER Node
        Node data of the nodes to check.

    .PARAMETER SecretsByNode
        Credentials from Resolve-SqlInstallSecret per computer name.

    .PARAMETER Credential
        WinRM credential; the run identity when omitted.

    .EXAMPLE
        Invoke-SqlInstallPrerequisite -Package $package -Node $package.Nodes -SecretsByNode $secrets
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Package,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary[]]
        $Node,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $SecretsByNode,

        [Parameter()]
        [pscredential]
        $Credential
    )

    $stageSteps = @($Package.Steps | Where-Object -FilterScript { $_.Mode -cin 'Verify', 'Handoff' -and $_.Phase -cin 'PreInstall', 'Validate' })
    if ($stageSteps.Count -eq 0) {
        return
    }
    $newResult = {
        param ([string]$ComputerName, [object]$Step, [string]$Status, [string]$Message)
        $result = [pscustomobject]@{
            PSTypeName   = 'SqlInstall.PrerequisiteResult'
            ComputerName = $ComputerName
            Step         = if ($Step) { [string]$Step.Name } else { '' }
            OwnerTeam    = if ($Step) { [string]$Step.OwnerTeam } else { '' }
            Mode         = if ($Step) { [string]$Step.Mode } else { '' }
            Status       = $Status
            Message      = $Message
        }
        $level = if ($Status -ceq 'Fulfilled') { 'Host' } else { 'Warning' }
        Write-PSFMessage -Level $level -Message ('Prerequisites  {0}  {1}  {2}{3}' -f $ComputerName, $result.Step, $Status, $(if ($Message) { "  $Message" })) -Tag $ComputerName, 'Prerequisite' -Data @{ Event = 'Prerequisite'; ComputerName = $ComputerName; Step = $result.Step; OwnerTeam = $result.OwnerTeam; Mode = $result.Mode; Status = $Status; Message = $Message }
        $result
    }

    foreach ($nodeData in $Node) {
        $computerName = [string]$nodeData['ComputerName']
        $session = $null
        try {
            $session = Open-SqlInstallSession -ComputerName $computerName -Credential $Credential -RetryCount 3
            $state = @{ ContentHash = $Package.ContentHash; Status = 'InProgress'; CompletedSteps = [System.Collections.Generic.List[string]]::new(); RestartSqlService = $false; Resumed = $false }
            $context = Initialize-SqlInstallContext -Package $Package -Node $nodeData -Secrets $SecretsByNode[$computerName] -Credential $Credential -Session $session -State $state
            foreach ($step in $stageSteps) {
                $context | Add-Member -NotePropertyName 'Parameters' -NotePropertyValue $(if ($step.Parameters -is [System.Collections.IDictionary]) { $step.Parameters } else { @{} }) -Force
                if ($step.Scope -cne 'EveryNode' -and $context.FirstNode -cne $computerName) {
                    continue
                }
                try {
                    $applicableCommand = "Test-SqlStep$($step.Name)Applicable"
                    if ((Get-Command -Name $applicableCommand -ErrorAction SilentlyContinue) -and -not (& $applicableCommand -Context $context)) {
                        continue
                    }
                    if ([bool](& "Test-SqlStep$($step.Name)" -Context $context)) {
                        & $newResult $computerName $step 'Fulfilled' $null
                    }
                    elseif ($step.Mode -ceq 'Handoff') {
                        & $newResult $computerName $step 'Open' "Waiting for the $($step.OwnerTeam) team: $(Get-SqlInstallRequestText -Step $step -Context $context)"
                    }
                    else {
                        & $newResult $computerName $step 'Open' "The step runs in the mode Verify and finds the state missing: the $($step.OwnerTeam) team provides it."
                    }
                }
                catch {
                    & $newResult $computerName $step 'Error' "The check failed: $($_.Exception.Message)"
                }
            }
        }
        catch {
            & $newResult $computerName $null 'Error' "The node could not be checked: $($_.Exception.Message)"
        }
        finally {
            if ($session) {
                Remove-PSSession -Session $session -ErrorAction SilentlyContinue -WhatIf:$false
            }
        }
    }
}

function Invoke-SqlInstallValidation {
    <#
    .SYNOPSIS
        Runs the end-state Pester tests of the package against one node.

    .PARAMETER Package
        Package from Import-SqlInstallPackage.

    .PARAMETER Node
        Node data from Nodes/<ComputerName>.psd1.

    .PARAMETER Credential
        WinRM credential; the run identity when omitted.

    .PARAMETER RunRoot
        Folder for logs and test results on the run host.

    .EXAMPLE
        Invoke-SqlInstallValidation -Package $package -Node $node -RunRoot C:\Runs\Payroll
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Package,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Node,

        [Parameter()]
        [pscredential]
        $Credential,

        [Parameter(Mandatory)]
        [string]
        $RunRoot
    )

    $computerName = [string]$Node['ComputerName']
    $names = Get-SqlInstallInstanceName -ComputerName $computerName -Settings $Node['Settings']
    $data = @{
        ComputerName  = $computerName
        SqlInstance   = $names.SqlInstance
        SqlConnection = $names.SqlConnection
        SqlVersion    = [string]$Package.Definition['SqlVersion']
        Settings      = $Node['Settings']
        Credential    = $Credential
        # Same rule as Connect-SqlInstallInstance: only an instance without its own TLS certificate is trusted.
        TrustServerCertificate = [string]::IsNullOrEmpty([string]$Node['Settings']['tlsThumbprint'])
    }

    $resultPath = Join-Path -Path $RunRoot -ChildPath "tests\$computerName.xml"
    $null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($resultPath))

    $configuration = New-PesterConfiguration
    $configuration.Run.Container = New-PesterContainer -Path (Join-Path -Path $Package.Path -ChildPath 'Tests\SqlServer.Tests.ps1') -Data $data
    $configuration.Run.PassThru = $true
    $configuration.TestResult.Enabled = $true
    $configuration.TestResult.OutputPath = $resultPath
    $configuration.Output.Verbosity = 'Detailed'
    $testRun = Invoke-Pester -Configuration $configuration

    [pscustomobject]@{
        PSTypeName   = 'SqlInstall.ValidationResult'
        ComputerName = $computerName
        Passed       = [int]$testRun.PassedCount
        Failed       = [int]$testRun.FailedCount + [int]$testRun.FailedBlocksCount + [int]$testRun.FailedContainersCount
        ResultPath   = $resultPath
    }
}

function Get-SqlInstallResultKey {
    <#
    .SYNOPSIS
        Reads the key that signs check results from the run host's vault.

    .DESCRIPTION
        Phase 2 WP16 (spec V2): the run host keeps the signing key of its
        profile in the SecretManagement secret named by the setting
        SqlInstall.ResultKeySecret (default SqlWizardResultKey), as PSU
        shows it once: '<key ID>:<key>', for example 'k-7C2E91:...'. A value
        without the key ID is taken as the key alone. Returns nothing when
        SecretManagement or the secret is missing, so the result is written
        unsigned and PSU refuses it with that reason.

    .EXAMPLE
        Get-SqlInstallResultKey

        Returns KeyId, Key (the bytes), and SecretName, or nothing.
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param ()

    $secretName = [string](Get-PSFConfigValue -FullName 'SqlInstall.ResultKeySecret')
    if (-not (Get-Command -Name 'Get-Secret' -ErrorAction SilentlyContinue)) {
        Write-PSFMessage -Level Warning -Message "Microsoft.PowerShell.SecretManagement is not available, so the result is not signed and PSU refuses it. Install it and store the key of the profile as the secret $secretName." -Tag 'Prerequisite', 'Signature'
        return
    }
    try {
        $value = Get-Secret -Name $secretName -AsPlainText -ErrorAction Stop
    }
    catch {
        Write-PSFMessage -Level Warning -Message "The vault has no secret $secretName, so the result is not signed and PSU refuses it. Store the key that PSU showed (<key ID>:<key>): Set-Secret -Name $secretName -SecureStringSecret (Read-Host -Prompt Key -AsSecureString)." -Tag 'Prerequisite', 'Signature'
        return
    }
    $text = ([string]$value).Trim()
    $keyId = ''
    if ($text -match '^(k-[0-9A-Fa-f]{6}):(.+)$') {
        $keyId = 'k-' + $Matches[1].Substring(2).ToUpperInvariant()
        $text = $Matches[2].Trim()
    }
    try {
        $bytes = [System.Convert]::FromBase64String($text)
    }
    catch {
        $bytes = @()
    }
    if ($bytes.Count -ne 32) {
        throw "The secret $secretName holds no signing key of PSU. Store the key that PSU showed (<key ID>:<key>): Set-Secret -Name $secretName -SecureStringSecret (Read-Host -Prompt Key -AsSecureString)."
    }
    [pscustomobject]@{
        PSTypeName = 'SqlInstall.ResultKey'
        KeyId      = $keyId
        Key        = [byte[]]$bytes
        SecretName = $secretName
    }
}

function ConvertTo-SqlInstallCheckResult {
    <#
    .SYNOPSIS
        Builds the signed result file of -CheckOnly.

    .DESCRIPTION
        Phase 2 WP16 (spec V1 to V4, plan P52): the body names the
        definition, version, content hash, when and by whom the result was
        collected, a nonce, and per owner team request of the package its
        request key, team, step, outcome (Fulfilled, Open, Error, or
        NotChecked), and the state each node reported: names and states,
        never a secret. The signature is HMAC-SHA256 over the exact text of
        the body, so PSU checks the bytes it receives. Without a key the
        file is written unsigned.

    .PARAMETER Package
        Package from Import-SqlInstallPackage.

    .PARAMETER Prerequisite
        Results of Invoke-SqlInstallPrerequisite.

    .PARAMETER Request
        Entries of prerequisites/requests.json: requestKey, team, step, and title.

    .PARAMETER ResultKey
        Key from Get-SqlInstallResultKey; the file is unsigned without one.

    .EXAMPLE
        ConvertTo-SqlInstallCheckResult -Package $package -Prerequisite $prerequisites -Request $requests -ResultKey (Get-SqlInstallResultKey)

        Returns Text, Signed, KeyId, and Nonce.
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Package,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Prerequisite,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Request,

        [Parameter()]
        [AllowNull()]
        [System.Object]
        $ResultKey
    )

    $rows = @($Prerequisite | Where-Object -FilterScript { $null -ne $_ })
    $openCount = @($rows | Where-Object -FilterScript { $_.Status -ceq 'Open' }).Count
    $errorCount = @($rows | Where-Object -FilterScript { $_.Status -ceq 'Error' }).Count
    $nonce = [guid]::NewGuid().ToString()
    $requestResults = @(foreach ($entry in @($Request | Where-Object -FilterScript { $null -ne $_ })) {
            $matching = @($rows | Where-Object -FilterScript { $_.Step -ceq [string]$entry.step -and [string]$_.OwnerTeam -ieq [string]$entry.team })
            $outcome = if ($matching.Count -eq 0) { 'NotChecked' }
            elseif (@($matching | Where-Object -FilterScript { $_.Status -ceq 'Error' }).Count -gt 0) { 'Error' }
            elseif (@($matching | Where-Object -FilterScript { $_.Status -ceq 'Open' }).Count -gt 0) { 'Open' }
            else { 'Fulfilled' }
            [ordered]@{
                requestKey = [string]$entry.requestKey
                team       = [string]$entry.team
                step       = [string]$entry.step
                title      = [string]$entry.title
                outcome    = $outcome
                observed   = @($matching | ForEach-Object -Process { [ordered]@{ computerName = [string]$_.ComputerName; status = [string]$_.Status; message = [string]$_.Message } })
            }
        })
    $body = [ordered]@{
        definitionName = [string]$Package.Definition['DefinitionName']
        version        = [int]$Package.Definition['Version']
        contentHash    = [string]$Package.ContentHash
        collectedAt    = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
        collector      = "$([System.Environment]::UserDomainName)\$([System.Environment]::UserName) on $([System.Environment]::MachineName)"
        nonce          = $nonce
        keyId          = if ($ResultKey) { [string]$ResultKey.KeyId } else { '' }
        status         = if ($errorCount -gt 0) { 'Error' } elseif ($openCount -gt 0) { 'Open' } else { 'Fulfilled' }
        requests       = $requestResults
        results        = @($rows | ForEach-Object -Process { [ordered]@{ computerName = $_.ComputerName; step = $_.Step; ownerTeam = $_.OwnerTeam; mode = $_.Mode; status = $_.Status; message = $_.Message } })
    }
    $file = ConvertTo-SqlInstallSignedFile -Format 'SqlWizardCheckResult/1' -Body $body -ResultKey $ResultKey
    [pscustomobject]@{
        PSTypeName = 'SqlInstall.CheckResult'
        Text       = $file.Text
        Signed     = $file.Signed
        KeyId      = [string]$body['keyId']
        Nonce      = $nonce
        Status     = [string]$body['status']
    }
}

function ConvertTo-SqlInstallSignedFile {
    <#
    .SYNOPSIS
        Wraps a body in a result file and signs the exact text of the body.

    .DESCRIPTION
        Phase 2 (spec V1, V2, plan P24, P55): every file PSU accepts from a
        run host has the form {format, signature, body}. The signature is
        HMAC-SHA256 over the body exactly as it stands in the file, indented
        below the field body, so PSU checks the bytes it receives. Without a
        key the file is written with an empty signature, and PSU refuses it.

    .PARAMETER Format
        Format name of the file, such as SqlWizardCheckResult/1.

    .PARAMETER Body
        Ordered body; it is written as JSON.

    .PARAMETER ResultKey
        Key from Get-SqlInstallResultKey; the file is unsigned without one.

    .EXAMPLE
        ConvertTo-SqlInstallSignedFile -Format 'SqlWizardInventory/1' -Body $body -ResultKey $key

        Returns Text and Signed.
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Format,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Body,

        [Parameter()]
        [AllowNull()]
        [System.Object]
        $ResultKey
    )

    # The body is signed as it stands in the file, indented below the field body.
    $bodyText = ((ConvertTo-Json -InputObject $Body -Depth 10) -split '\r?\n') -join "`n  "
    $signature = ''
    if ($ResultKey) {
        $hmac = [System.Security.Cryptography.HMACSHA256]::new([byte[]]$ResultKey.Key)
        try {
            $signature = 'HMACSHA256:' + [System.Convert]::ToHexString($hmac.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($bodyText))).ToLowerInvariant()
        }
        finally {
            $hmac.Dispose()
        }
    }
    [pscustomobject]@{
        PSTypeName = 'SqlInstall.SignedFile'
        Text       = "{`n  `"format`": $(ConvertTo-Json -InputObject $Format),`n  `"signature`": $(ConvertTo-Json -InputObject $signature),`n  `"body`": $bodyText`n}`n"
        Signed     = [bool]$signature
    }
}

function Get-SqlInstallToolVersion {
    <#
    .SYNOPSIS
        Reads the version of a community tool from the start of its marker procedure.

    .DESCRIPTION
        Phase 2 WP17 (plan P55): the maintenance solution names its version in
        the header of dbo.CommandExecute ("Version: 2025-09-21"), sp_WhoIsActive
        in its title line ("Who Is Active? v12.00"), and the First Responder
        Kit in sp_Blitz ("@Version = '8.26'"). Returns an empty string when
        the text names no version, so the tool shows as present without one.

    .PARAMETER Name
        Tool name of the catalog: MaintenanceSolution, WhoIsActive, or FirstResponderKit.

    .PARAMETER Definition
        Start of the procedure text.

    .EXAMPLE
        Get-SqlInstallToolVersion -Name WhoIsActive -Definition $text
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [ValidateSet('MaintenanceSolution', 'WhoIsActive', 'FirstResponderKit')]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Definition
    )

    $pattern = switch ($Name) {
        'MaintenanceSolution' { 'Version:\s*(\d{4}-\d{2}-\d{2})' }
        'WhoIsActive' { 'Who Is Active\?\s*v(\d+(?:\.\d+)*)' }
        'FirstResponderKit' { '@Version\s*=\s*''(\d+(?:\.\d+)*)''' }
    }
    if ($Definition -match $pattern) {
        return $Matches[1]
    }
    ''
}

function Get-SqlInstallNodeInventory {
    <#
    .SYNOPSIS
        Collects the inventory of one node: operating system, SSMS, and SQL Server instances.

    .DESCRIPTION
        Phase 2 WP17 (spec Node inventory, plan P55). Reads, without changing
        anything (V5), the operating system, each SSMS from the uninstall
        keys, and each SQL Server instance from the registry: build, edition,
        and TCP port. Then asks each instance over SQL for its update level
        and the versions of the community tools in master. The instance of
        the package validates its certificate when the package sets a TLS
        certificate; other connections are encrypted and trust the server's
        certificate, as they only read versions. A node or instance the run
        cannot reach is returned with the error, so a gap shows in PSU.
        Returns names and versions only, never a secret (V4).

    .PARAMETER Node
        Node data from Nodes/<ComputerName>.psd1.

    .PARAMETER Credential
        WinRM credential for the node; the run identity when omitted.

    .EXAMPLE
        Get-SqlInstallNodeInventory -Node $package.Nodes[0]
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param (
        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Node,

        [Parameter()]
        [pscredential]
        $Credential
    )

    $computerName = [string]$Node['ComputerName']
    $entry = [ordered]@{ computerName = $computerName; os = ''; osBuild = 0; ssms = @(); instances = @(); error = '' }
    $session = $null
    try {
        $session = Open-SqlInstallSession -ComputerName $computerName -Credential $Credential
        $facts = Invoke-Command -Session $session -ErrorAction Stop -ScriptBlock {
            $os = Get-CimInstance -ClassName Win32_OperatingSystem
            $ssms = @(Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
                    Where-Object -FilterScript { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -match '^(Microsoft )?SQL Server Management Studio( - | )\d' } |
                    ForEach-Object -Process { [string]$_.DisplayVersion })
            $names = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\Instance Names\SQL' -ErrorAction SilentlyContinue
            $instances = @(if ($names) {
                    foreach ($property in $names.PSObject.Properties | Where-Object -FilterScript { $_.Name -notlike 'PS*' }) {
                        $root = "HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\$($property.Value)"
                        $setup = Get-ItemProperty -Path "$root\Setup" -ErrorAction SilentlyContinue
                        $ipAll = Get-ItemProperty -Path "$root\MSSQLServer\SuperSocketNetLib\Tcp\IPAll" -ErrorAction SilentlyContinue
                        [pscustomobject]@{
                            Name    = [string]$property.Name
                            Build   = [string]$(if ($setup.PatchLevel) { $setup.PatchLevel } else { $setup.Version })
                            Edition = [string]$setup.Edition
                            Port    = [string]$(if ($ipAll.TcpPort) { $ipAll.TcpPort } else { $ipAll.TcpDynamicPorts })
                        }
                    }
                })
            [pscustomobject]@{ Os = [string]$os.Caption; OsBuild = [int]$os.BuildNumber; Ssms = $ssms; Instances = $instances }
        }
    }
    catch {
        $entry['error'] = "Not collected: $($_.Exception.Message)"
        return $entry
    }
    finally {
        if ($session) {
            Remove-PSSession -Session $session -ErrorAction SilentlyContinue -WhatIf:$false
        }
    }

    $entry['os'] = [string]$facts.Os
    $entry['osBuild'] = [int]$facts.OsBuild
    $entry['ssms'] = @(foreach ($text in @($facts.Ssms | Where-Object -FilterScript { $_ } | Sort-Object -Unique)) { [ordered]@{ version = [string]$text } })
    $query = @'
SELECT CAST(SERVERPROPERTY('ProductVersion') AS nvarchar(128)) AS Build,
       CAST(SERVERPROPERTY('Edition') AS nvarchar(128)) AS Edition,
       CAST(SERVERPROPERTY('ProductLevel') AS nvarchar(128)) AS ProductLevel,
       CAST(SERVERPROPERTY('ProductUpdateLevel') AS nvarchar(128)) AS UpdateLevel,
       LEFT(OBJECT_DEFINITION(OBJECT_ID(N'dbo.CommandExecute')), 4000) AS MaintenanceSolution,
       LEFT(OBJECT_DEFINITION(OBJECT_ID(N'dbo.sp_WhoIsActive')), 4000) AS WhoIsActive,
       LEFT(OBJECT_DEFINITION(OBJECT_ID(N'dbo.sp_Blitz')), 20000) AS FirstResponderKit;
'@
    $packageInstance = [string]$Node['Settings']['instanceName']
    $entry['instances'] = @(foreach ($instance in @($facts.Instances)) {
            $item = [ordered]@{ name = [string]$instance.Name; build = [string]$instance.Build; edition = [string]$instance.Edition; level = ''; tools = @(); error = '' }
            $isPackageInstance = $instance.Name -ceq $packageInstance
            $port = if ($isPackageInstance -and $Node['Settings']['tcpPort']) { [string]$Node['Settings']['tcpPort'] } else { [string]$instance.Port }
            try {
                if (-not $port) {
                    throw 'The instance has no TCP port in the registry.'
                }
                $trust = -not ($isPackageInstance -and $Node['Settings']['tlsThumbprint'])
                $server = Connect-DbaInstance -SqlInstance "$computerName,$port" -TrustServerCertificate:$trust
                $row = Invoke-DbaQuery -SqlInstance $server -Database master -Query $query -EnableException
                $item['build'] = [string]$row.Build
                $item['edition'] = [string]$row.Edition
                $item['level'] = (@([string]$row.ProductLevel, [string]$row.UpdateLevel | Where-Object -FilterScript { $_ -and $_ -notmatch '^\s*$' }) -join '-')
                $item['tools'] = @(foreach ($tool in 'MaintenanceSolution', 'WhoIsActive', 'FirstResponderKit') {
                        $text = $row.$tool
                        if ($null -ne $text -and $text -isnot [System.DBNull]) {
                            [ordered]@{ name = $tool; version = (Get-SqlInstallToolVersion -Name $tool -Definition ([string]$text)) }
                        }
                    })
            }
            catch {
                $item['error'] = "SQL query failed: $($_.Exception.Message)"
            }
            $item
        })
    $entry
}

function ConvertTo-SqlInstallInventory {
    <#
    .SYNOPSIS
        Builds the signed inventory file of a run.

    .DESCRIPTION
        Phase 2 WP17 (spec Node inventory, V1 to V4, plan P25, P55): the body
        names the definition, version, content hash, when and by whom the
        inventory was collected, a nonce, the key ID, and one entry per node
        from Get-SqlInstallNodeInventory. It is signed like a check result,
        so PSU checks it the same way (V3).

    .PARAMETER Package
        Package from Import-SqlInstallPackage.

    .PARAMETER Inventory
        Node entries from Get-SqlInstallNodeInventory.

    .PARAMETER ResultKey
        Key from Get-SqlInstallResultKey; the file is unsigned without one.

    .EXAMPLE
        ConvertTo-SqlInstallInventory -Package $package -Inventory $entries -ResultKey (Get-SqlInstallResultKey)

        Returns Text, Signed, KeyId, and Nonce.
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Package,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Inventory,

        [Parameter()]
        [AllowNull()]
        [System.Object]
        $ResultKey
    )

    $nonce = [guid]::NewGuid().ToString()
    $body = [ordered]@{
        definitionName = [string]$Package.Definition['DefinitionName']
        version        = [int]$Package.Definition['Version']
        contentHash    = [string]$Package.ContentHash
        collectedAt    = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
        collector      = "$([System.Environment]::UserDomainName)\$([System.Environment]::UserName) on $([System.Environment]::MachineName)"
        nonce          = $nonce
        keyId          = if ($ResultKey) { [string]$ResultKey.KeyId } else { '' }
        nodes          = @($Inventory | Where-Object -FilterScript { $null -ne $_ })
    }
    $file = ConvertTo-SqlInstallSignedFile -Format 'SqlWizardInventory/1' -Body $body -ResultKey $ResultKey
    [pscustomobject]@{
        PSTypeName = 'SqlInstall.Inventory'
        Text       = $file.Text
        Signed     = $file.Signed
        KeyId      = [string]$body['keyId']
        Nonce      = $nonce
    }
}

function Save-SqlInstallInventory {
    <#
    .SYNOPSIS
        Collects the inventory of the run's nodes and writes the signed file.

    .DESCRIPTION
        Phase 2 WP17 (plan P55): every run that is not a preview writes
        results\inventory-<run id>.json below RunRoot, also -CheckOnly and a
        run that waits or fails, and logs one line per node. Collecting
        changes nothing. A failure here never fails the run; it is logged and
        no file is written.

    .PARAMETER Package
        Package from Import-SqlInstallPackage.

    .PARAMETER Node
        Nodes of this run.

    .PARAMETER Credential
        WinRM credential for the nodes; the run identity when omitted.

    .PARAMETER RunRoot
        Folder of the run; the file goes to its results folder.

    .PARAMETER RunId
        Run ID that names the file.

    .PARAMETER ResultKey
        Key from Get-SqlInstallResultKey; the file is unsigned without one.

    .EXAMPLE
        Save-SqlInstallInventory -Package $package -Node $nodes -RunRoot $RunRoot -RunId $runId -ResultKey $key
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Package,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]
        $Node,

        [Parameter()]
        [pscredential]
        $Credential,

        [Parameter(Mandatory)]
        [string]
        $RunRoot,

        [Parameter(Mandatory)]
        [string]
        $RunId,

        [Parameter()]
        [AllowNull()]
        [System.Object]
        $ResultKey
    )

    if (@($Node).Count -eq 0) {
        return
    }
    $path = Join-Path -Path $RunRoot -ChildPath "results\inventory-$RunId.json"
    if (-not $PSCmdlet.ShouldProcess($path, 'Write the signed inventory of the nodes')) {
        return
    }
    try {
        $entries = @(foreach ($item in $Node) {
                $entry = Get-SqlInstallNodeInventory -Node $item -Credential $Credential
                $summary = if ($entry['error']) { $entry['error'] }
                else {
                    $ssmsText = if (@($entry['ssms']).Count -gt 0) { "SSMS $(@($entry['ssms'] | ForEach-Object -Process { $_['version'] }) -join ', ')" } else { 'no SSMS' }
                    $instanceText = @($entry['instances'] | ForEach-Object -Process { "$($_['name']) $($_['build'])$(if ($_['error']) { ' (SQL query failed)' })" }) -join ', '
                    $toolCount = (@($entry['instances'] | ForEach-Object -Process { @($_['tools']) }) | Measure-Object).Count
                    "$ssmsText, $(if ($instanceText) { $instanceText } else { 'no instance' }), $toolCount tool(s)"
                }
                Write-PSFMessage -Level Host -Message "Inventory: $($entry['computerName']) $summary" -Tag 'Inventory'
                $entry
            })
        $inventory = ConvertTo-SqlInstallInventory -Package $Package -Inventory $entries -ResultKey $ResultKey
        $null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($path))
        [System.IO.File]::WriteAllText($path, $inventory.Text, [System.Text.UTF8Encoding]::new($false))
        if ($inventory.Signed) {
            Write-PSFMessage -Level Host -Message "Inventory signed$(if ($inventory.KeyId) { " with key $($inventory.KeyId)" }). Wrote $path. Upload it under Customer > Inventory within 24 hours." -Tag 'Inventory', 'Signature'
        }
        else {
            Write-PSFMessage -Level Warning -Message "Wrote $path unsigned; PSU refuses it until the run host holds the key of its profile." -Tag 'Inventory', 'Signature'
        }
        $path
    }
    catch {
        Write-PSFMessage -Level Warning -Message "The inventory was not written: $($_.Exception.Message)" -Tag 'Inventory'
    }
}

function Invoke-SqlInstall {    <#
    .SYNOPSIS
        Installs SQL Server on every node of an extracted package.

    .DESCRIPTION
        Checks the package, imports the pinned modules, resolves the secret
        references, runs the steps on all nodes (one thread job per node when
        there are several; when the package has FirstNode or Cluster steps,
        the first node runs to the end before the others start, so a step
        that runs once is done before any node needs it), runs the end-state tests, and scans the logs for
        secrets. With -WhatIf every step is only tested and the changes it
        would make are listed. Writes a transcript and one JSON log per node
        below RunRoot. Returns a summary whose Status is Succeeded, Failed,
        or Waiting.

        Before any node changes, the prerequisites stage tests the Verify
        and Handoff steps of the phases PreInstall and Validate on every
        node (plan P21, P45). While one is open the run changes nothing and
        returns Waiting with the open requests; with -WhatIf the preview
        goes on. -CheckOnly runs only the stage and writes its result to
        results\prerequisites-<run id>.json below RunRoot, signed with the key
        of the setting SqlInstall.ResultKeySecret (ConvertTo-SqlInstallCheckResult).

        Every run that is not a preview, -CheckOnly included, ends with the
        inventory of its nodes (plan P55): results\inventory-<run id>.json,
        signed with the same key (Save-SqlInstallInventory).

    .PARAMETER PackagePath
        Folder of the extracted package.

    .PARAMETER RunRoot
        Folder for logs, checkpoints, and test results. Defaults to
        <setting SqlInstall.RunRoot>\<DefinitionName>-v<Version>, by default below
        %ProgramData%\SqlInstallWizard\runs.

    .PARAMETER ComputerName
        Runs only these nodes of the package.

    .PARAMETER Credential
        WinRM credential for the nodes; the run identity when omitted.

    .PARAMETER ThrottleLimit
        Number of nodes that run at the same time. Defaults to the setting
        SqlInstall.ThrottleLimit.

    .PARAMETER CheckOnly
        Runs only the prerequisites stage and writes its result file.

    .EXAMPLE
        Invoke-SqlInstall -PackagePath . -WhatIf

    .EXAMPLE
        Invoke-SqlInstall -PackagePath . -CheckOnly
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $PackagePath,

        [Parameter()]
        [string]
        $RunRoot,

        [Parameter()]
        [string[]]
        $ComputerName,

        [Parameter()]
        [pscredential]
        $Credential,

        [Parameter()]
        [ValidateRange(1, 64)]
        [int]
        $ThrottleLimit = (Get-PSFConfigValue -FullName 'SqlInstall.ThrottleLimit'),

        [Parameter()]
        [switch]
        $CheckOnly
    )

    $package = Import-SqlInstallPackage -Path $PackagePath
    if (-not $RunRoot) {
        $RunRoot = Join-Path -Path (Get-PSFConfigValue -FullName 'SqlInstall.RunRoot') -ChildPath ('{0}-v{1}' -f $package.Definition['DefinitionName'], $package.Definition['Version'])
    }

    $nodes = @($package.Nodes)
    if ($ComputerName) {
        $unknown = @($ComputerName | Where-Object -FilterScript { $_ -notin $nodes.ComputerName })
        if ($unknown.Count -gt 0) {
            throw "The package has no node named $($unknown -join ', ')."
        }
        $nodes = @($nodes | Where-Object -FilterScript { $_['ComputerName'] -in $ComputerName })
    }

    $preview = [bool]$WhatIfPreference
    $logRoot = Join-Path -Path $RunRoot -ChildPath 'logs'
    $null = [System.IO.Directory]::CreateDirectory($logRoot)
    $runId = [datetime]::UtcNow.ToString('yyyyMMdd-HHmmss', [System.Globalization.CultureInfo]::InvariantCulture)
    $logInstances = @(Open-SqlInstallLog -LogRoot $logRoot -ComputerName @($nodes | ForEach-Object -Process { [string]$_['ComputerName'] }) -RunId $runId)
    $null = Start-Transcript -LiteralPath (Join-Path -Path $logRoot -ChildPath "transcript-$runId.txt") -WhatIf:$false

    $secretCache = @{}
    $nodeResults = [System.Collections.Generic.List[object]]::new()
    $validationResults = [System.Collections.Generic.List[object]]::new()
    $prerequisites = @()
    $prerequisiteResultPath = $null
    $inventoryPath = $null
    $inventoryNodes = @($nodes)
    $resultKey = $null
    $resultKeyRead = $false
    $waiting = $false
    $runError = $null
    try {
        Write-PSFMessage -Level Host -Message "Package $($package.Definition['DefinitionName']) version $($package.Definition['Version']), content hash $($package.ContentHash), $($nodes.Count) node(s)$(if ($preview) { ', preview only' })." -Tag 'Run' -Data @{ Event = 'RunStart'; ContentHash = $package.ContentHash; Nodes = @($nodes | ForEach-Object -Process { [string]$_['ComputerName'] }); Preview = $preview }
        Import-SqlInstallRequiredModule -RequiredModules $package.RequiredModules

        $secretsByNode = @{}
        foreach ($node in $nodes) {
            $secretsByNode[$node['ComputerName']] = Resolve-SqlInstallSecret -Settings $node['Settings'] -Cache $secretCache
        }

        # The prerequisites stage (plan P21, P45): nothing changes while another team still owes something.
        $prerequisites = @(Invoke-SqlInstallPrerequisite -Package $package -Node $nodes -SecretsByNode $secretsByNode -Credential $Credential)
        $openCount = @($prerequisites | Where-Object -FilterScript { $_.Status -ceq 'Open' }).Count
        $errorCount = @($prerequisites | Where-Object -FilterScript { $_.Status -ceq 'Error' }).Count
        if ($CheckOnly) {
            $prerequisiteResultPath = Join-Path -Path $RunRoot -ChildPath "results\prerequisites-$runId.json"
            $null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($prerequisiteResultPath))
            # Plan P52: the package names its requests by key; prerequisites/requests.json lists them.
            $requestIndexPath = Join-Path -Path $PackagePath -ChildPath 'prerequisites\requests.json'
            $requestIndex = @(if (Test-Path -LiteralPath $requestIndexPath -PathType Leaf) { Get-Content -LiteralPath $requestIndexPath -Raw | ConvertFrom-Json })
            $resultKey = Get-SqlInstallResultKey
            $resultKeyRead = $true
            $checkResult = ConvertTo-SqlInstallCheckResult -Package $package -Prerequisite $prerequisites -Request $requestIndex -ResultKey $resultKey
            [System.IO.File]::WriteAllText($prerequisiteResultPath, $checkResult.Text, [System.Text.UTF8Encoding]::new($false))
            if ($checkResult.Signed) {
                Write-PSFMessage -Level Host -Message "Result signed$(if ($checkResult.KeyId) { " with key $($checkResult.KeyId)" }). Wrote $prerequisiteResultPath. Upload it under Customer > Requests > Upload result within 24 hours." -Tag 'Prerequisite', 'Signature'
            }
            else {
                Write-PSFMessage -Level Warning -Message "Wrote $prerequisiteResultPath unsigned; PSU refuses it until the run host holds the key of its profile." -Tag 'Prerequisite', 'Signature'
            }
        }
        if ($errorCount -gt 0 -and -not $preview) {
            throw "The prerequisites stage could not check $errorCount step(s); nothing changed. See the lines above."
        }
        $waiting = $openCount -gt 0
        if ($waiting -and -not $CheckOnly) {
            Write-PSFMessage -Level Warning -Message "$openCount open request(s)$(if ($preview) { '; the preview goes on' } else { ': nothing changed. Send prerequisites/requests.md to the owner teams, then run again' })." -Tag 'Run'
        }
        if ($CheckOnly -or ($waiting -and -not $preview)) {
            $nodes = @()
        }

        $remainingNodes = @($nodes)
        $onceSteps = @($package.Steps | Where-Object -FilterScript { $_.Scope -cin 'FirstNode', 'Cluster' })
        if ($onceSteps.Count -gt 0 -and $nodes.Count -gt 1) {
            $firstName = [string](@($package.Nodes | Sort-Object -Property { [int]$_['NodeOrder'] }, { [string]$_['ComputerName'] })[0]['ComputerName'])
            $firstNode = @($nodes | Where-Object -FilterScript { $_['ComputerName'] -ceq $firstName })
            if ($firstNode.Count -eq 1) {
                Write-PSFMessage -Level Host -Message "$firstName runs first: it runs $(@($onceSteps.Name) -join ', ') once for all nodes." -Tag 'Run'
                $firstResult = Invoke-SqlInstallNode -Package $package -Node $firstNode[0] -Secrets $secretsByNode[$firstName] -Credential $Credential -RunRoot $RunRoot -WhatIf:$preview
                $nodeResults.Add($firstResult)
                $remainingNodes = @($nodes | Where-Object -FilterScript { $_['ComputerName'] -cne $firstName })
                if ($firstResult.Status -cne 'Succeeded') {
                    foreach ($node in $remainingNodes) {
                        $nodeResults.Add([pscustomobject]@{
                                PSTypeName   = 'SqlInstall.NodeResult'
                                ComputerName = [string]$node['ComputerName']
                                Status       = 'Failed'
                                Changed      = 0
                                Error        = "Not started: the first node $firstName failed, and it runs the steps the other nodes need."
                                Steps        = @()
                            })
                    }
                    $remainingNodes = @()
                }
            }
        }

        if ($remainingNodes.Count -eq 1) {
            $nodeResults.Add((Invoke-SqlInstallNode -Package $package -Node $remainingNodes[0] -Secrets $secretsByNode[$remainingNodes[0]['ComputerName']] -Credential $Credential -RunRoot $RunRoot -WhatIf:$preview))
        }
        elseif ($remainingNodes.Count -gt 1) {
            $modulePath = Join-Path -Path $PSScriptRoot -ChildPath 'SqlInstall.psd1'
            # Everything the thread needs comes in through its parameters.
            $nodeJob = {
                param ([string]$ModulePath, [object]$Package, [hashtable]$Node, [object]$Secrets, [pscredential]$Credential, [string]$RunRoot, [bool]$Preview)
                Import-Module -Name $ModulePath -ErrorAction Stop
                Import-SqlInstallRequiredModule -RequiredModules $Package.RequiredModules
                Invoke-SqlInstallNode -Package $Package -Node $Node -Secrets $Secrets -Credential $Credential -RunRoot $RunRoot -WhatIf:$Preview
            }
            $jobs = foreach ($node in $remainingNodes) {
                $jobArguments = @($modulePath, $package, $node, $secretsByNode[$node['ComputerName']], $Credential, $RunRoot, $preview)
                Start-ThreadJob -Name "SqlInstall-$($node['ComputerName'])" -ThrottleLimit $ThrottleLimit -ArgumentList $jobArguments -ScriptBlock $nodeJob
            }
            $jobErrors = $null
            foreach ($jobResult in Receive-Job -Job $jobs -Wait -AutoRemoveJob -ErrorAction SilentlyContinue -ErrorVariable jobErrors) {
                if ($jobResult.PSObject.TypeNames -contains 'SqlInstall.NodeResult') {
                    $nodeResults.Add($jobResult)
                }
            }
            foreach ($node in $remainingNodes) {
                if ($node['ComputerName'] -notin $nodeResults.ComputerName) {
                    $nodeResults.Add([pscustomobject]@{
                            PSTypeName   = 'SqlInstall.NodeResult'
                            ComputerName = [string]$node['ComputerName']
                            Status       = 'Failed'
                            Changed      = 0
                            Error        = "The node job ended without a result: $(@($jobErrors) -join ' ')"
                            Steps        = @()
                        })
                }
            }
        }

        if (-not $preview -and $nodes.Count -gt 0 -and @($nodeResults | Where-Object -FilterScript { $_.Status -cne 'Succeeded' }).Count -eq 0) {
            foreach ($node in $nodes) {
                $validationResults.Add((Invoke-SqlInstallValidation -Package $package -Node $node -Credential $Credential -RunRoot $RunRoot))
            }
        }
    }
    catch {
        $runError = $_.Exception.Message
        Write-PSFMessage -Level Warning -Message "Run failed: $runError" -Tag 'Run' -Data @{ Event = 'RunError'; Error = $runError }
    }
    finally {
        if (-not $preview) {
            # Plan P55: the inventory never fails the run.
            try {
                if (-not $resultKeyRead) {
                    $resultKey = Get-SqlInstallResultKey
                }
                $inventoryPath = Save-SqlInstallInventory -Package $package -Node $inventoryNodes -Credential $Credential -RunRoot $RunRoot -RunId $runId -ResultKey $resultKey
            }
            catch {
                Write-PSFMessage -Level Warning -Message "The inventory was not written: $($_.Exception.Message)" -Tag 'Inventory'
            }
        }
        Write-PSFMessage -Level Verbose -Message 'Run finished; closing the logs.' -Tag 'Run' -Data @{ Event = 'RunEnd'; Nodes = @($nodeResults | ForEach-Object -Process { '{0}={1}' -f $_.ComputerName, $_.Status }); ValidationFailed = @($validationResults | Where-Object -FilterScript { $_.Failed -gt 0 }).Count; Error = $runError }
        $null = Stop-Transcript -WhatIf:$false
        Close-SqlInstallLog -InstanceName $logInstances -LogRoot $logRoot
    }

    $secretValues = foreach ($secureValue in $secretCache.Values) {
        [System.Net.NetworkCredential]::new('', $secureValue).Password
    }
    $logFindings = @(Find-SqlInstallLogSecret -Path $logRoot -SecretValue @($secretValues))

    $failed = $runError -or
        @($nodeResults | Where-Object -FilterScript { $_.Status -cne 'Succeeded' }).Count -gt 0 -or
        @($validationResults | Where-Object -FilterScript { $_.Failed -gt 0 }).Count -gt 0 -or
        $logFindings.Count -gt 0
    if ($logFindings.Count -gt 0) {
        Write-PSFMessage -Level Warning -Message "Secrets found in the logs: $(($logFindings | ForEach-Object -Process { "$($_.File) ($($_.Rule))" }) -join ', '). Delete these logs."
    }

    $changed = ($nodeResults | Measure-Object -Property Changed -Sum).Sum
    $summary = [pscustomobject]@{
        PSTypeName             = 'SqlInstall.RunResult'
        Status                 = if ($failed) { 'Failed' } elseif ($waiting -and ($CheckOnly -or -not $preview)) { 'Waiting' } else { 'Succeeded' }
        Preview                = $preview
        CheckOnly              = [bool]$CheckOnly
        Changed                = [int]$changed
        Prerequisites          = @($prerequisites)
        PrerequisiteResultPath = $prerequisiteResultPath
        InventoryPath          = $inventoryPath
        Nodes                  = $nodeResults.ToArray()
        Validation             = $validationResults.ToArray()
        LogFindings            = $logFindings
        RunRoot                = $RunRoot
        Error                  = $runError
    }

    if ($summary.Status -ceq 'Waiting') {
        $openRequests = @($prerequisites | Where-Object -FilterScript { $_.Status -ceq 'Open' })
        Write-PSFMessage -Level Warning -Message ("Waiting: {0} open request(s) for the team(s) {1}; nothing changed. Send prerequisites/requests.md to them, then run again.{2}" -f $openRequests.Count, (@($openRequests.OwnerTeam | Sort-Object -Unique) -join ', '), $(if ($prerequisiteResultPath) { " Result: $prerequisiteResultPath" }))
    }
    elseif ($CheckOnly) {
        Write-PSFMessage -Level Host -Message ("{0}: {1}{2}" -f $summary.Status, $(if (@($prerequisites).Count -gt 0) { 'all prerequisites fulfilled' } else { 'the package has no prerequisites for other teams' }), $(if ($prerequisiteResultPath) { ". Result: $prerequisiteResultPath" }))
    }
    else {
        $verb = if ($preview) { 'would change' } else { 'changed' }
        Write-PSFMessage -Level Host -Message ("{0}: {1} step(s) {2}{3}." -f $summary.Status, $summary.Changed, $verb, $(if ($summary.Changed -eq 0 -and -not $failed) { '; the nodes are in the desired state' }))
    }
    $summary
}

#endregion
