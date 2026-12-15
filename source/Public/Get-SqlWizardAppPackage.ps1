function Get-SqlWizardAppPackage {
    <#
    .SYNOPSIS
        Lists the generated packages of an install definition.

    .DESCRIPTION
        Returns the packages of every saved version of an install definition,
        newest version first, with the version number, the zip file name and
        path, the content hash, the creator, and whether the file still exists.
        With -IncludeContent each package also lists the files inside the zip.
        Uses the signed-in PSU user and roles. Needs the Read permission on
        the definition's customer, so readers can download packages.

    .PARAMETER DefinitionId
        ID of the install definition whose packages are listed.

    .PARAMETER IncludeContent
        Adds the list of files inside each zip as the Files property.

    .EXAMPLE
        Get-SqlWizardAppPackage -DefinitionId $DefinitionId -IncludeContent

        Lists the packages of the definition with their content.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $DefinitionId,

        [Parameter()]
        [switch]
        $IncludeContent
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $definition = Get-SqlWizardDefinition -Context $context -Id $DefinitionId
    if (-not $definition) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Install definition '$DefinitionId' was not found.")
    }

    foreach ($definitionVersion in Get-SqlWizardDefinitionVersion -Context $context -DefinitionId $DefinitionId) {
        foreach ($package in Get-SqlWizardPackage -Context $context -DefinitionVersionId $definitionVersion.Id) {
            $exists = [bool]($package.FilePath -and (Test-Path -LiteralPath $package.FilePath -PathType Leaf))
            $files = if ($IncludeContent -and $exists) {
                Add-Type -AssemblyName System.IO.Compression.FileSystem
                $zip = [System.IO.Compression.ZipFile]::OpenRead($package.FilePath)
                try {
                    @($zip.Entries | Where-Object -FilterScript { $_.Name } | ForEach-Object -Process { $_.FullName } | Sort-Object)
                }
                finally {
                    $zip.Dispose()
                }
            }
            [pscustomobject]@{
                PSTypeName       = 'SqlWizard.AppPackage'
                Id               = $package.Id
                Version          = $definitionVersion.Version
                FileName         = if ($package.FilePath) { Split-Path -Path $package.FilePath -Leaf }
                FilePath         = $package.FilePath
                Exists           = $exists
                ContentHash      = $package.ContentHash
                GeneratorVersion = $package.GeneratorVersion
                CreatedAt        = $package.CreatedAt
                CreatedBy        = $package.CreatedBy
                Files            = @($files)
            }
        }
    }
}
