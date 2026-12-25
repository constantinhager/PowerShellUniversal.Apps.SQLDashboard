function Find-SqlWizardStepModule {
    <#
    .SYNOPSIS
        Lists the step module versions a step source offers.

    .DESCRIPTION
        Searches one step source for modules named SqlInstallSteps.<Name>
        and returns every stable version with whether the library imported
        it already. A repository is searched with Find-PSResource; a folder
        is read as <Module>\<Version>\<Module>.psd1 or <Module>\<Module>.psd1
        with Import-PowerShellDataFile. Nothing is downloaded or run. Only an
        Administrator may search.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER SourceId
        ID of the step source, from Get-SqlWizardStepSource.

    .EXAMPLE
        Find-SqlWizardStepModule -Context $context -SourceId $sourceId

        Lists the step module versions of the source.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $SourceId
    )

    $source = Get-SqlWizardStepSource -Context $Context -Id $SourceId
    if (-not $source) {
        throw [System.Management.Automation.ItemNotFoundException]::new("The step source $SourceId does not exist.")
    }
    $rule = Get-SqlWizardStepManifestRule
    $found = switch ($source.Kind) {
        'Repository' {
            $names = @(Find-PSResource -Name 'SqlInstallSteps.*' -Repository $source.Location -Type Module -ErrorAction Stop | ForEach-Object -Process { $_.Name } | Sort-Object -Unique)
            foreach ($moduleName in $names) {
                foreach ($resource in @(Find-PSResource -Name $moduleName -Version '*' -Repository $source.Location -Type Module -ErrorAction Stop)) {
                    if (-not $resource.Prerelease) {
                        [pscustomobject]@{ ModuleName = $resource.Name; Version = [string]$resource.Version }
                    }
                }
            }
        }
        default {
            foreach ($moduleFolder in @(Get-ChildItem -LiteralPath $source.Path -Directory -ErrorAction Stop | Where-Object -FilterScript { $_.Name -match $rule.ModuleNamePattern })) {
                $manifests = @(Get-ChildItem -LiteralPath $moduleFolder.FullName -Filter "$($moduleFolder.Name).psd1" -File -Recurse -Depth 1 -ErrorAction SilentlyContinue)
                foreach ($manifest in $manifests) {
                    $version = try { [string](Import-PowerShellDataFile -LiteralPath $manifest.FullName -ErrorAction Stop)['ModuleVersion'] } catch { $null }
                    if ($version -match $rule.VersionPattern) {
                        [pscustomobject]@{ ModuleName = $moduleFolder.Name; Version = $version }
                    }
                }
            }
        }
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $imported = @{}
        foreach ($row in Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT ModuleName, Version, Status FROM StepModuleVersion;') {
            $imported["$($row.ModuleName)|$($row.Version)".ToLowerInvariant()] = $row.Status
        }
    }
    finally {
        $connection.Dispose()
    }
    foreach ($item in @($found | Sort-Object -Property ModuleName, @{ Expression = { [version]$_.Version }; Descending = $true } -Unique)) {
        $status = $imported["$($item.ModuleName)|$($item.Version)".ToLowerInvariant()]
        [pscustomobject]@{
            PSTypeName = 'SqlWizard.StepModuleOffer'
            SourceId   = $source.Id
            ModuleName = $item.ModuleName
            Version    = $item.Version
            IsImported = [bool]$status
            Status     = $status
        }
    }
}
