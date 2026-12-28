function New-SqlWizardPackage {
    <#
    .SYNOPSIS
        Generates the install package of a saved definition version.

    .DESCRIPTION
        Builds the package of one definition version (plan WP4, package
        content rules). Needs the Author permission on the version's
        customer. Validates every node's effective configuration against
        today's supported SQL Server versions and against today's policies
        of the baseline and of the version's profiles (plan P34; a violation
        throws an InvalidOperationException whose Data['PolicyViolations']
        holds them), then stages the package:
        Definition.psd1, one Nodes/<ComputerName>.psd1 per node with
        settings, origins, and facts, RequiredModules.psd1 with the pinned
        modules, README.md, the files of the package template, Tools/<Tool>.zip
        for every optional tool a node chooses (generation stops when its
        archive is missing), the required SSMS version as ssmsRequiredVersion
        in every node and, when a node installs SSMS, the customer's SSMS
        layout share as ssmsPath (generation stops when either is missing),
        the custom steps the version pins (plan WP13), each copied from the
        step cache into Steps/<Name> and checked against the pinned hash,
        with their mode and parameter values as CustomSteps in
        Definition.psd1, the execution mode per owner team that the
        version's profiles set as ExecutionModes in Definition.psd1 (plan
        P43), prerequisites/requests.md and one
        prerequisites/Request-<Team>.ps1 per team for the steps in Handoff
        (P46), and manifest.json with the content hash. The Handoff
        requests are stored with the package and carried to it from earlier
        versions (Sync-SqlWizardPrerequisiteRequest, P47, P48). The pinned
        steps are checked against today's step library like in step 9: a
        retired version or one turned off for the customer stops the
        generation with an error of step 9. Every rendered file is parsed
        and scanned for secrets; any finding stops the generation and leaves
        no package. The staged folder is zipped to
        <DefinitionName>-v<Version>-<first 12 hash characters>.zip. When a
        package with the same content hash already exists for the version,
        that package is returned instead of a new record. The package holds
        no generation time, user, or machine data, so the same version always
        gives the same content hash.

    .PARAMETER Context
        Data context of the caller, from New-SqlWizardDataContext.

    .PARAMETER DefinitionVersionId
        Id of the saved definition version to package.

    .PARAMETER OutputPath
        Folder that receives the zip file.         Defaults to the setting
                SqlInstallWizard.Package.OutputPath,
        %ProgramData%\SqlInstallWizard\packages.

    .PARAMETER TemplatePath
        Folder with the static package files, the orchestrator and built-in
        steps. Defaults to PackageTemplate in the module folder.

    .PARAMETER ToolArchivePath
        Folder with the archives of the optional tools. Defaults to the
        setting SqlInstallWizard.ToolArchive.Path.

    .PARAMETER StepCachePath
        Folder of the step cache with <Module>\<Version> below it; empty
        means the default folder of Copy-SqlWizardPackageStep.

    .EXAMPLE
        New-SqlWizardPackage -Context $context -DefinitionVersionId $version.Id

        Generates the package and returns its Package record.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $DefinitionVersionId,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $OutputPath = (Get-PSFConfigValue -FullName 'SqlInstallWizard.Package.OutputPath'),

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $TemplatePath = (Join-Path -Path $MyInvocation.MyCommand.Module.ModuleBase -ChildPath 'PackageTemplate'),

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $ToolArchivePath = (Get-PSFConfigValue -FullName 'SqlInstallWizard.ToolArchive.Path'),

        [Parameter()]
        [string]
        $StepCachePath
    )

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        if (-not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType DefinitionVersion -Id $DefinitionVersionId -Permission Author)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Definition version '$DefinitionVersionId' was not found.")
        }
    }
    finally {
        $connection.Dispose()
    }

    $version = Get-SqlWizardDefinitionVersion -Context $Context -Id $DefinitionVersionId
    $definition = Get-SqlWizardDefinition -Context $Context -Id $version.DefinitionId
    $configurations = @(Get-SqlWizardEffectiveConfiguration -Context $Context -DefinitionVersionId $DefinitionVersionId)
    $supportedVersions = [string[]]@(Get-SqlWizardSqlVersion -Context $Context | ForEach-Object -Process { $_.Version })

    $validationErrors = [System.Collections.Generic.List[object]]::new()
    foreach ($configuration in $configurations) {
        $answers = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal)
        foreach ($key in $configuration.Settings.Keys) {
            if ($key -cne 'mediaMode') {
                $answers[$key] = $configuration.Settings[$key]
            }
        }
        $node = $version.Nodes | Where-Object -FilterScript { $_.ComputerName -eq $configuration.ComputerName }
        foreach ($validationError in Test-SqlWizardDefinition -Topology $version.Topology -SqlVersion $version.SqlVersion -Answers $answers -Node @($node) -SupportedSqlVersion $supportedVersions) {
            $validationErrors.Add([pscustomobject]@{
                    PSTypeName = 'SqlWizard.ValidationError'
                    Step       = $validationError.Step
                    Field      = "$($configuration.ComputerName): $($validationError.Field)"
                    Message    = $validationError.Message
                })
        }
    }
    # The pinned custom steps meet today's library like in step 9: a retired or turned-off version stops the package.
    # The version's copy of its profiles decides the execution mode per owner team (plan P43, P44).
    $pinnedSteps = @($version.CustomSteps)
    $teamModes = Get-SqlWizardExecutionMode -Layers $version.Layers
    $stepEntries = @($pinnedSteps | ForEach-Object -Process { @{ stepVersionId = [string]$_.StepVersionId; mode = [string]$_.Mode; parameters = $_.Parameters } })
    $stepChoices = @(Get-SqlWizardStepChoice -Context $Context -CustomerId $definition.CustomerId -Topology $version.Topology -Selected $stepEntries -ExecutionMode $teamModes)
    if ($pinnedSteps.Count -gt 0) {
        foreach ($stepError in @(Test-SqlWizardStepSelection -Choice $stepChoices)) {
            $validationErrors.Add($stepError)
        }
    }
    if ($validationErrors.Count -gt 0) {
        $exception = [System.ArgumentException]::new("Definition version $($version.Version) of '$($definition.Name)' cannot be packaged: $($validationErrors.Count) setting(s) are invalid.")
        $exception.Data['ValidationErrors'] = $validationErrors.ToArray()
        Write-PSFMessage -Level Verbose -Message $exception.Message -Tag 'Package', 'Validation' -Data @{ DefinitionVersionId = $DefinitionVersionId; UserName = $Context.UserName; ErrorCount = $validationErrors.Count }
        throw $exception
    }

    # Policies are always the current ones (plan P34): a version saved before a rule changed is checked against today's rules.
    $policyLayers = Get-SqlWizardDefinitionLayer -Context $Context -CustomerId $definition.CustomerId -ProfileId @($version.Layers.Profiles | ForEach-Object -Process { [string]$_.ProfileId })
    $violations = @(Get-SqlWizardPolicyViolation -Configuration $configurations -Node @($version.Nodes) -Layers $policyLayers)
    if ($violations.Count -gt 0) {
        $exception = [System.InvalidOperationException]::new("Definition version $($version.Version) of '$($definition.Name)' cannot be packaged: it breaks $($violations.Count) policy rule(s). $(@($violations | Select-Object -First 3 | ForEach-Object -Process { "$($_.ComputerName): $($_.Message)" }) -join ' ')")
        $exception.Data['PolicyViolations'] = $violations
        Write-PSFMessage -Level Verbose -Message $exception.Message -Tag 'Package', 'Policy' -Data @{ DefinitionVersionId = $DefinitionVersionId; UserName = $Context.UserName; ViolationCount = $violations.Count }
        throw $exception
    }

    # The customer's software values (plan P26, P57): its own SSMS version and tool archives where it keeps them, else the MSP's.
    $software = Get-SqlWizardCustomerSoftware -Context $Context -CustomerId $definition.CustomerId -ToolArchivePath $ToolArchivePath
    $softwarePage = if ($software.ManagedBy -eq 'Customer') { "the customer's Admin role sets it on Customer > Software" } else { 'an administrator sets it on Administration > Software' }

    # The package carries the archive of every chosen optional tool, so the run host needs no internet (spec N5).
    $chosenTools = @($configurations | ForEach-Object -Process { @($_.Settings['optionalTools']) } | Where-Object -FilterScript { $_ } | Sort-Object -Unique -CaseSensitive)
    $toolArchives = @($software.Archives | Where-Object -FilterScript { $_.Name -cin $chosenTools })
    $missingArchives = @($toolArchives | Where-Object -FilterScript { -not $_.Present })
    if ($missingArchives.Count -gt 0) {
        throw [System.InvalidOperationException]::new("The package was not generated: the definition chooses $(@($missingArchives.Label) -join ', '), and the archive is missing; $softwarePage.")
    }

    # Every node records the required SSMS version: the ManagementStudio step installs to it and every run reports against it.
    # SSMS installs from the customer's own layout share; the install files never enter the package.
    $requiredSsms = [string]$software.RequiredSsms
    if (@($configurations | Where-Object -FilterScript { $_.Settings['installSsms'] -eq $true }).Count -gt 0) {
        if (-not $requiredSsms) {
            throw [System.InvalidOperationException]::new("The package was not generated: the definition installs SSMS, and no required SSMS version is set; $softwarePage.")
        }
        $ssmsLayoutPath = $software.LayoutPath
        if (-not $ssmsLayoutPath) {
            throw [System.InvalidOperationException]::new("The package was not generated: the definition installs SSMS, and customer $($definition.CustomerName) has no SSMS layout share; $softwarePage.")
        }
        foreach ($configuration in $configurations) {
            $configuration.Settings['ssmsPath'] = $ssmsLayoutPath
            $configuration.Origin['ssmsPath'] = 'Customer'
        }
    }
    if ($requiredSsms) {
        foreach ($configuration in $configurations) {
            $configuration.Settings['ssmsRequiredVersion'] = $requiredSsms
            $configuration.Origin['ssmsRequiredVersion'] = if ($software.SsmsSource -eq 'Own') { 'Customer' } else { 'Administrator' }
        }
    }

    if (-not $PSCmdlet.ShouldProcess("$($definition.Name) version $($version.Version)", 'Generate install package')) {
        return
    }

    $dependencyPath = Join-Path -Path $MyInvocation.MyCommand.Module.ModuleBase -ChildPath 'Data\PackageDependencies.psd1'
    $requiredModules = Import-PowerShellDataFile -LiteralPath $dependencyPath

    $null = New-Item -Path $OutputPath -ItemType Directory -Force
    $stagingPath = Join-Path -Path $OutputPath -ChildPath ('.staging-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -Path $stagingPath -ItemType Directory

    try {
        $writtenFiles = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $writeFile = {
            param ([string]$RelativePath, [string]$Content)
            if (-not $writtenFiles.Add($RelativePath)) {
                throw [System.InvalidOperationException]::new("The package file '$RelativePath' would be written twice.")
            }
            $null = Write-SqlWizardPackageFile -Root $stagingPath -RelativePath $RelativePath -Content $Content
        }

        $nodeNames = @($version.Nodes | ForEach-Object -Process { [string]$_.ComputerName })
        $definitionData = @{
            PackageFormat  = 1
            CustomerName   = [string]$definition.CustomerName
            DefinitionName = [string]$definition.Name
            Version        = [int]$version.Version
            Topology       = [string]$version.Topology
            SqlVersion     = [string]$version.SqlVersion
            Nodes          = $nodeNames
        }
        if ($pinnedSteps.Count -gt 0) {
            $customStepTable = @{}
            foreach ($pinnedStep in $pinnedSteps) {
                $customStepTable[[string]$pinnedStep.Name] = @{
                    Module        = [string]$pinnedStep.ModuleName
                    ModuleVersion = [string]$pinnedStep.ModuleVersion
                    Version       = [string]$pinnedStep.Version
                    Mode          = [string]$pinnedStep.Mode
                    Parameters    = if ($pinnedStep.Parameters -is [System.Collections.IDictionary]) { $pinnedStep.Parameters } else { @{} }
                }
            }
            $definitionData['CustomSteps'] = $customStepTable
        }
        if ($teamModes.Count -gt 0) {
            $modeTable = @{}
            foreach ($team in $teamModes.Keys) {
                $modeTable[[string]$teamModes[$team].Team] = [string]$teamModes[$team].Mode
            }
            $definitionData['ExecutionModes'] = $modeTable
        }
        & $writeFile 'Definition.psd1' (ConvertTo-SqlWizardPsd1 -InputObject $definitionData)

        foreach ($configuration in $configurations) {
            $node = $version.Nodes | Where-Object -FilterScript { $_.ComputerName -eq $configuration.ComputerName }
            & $writeFile "Nodes/$($configuration.ComputerName).psd1" (ConvertTo-SqlWizardPsd1 -InputObject @{
                    ComputerName = [string]$configuration.ComputerName
                    NodeOrder    = [int]$node.NodeOrder
                    Settings     = $configuration.Settings
                    Origin       = $configuration.Origin
                    Facts        = @{
                        MemoryGB     = $node.MemoryGB
                        LogicalCores = $node.LogicalCores
                        Volumes      = @($node.Volumes)
                    }
                })
        }

        & $writeFile 'RequiredModules.psd1' (ConvertTo-SqlWizardPsd1 -InputObject $requiredModules)

        $moduleNames = [string[]]@($requiredModules.Keys)
        [System.Array]::Sort($moduleNames, [System.StringComparer]::Ordinal)
        $readme = [System.Text.StringBuilder]::new()
        $null = $readme.AppendLine("# SQL Server install package: $($definition.Name) version $($version.Version)")
        $null = $readme.AppendLine()
        $null = $readme.AppendLine("Customer: $($definition.CustomerName)")
        $null = $readme.AppendLine()
        $null = $readme.AppendLine("SQL Server $($version.SqlVersion), topology $($version.Topology), $($nodeNames.Count) node(s):")
        $null = $readme.AppendLine()
        foreach ($nodeName in $nodeNames) {
            $null = $readme.AppendLine("- $nodeName")
        }
        $null = $readme.AppendLine()
        $null = $readme.AppendLine('Required modules on the run host:')
        $null = $readme.AppendLine()
        foreach ($moduleName in $moduleNames) {
            $specification = $requiredModules[$moduleName]
            $versionText = if ($specification['RequiredVersion']) { "$($specification['RequiredVersion']) exactly" } else { "$($specification['MinimumVersion']) or later; the newest installed version is used" }
            $null = $readme.AppendLine("- $moduleName $versionText")
        }
        $null = $readme.AppendLine()
        $null = $readme.AppendLine('To install, extract the package on the run host and run in PowerShell 7.4 or later:')
        $null = $readme.AppendLine()
        $null = $readme.AppendLine('    .\Install-SqlServer.ps1 -WhatIf')
        $null = $readme.AppendLine('    .\Install-SqlServer.ps1')
        $null = $readme.AppendLine()
        $null = $readme.AppendLine('The package holds no secrets: accounts and keys are referenced by secret name only.')
        $null = $readme.AppendLine('manifest.json lists every file with its SHA-256; the content hash identifies the package.')
        & $writeFile 'README.md' $readme.ToString()

        if (Test-Path -LiteralPath $TemplatePath -PathType Container) {
            $templateRoot = [System.IO.Path]::GetFullPath($TemplatePath).TrimEnd([System.IO.Path]::DirectorySeparatorChar)
            foreach ($templateFile in Get-ChildItem -LiteralPath $templateRoot -Recurse -File -Force) {
                if ($templateFile.Name -eq '.gitkeep') {
                    continue
                }
                $relativePath = $templateFile.FullName.Substring($templateRoot.Length + 1).Replace('\', '/')
                if (-not $writtenFiles.Add($relativePath) -or $relativePath -ieq 'manifest.json') {
                    throw [System.InvalidOperationException]::new("The template file '$relativePath' collides with a generated package file.")
                }
                $targetPath = Join-Path -Path $stagingPath -ChildPath $relativePath
                $null = New-Item -Path (Split-Path -Path $targetPath -Parent) -ItemType Directory -Force
                Copy-Item -LiteralPath $templateFile.FullName -Destination $targetPath
            }
        }

        # Each pinned step comes from the cache; the copy in the package must have the hash the version pinned.
        foreach ($pinnedStep in $pinnedSteps) {
            foreach ($relativePath in @(Copy-SqlWizardPackageStep -Step $pinnedStep -Destination $stagingPath -CachePath $StepCachePath)) {
                if (-not $writtenFiles.Add($relativePath)) {
                    throw [System.InvalidOperationException]::new("The package file '$relativePath' would be written twice.")
                }
            }
        }
        foreach ($toolArchive in $toolArchives) {
            $relativePath = "Tools/$($toolArchive.Name).zip"
            if (-not $writtenFiles.Add($relativePath)) {
                throw [System.InvalidOperationException]::new("The package file '$relativePath' would be written twice.")
            }
            $targetPath = Join-Path -Path $stagingPath -ChildPath $relativePath
            $null = New-Item -Path (Split-Path -Path $targetPath -Parent) -ItemType Directory -Force
            Copy-Item -LiteralPath $toolArchive.FilePath -Destination $targetPath
        }

        # Plan P46: what the owner teams in Handoff must do, as requests.md and one script per team.
        $requestScripts = @{}
        foreach ($pinnedStep in $pinnedSteps) {
            $requestTemplatePath = Join-Path -Path $stagingPath -ChildPath "Steps/$($pinnedStep.Name)/Request.ps1"
            if (Test-Path -LiteralPath $requestTemplatePath -PathType Leaf) {
                $requestScripts[[string]$pinnedStep.Name] = [System.IO.File]::ReadAllText($requestTemplatePath)
            }
        }
        $requests = @(Get-SqlWizardOwnerTeamRequest -Choice $stepChoices -Configuration $configurations -RequestScript $requestScripts)
        foreach ($requestFile in @(Get-SqlWizardRequestFile -Request $requests -DefinitionName ([string]$definition.Name) -Version ([int]$version.Version) -CustomerName ([string]$definition.CustomerName))) {
            & $writeFile $requestFile.RelativePath $requestFile.Content
        }

        $hash = Get-SqlWizardContentHash -Path $stagingPath
        $manifest = [ordered]@{
            packageFormat  = 1
            definitionName = [string]$definition.Name
            version        = [int]$version.Version
            contentHash    = $hash.ContentHash
            files          = @($hash.Lines)
        }
        $null = Write-SqlWizardPackageFile -Root $stagingPath -RelativePath 'manifest.json' -Content (ConvertTo-Json -InputObject $manifest -Depth 4)

        $syntaxFindings = @(Test-SqlWizardPackageSyntax -Path $stagingPath)
        if ($syntaxFindings.Count -gt 0) {
            $details = ($syntaxFindings | ForEach-Object -Process { "$($_.File): $($_.Message)" }) -join '; '
            throw [System.InvalidOperationException]::new("The package has files that do not parse: $details")
        }

        $secretFindings = @(Find-SqlWizardSecret -Path $stagingPath)
        if ($secretFindings.Count -gt 0) {
            $details = ($secretFindings | ForEach-Object -Process { "$($_.File) line $($_.Line) ($($_.Rule))" }) -join '; '
            Write-PSFMessage -Level Warning -Message "Blocked the package of definition version $DefinitionVersionId for $($Context.UserName): it would contain a secret ($details)." -Tag 'Package', 'Secret' -Data @{ DefinitionVersionId = $DefinitionVersionId; UserName = $Context.UserName }
            throw [System.InvalidOperationException]::new("The package was not generated because it would contain a secret: $details")
        }

        $existing = Get-SqlWizardPackage -Context $Context -DefinitionVersionId $DefinitionVersionId |
            Where-Object -FilterScript { $_.ContentHash -eq $hash.ContentHash } |
            Select-Object -First 1
        $zipPath = if ($existing) {
            $existing.FilePath
        }
        else {
            Join-Path -Path ([System.IO.Path]::GetFullPath($OutputPath)) -ChildPath ('{0}-v{1}-{2}.zip' -f $definition.Name, $version.Version, $hash.ContentHash.Substring(0, 12))
        }

        if (-not (Test-Path -LiteralPath $zipPath -PathType Leaf)) {
            Add-Type -AssemblyName System.IO.Compression.ZipFile
            $temporaryZipPath = "$stagingPath.zip"
            [System.IO.Compression.ZipFile]::CreateFromDirectory($stagingPath, $temporaryZipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)
            Move-Item -LiteralPath $temporaryZipPath -Destination $zipPath -Force
        }

        if ($existing) {
            Write-PSFMessage -Level Verbose -Message "$($Context.UserName) generated definition version $DefinitionVersionId again; content hash $($hash.ContentHash) unchanged, returned package $($existing.Id)." -Tag 'Package', 'Audit' -Data @{ DefinitionVersionId = $DefinitionVersionId; PackageId = $existing.Id; ContentHash = $hash.ContentHash; UserName = $Context.UserName }
            $null = Sync-SqlWizardPrerequisiteRequest -Context $Context -DefinitionVersionId $DefinitionVersionId -PackageId $existing.Id -Request $requests
            return $existing
        }

        $module = $MyInvocation.MyCommand.Module
        $generatorVersion = [string]$module.Version
        if ($module.PrivateData.PSData.Prerelease) {
            $generatorVersion += '-' + $module.PrivateData.PSData.Prerelease
        }
        $package = Add-SqlWizardPackage -Context $Context -DefinitionVersionId $DefinitionVersionId -ContentHash $hash.ContentHash -GeneratorVersion $generatorVersion -FilePath $zipPath
        $null = Sync-SqlWizardPrerequisiteRequest -Context $Context -DefinitionVersionId $DefinitionVersionId -PackageId $package.Id -Request $requests
        Write-PSFMessage -Level Verbose -Message "$($Context.UserName) generated package $($package.Id) of definition version $DefinitionVersionId with content hash $($hash.ContentHash)." -Tag 'Package', 'Audit' -Data @{ DefinitionVersionId = $DefinitionVersionId; PackageId = $package.Id; ContentHash = $hash.ContentHash; FilePath = $zipPath; UserName = $Context.UserName }
        $package
    }
    finally {
        Remove-Item -LiteralPath $stagingPath -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath "$stagingPath.zip" -Force -ErrorAction SilentlyContinue
    }
}
