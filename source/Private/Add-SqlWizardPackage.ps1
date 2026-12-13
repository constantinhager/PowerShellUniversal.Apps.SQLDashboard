function Add-SqlWizardPackage {
    <#
    .SYNOPSIS
        Records a generated install package of one definition version.

    .DESCRIPTION
        Inserts a package row with the content hash, the generator version, and
        the path of the package file, and returns it. The package generator
        calls this after it wrote the file. The caller needs the Author
        permission on the version's customer; a version the caller cannot
        access is reported as not found.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

    .PARAMETER DefinitionVersionId
        ID of the definition version the package was generated from.

    .PARAMETER ContentHash
        Content hash over the sorted path and SHA-256 lines of the package files
        (plan P10), as a hexadecimal string.

    .PARAMETER GeneratorVersion
        Module version that generated the package.

    .PARAMETER FilePath
        Full path of the package zip file on the PSU host.

    .EXAMPLE
        Add-SqlWizardPackage -Context $context -DefinitionVersionId $version.Id -ContentHash $hash -GeneratorVersion '0.2.0' -FilePath $zipPath

        Records the package that was just generated.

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
        $DefinitionVersionId,

        [Parameter(Mandatory)]
        [ValidatePattern('^[0-9A-Fa-f]{64}$')]
        [string]
        $ContentHash,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $GeneratorVersion,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $FilePath
    )

    $packageId = [guid]::NewGuid().ToString()
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        if (-not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType DefinitionVersion -Id $DefinitionVersionId -Permission Author)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Definition version '$DefinitionVersionId' was not found.")
        }

        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'INSERT INTO Package (Id, DefinitionVersionId, ContentHash, GeneratorVersion, FilePath, CreatedAt, CreatedBy) VALUES ($Id, $DefinitionVersionId, $ContentHash, $GeneratorVersion, $FilePath, $CreatedAt, $CreatedBy);' -Parameter @{
            Id                  = $packageId
            DefinitionVersionId = $DefinitionVersionId
            ContentHash         = $ContentHash.ToUpperInvariant()
            GeneratorVersion    = $GeneratorVersion
            FilePath            = $FilePath
            CreatedAt           = [datetime]::UtcNow.ToString('o')
            CreatedBy           = $Context.UserName
        }
    }
    finally {
        $connection.Dispose()
    }

    Get-SqlWizardPackage -Context $Context -Id $packageId
}
