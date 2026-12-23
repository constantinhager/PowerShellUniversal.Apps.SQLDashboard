function Import-SqlWizardStepModule {
    <#
    .SYNOPSIS
        Imports one step module version into the step library.

    .DESCRIPTION
        Copies the version from its source into a staging folder, checks it
        with Test-SqlWizardStepModule, and, when it passes, copies it into the
        step cache SqlInstallWizard.Step.CachePath\<Module>\<Version> and
        records the version, its steps, and their hashes (plan P18, P19). No
        file of the module is loaded or run. A version that fails a check is
        refused with every reason and leaves nothing behind. A cached version
        is never changed: importing the same version again is refused.

        An older version of the same module becomes Deprecated; a version
        older than one already imported is Deprecated from the start. The new
        version is enabled for no customer (plan P36). Only an Administrator
        may import.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER SourceId
        ID of the step source, from Get-SqlWizardStepSource.

    .PARAMETER ModuleName
        Name of the module, SqlInstallSteps.<Name>.

    .PARAMETER Version
        Version of the module, for example 1.0.0.

    .PARAMETER CachePath
        Folder of the step cache. Defaults to the setting
        SqlInstallWizard.Step.CachePath.

    .EXAMPLE
        Import-SqlWizardStepModule -Context $context -SourceId $sourceId -ModuleName SqlInstallSteps.Lab -Version 1.0.0

        Returns Status Imported with the new version, or Status Refused with the reasons.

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
        $SourceId,

        [Parameter(Mandatory)]
        [ValidatePattern('^SqlInstallSteps\.[A-Za-z][A-Za-z0-9]{0,62}$')]
        [string]
        $ModuleName,

        [Parameter(Mandatory)]
        [ValidatePattern('^\d{1,9}\.\d{1,9}\.\d{1,9}$')]
        [string]
        $Version,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $CachePath = (Get-PSFConfigValue -FullName 'SqlInstallWizard.Step.CachePath')
    )

    $source = Get-SqlWizardStepSource -Context $Context -Id $SourceId
    if (-not $source) {
        throw [System.Management.Automation.ItemNotFoundException]::new("The step source $SourceId does not exist.")
    }
    $refuse = {
        param ([string[]]$Reason, $Check)
        Write-PSFMessage -Level Verbose -Message "$($Context.UserName) could not import $ModuleName $Version`: $($Reason -join ' ')" -Tag 'StepLibrary', 'Audit' -Data @{ Module = $ModuleName; Version = $Version; UserName = $Context.UserName }
        [pscustomobject]@{
            PSTypeName      = 'SqlWizard.StepImport'
            Status          = 'Refused'
            ModuleName      = $ModuleName
            Version         = $Version
            ModuleVersionId = $null
            Hash            = $null
            Reasons         = [string[]]$Reason
            Check           = $Check
        }
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $existing = @(Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT Version, Status FROM StepModuleVersion WHERE ModuleName = $ModuleName;' -Parameter @{ ModuleName = $ModuleName })
    }
    finally {
        $connection.Dispose()
    }
    if ($existing | Where-Object -Property Version -EQ $Version) {
        return (& $refuse @("$ModuleName $Version is imported already; a cached version is never changed. Publish a new version to change a step.") $null)
    }
    if (-not $PSCmdlet.ShouldProcess("$ModuleName $Version", "Import from $($source.Name)")) {
        return
    }

    $stagingPath = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "SqlWizardStepImport\$([guid]::NewGuid())"
    $null = New-Item -Path $stagingPath -ItemType Directory -Force
    try {
        try {
            $stagedModule = Copy-SqlWizardStepModuleSource -Source $source -ModuleName $ModuleName -Version $Version -StagingPath $stagingPath
        }
        catch {
            return (& $refuse @("$ModuleName $Version could not be fetched from $($source.Name): $($_.Exception.Message)") $null)
        }
        $check = Test-SqlWizardStepModule -Path $stagedModule -SkipAnalyzer:($source.Kind -eq 'BuiltIn')
        $reasons = @($check.Errors) + @($check.Steps | ForEach-Object -Process { $step = $_; $step.Errors | ForEach-Object -Process { "$($step.Name): $_" } })
        if ($check.ModuleName -and $check.ModuleName -ne $ModuleName) { $reasons += "The manifest is named $($check.ModuleName), not $ModuleName." }
        if ($check.Version -and $check.Version -ne $Version) { $reasons += "The manifest has the version $($check.Version), not $Version." }
        if ($reasons.Count -gt 0) {
            return (& $refuse $reasons $check)
        }

        # The cache: written once into a new folder, then moved into place (P19).
        $cacheFolder = Join-Path -Path $CachePath -ChildPath "$ModuleName\$Version"
        $stagedHash = (Get-SqlWizardContentHash -Path $stagedModule).ContentHash
        if (Test-Path -LiteralPath $cacheFolder) {
            if ((Get-SqlWizardContentHash -Path $cacheFolder).ContentHash -ne $stagedHash) {
                return (& $refuse @("The step cache holds other files for $ModuleName $Version in $cacheFolder; an administrator of the PSU host must check that folder.") $check)
            }
        }
        else {
            $null = New-Item -Path (Split-Path -Path $cacheFolder -Parent) -ItemType Directory -Force
            $partial = "$cacheFolder.partial-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
            Copy-Item -LiteralPath $stagedModule -Destination $partial -Recurse -Force
            Move-Item -LiteralPath $partial -Destination $cacheFolder
        }
    }
    finally {
        Remove-Item -LiteralPath $stagingPath -Recurse -Force -ErrorAction SilentlyContinue
    }

    $moduleVersionId = [guid]::NewGuid().ToString()
    $newerImported = @($existing | Where-Object -FilterScript { [version]$_.Version -gt [version]$Version })
    $now = [datetime]::UtcNow.ToString('o')
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    $transaction = $connection.BeginTransaction()
    try {
        $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -CommandText 'INSERT INTO StepModuleVersion (Id, ModuleName, Version, SourceId, Hash, Status, ImportedAt, ImportedBy) VALUES ($Id, $ModuleName, $Version, $SourceId, $Hash, $Status, $ImportedAt, $ImportedBy);' -Parameter @{
            Id         = $moduleVersionId
            ModuleName = $ModuleName
            Version    = $Version
            SourceId   = $source.Id
            Hash       = $stagedHash
            Status     = if ($newerImported.Count -gt 0) { 'Deprecated' } else { 'Imported' }
            ImportedAt = $now
            ImportedBy = $Context.UserName
        }
        foreach ($step in $check.Steps) {
            $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -CommandText 'INSERT INTO StepVersion (Id, ModuleVersionId, Name, Version, Phase, OrderNumber, Scope, OwnerTeam, Manifest, Hash) VALUES ($Id, $ModuleVersionId, $Name, $Version, $Phase, $OrderNumber, $Scope, $OwnerTeam, $Manifest, $Hash);' -Parameter @{
                Id              = [guid]::NewGuid().ToString()
                ModuleVersionId = $moduleVersionId
                Name            = $step.Name
                Version         = [string]$step.Manifest['Version']
                Phase           = [string]$step.Manifest['Phase']
                OrderNumber     = [int]$step.Manifest['Order']
                Scope           = [string]$step.Manifest['Scope']
                OwnerTeam       = [string]$step.Manifest['OwnerTeam']
                Manifest        = ConvertTo-Json -InputObject $step.Manifest -Depth 16 -Compress
                Hash            = (Get-SqlWizardContentHash -Path (Join-Path -Path $cacheFolder -ChildPath "Steps\$($step.Name)")).ContentHash
            }
        }
        if ($newerImported.Count -eq 0) {
            foreach ($older in @($existing | Where-Object -FilterScript { $_.Status -eq 'Imported' -and [version]$_.Version -lt [version]$Version })) {
                $null = Invoke-SqlWizardQuery -Connection $connection -Transaction $transaction -As NonQuery -CommandText "UPDATE StepModuleVersion SET Status = 'Deprecated' WHERE ModuleName = `$ModuleName AND Version = `$Version;" -Parameter @{ ModuleName = $ModuleName; Version = $older.Version }
            }
        }
        $transaction.Commit()
    }
    catch {
        $transaction.Rollback()
        throw
    }
    finally {
        $transaction.Dispose()
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) imported $ModuleName $Version from $($source.Name)." -Tag 'StepLibrary', 'Audit' -Data @{ Module = $ModuleName; Version = $Version; Hash = $stagedHash; Source = $source.Name; UserName = $Context.UserName }
    [pscustomobject]@{
        PSTypeName      = 'SqlWizard.StepImport'
        Status          = 'Imported'
        ModuleName      = $ModuleName
        Version         = $Version
        ModuleVersionId = $moduleVersionId
        Hash            = $stagedHash
        Reasons         = [string[]]@()
        Check           = $check
    }
}
