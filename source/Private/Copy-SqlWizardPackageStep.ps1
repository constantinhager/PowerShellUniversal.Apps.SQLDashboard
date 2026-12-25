function Copy-SqlWizardPackageStep {
    <#
    .SYNOPSIS
        Copies one pinned custom step from the step cache into a staged package.

    .DESCRIPTION
        Copies the folder <CachePath>\<Module>\<ModuleVersion>\Steps\<Name>
        to Steps/<Name> below the staged package and checks that the copy has
        the content hash the definition version pinned (plan WP13, P19). The
        step files are copied as bytes only: nothing is loaded or run (plan
        P18). Refuses a step whose name a built-in step of the package
        already uses, a missing cache folder, and files that differ from the
        pinned ones. Returns the package paths of the copied files.

    .PARAMETER Step
        Pinned step from Get-SqlWizardDefinitionVersion CustomSteps, with
        Name, ModuleName, ModuleVersion, and Hash.

    .PARAMETER Destination
        Root folder of the staged package that receives Steps/<Name>.

    .PARAMETER CachePath
        Folder of the step cache with <Module>\<Version> below it. Defaults to
        the setting SqlInstallWizard.Step.CachePath.

    .EXAMPLE
        Copy-SqlWizardPackageStep -Step $version.CustomSteps[0] -Destination $stagingPath

        Copies the first pinned step into the staged package and returns its file paths.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Step,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Destination,

        [Parameter()]
        [string]
        $CachePath
    )

    if ([string]::IsNullOrWhiteSpace($CachePath)) {
        $CachePath = Get-PSFConfigValue -FullName 'SqlInstallWizard.Step.CachePath'
    }
    $name = [string]$Step.Name
    $sourceFolder = Join-Path -Path $CachePath -ChildPath "$($Step.ModuleName)\$($Step.ModuleVersion)\Steps\$name"
    if (-not (Test-Path -LiteralPath $sourceFolder -PathType Container)) {
        throw [System.InvalidOperationException]::new("The package was not generated: the step cache has no folder for step $name of $($Step.ModuleName) $($Step.ModuleVersion). An administrator of the PSU host checks $sourceFolder.")
    }
    $targetFolder = Join-Path -Path $Destination -ChildPath "Steps\$name"
    if (Test-Path -LiteralPath $targetFolder) {
        throw [System.InvalidOperationException]::new("The package was not generated: the custom step $name has the name of a built-in step.")
    }

    $sourceRoot = [System.IO.Path]::GetFullPath($sourceFolder).TrimEnd([System.IO.Path]::DirectorySeparatorChar)
    $copied = foreach ($stepFile in Get-ChildItem -LiteralPath $sourceRoot -Recurse -File -Force) {
        $relativePath = $stepFile.FullName.Substring($sourceRoot.Length + 1)
        $targetPath = Join-Path -Path $targetFolder -ChildPath $relativePath
        $null = New-Item -Path (Split-Path -Path $targetPath -Parent) -ItemType Directory -Force
        Copy-Item -LiteralPath $stepFile.FullName -Destination $targetPath
        "Steps/$name/" + $relativePath.Replace('\', '/')
    }

    $copiedHash = (Get-SqlWizardContentHash -Path $targetFolder).ContentHash
    if ($copiedHash -ne [string]$Step.Hash) {
        Write-PSFMessage -Level Warning -Message "The step cache holds other files for $name of $($Step.ModuleName) $($Step.ModuleVersion) than the definition version pinned." -Tag 'Package', 'Step' -Data @{ Step = $name; Module = $Step.ModuleName; ModuleVersion = $Step.ModuleVersion; Expected = $Step.Hash; Actual = $copiedHash }
        throw [System.InvalidOperationException]::new("The package was not generated: the files of step $name in the step cache differ from the ones the version pinned. An administrator of the PSU host checks $sourceFolder.")
    }
    foreach ($copiedPath in $copied) {
        $copiedPath
    }
}
