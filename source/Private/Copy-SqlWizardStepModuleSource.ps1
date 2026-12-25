function Copy-SqlWizardStepModuleSource {
    <#
    .SYNOPSIS
        Copies one step module version from its source into a staging folder.

    .DESCRIPTION
        Fetches the files of a step module version without loading them: from
        a repository with Save-PSResource, which only downloads and unpacks
        (the PSGetModuleInfo.xml it adds is removed, so the files and their
        hash depend on the module alone), or from a folder by copying it.
        Returns the staging folder that holds <Module>.psd1.

    .PARAMETER Source
        Step source from Get-SqlWizardStepSource.

    .PARAMETER ModuleName
        Name of the module, SqlInstallSteps.<Name>.

    .PARAMETER Version
        Version of the module, for example 1.0.0.

    .PARAMETER StagingPath
        Empty folder to copy into; created when it does not exist.

    .EXAMPLE
        Copy-SqlWizardStepModuleSource -Source $source -ModuleName SqlInstallSteps.Lab -Version 1.0.0 -StagingPath $staging

        Returns the folder of SqlInstallSteps.Lab 1.0.0 under the staging folder.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.StepSource')]
        [System.Object]
        $Source,

        [Parameter(Mandatory)]
        [ValidatePattern('^SqlInstallSteps\.[A-Za-z][A-Za-z0-9]{0,62}$')]
        [string]
        $ModuleName,

        [Parameter(Mandatory)]
        [ValidatePattern('^\d{1,9}\.\d{1,9}\.\d{1,9}$')]
        [string]
        $Version,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $StagingPath
    )

    # Save-PSResource -Path needs a folder that exists.
    $null = New-Item -Path $StagingPath -ItemType Directory -Force
    $target = Join-Path -Path $StagingPath -ChildPath "$ModuleName\$Version"
    if ($Source.Kind -eq 'Repository') {
        Save-PSResource -Name $ModuleName -Version $Version -Repository $Source.Location -Path $StagingPath -TrustRepository -SkipDependencyCheck -ErrorAction Stop
        Get-ChildItem -LiteralPath $target -Filter 'PSGetModuleInfo.xml' -File -Force -ErrorAction SilentlyContinue | Remove-Item -Force
    }
    else {
        $moduleFolder = Join-Path -Path $Source.Path -ChildPath $ModuleName
        $candidates = @(Join-Path -Path $moduleFolder -ChildPath $Version; $moduleFolder)
        $found = $null
        foreach ($candidate in $candidates) {
            $manifestPath = Join-Path -Path $candidate -ChildPath "$ModuleName.psd1"
            if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
                $candidateVersion = try { [string](Import-PowerShellDataFile -LiteralPath $manifestPath -ErrorAction Stop)['ModuleVersion'] } catch { $null }
                if ($candidateVersion -eq $Version) {
                    $found = $candidate
                    break
                }
            }
        }
        if (-not $found) {
            throw [System.Management.Automation.ItemNotFoundException]::new("$ModuleName $Version is not in the folder $($Source.Path).")
        }
        $null = New-Item -Path $target -ItemType Directory -Force
        Get-ChildItem -LiteralPath $found -Force | Copy-Item -Destination $target -Recurse -Force
    }
    if (-not (Test-Path -LiteralPath (Join-Path -Path $target -ChildPath "$ModuleName.psd1") -PathType Leaf)) {
        throw [System.Management.Automation.ItemNotFoundException]::new("The source $($Source.Name) gave no module $ModuleName $Version.")
    }
    $target
}
