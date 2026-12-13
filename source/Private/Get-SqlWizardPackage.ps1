function Get-SqlWizardPackage {
    <#
    .SYNOPSIS
        Returns generated packages the caller may download.

    .DESCRIPTION
        Returns one package by ID, or the packages of one definition version,
        newest first. The download page reads the file path through this
        function, so downloading by a guessed ID of another customer finds
        nothing. A package the caller cannot read is never returned.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

    .PARAMETER Id
        ID of one package, for example from the download link.

    .PARAMETER DefinitionVersionId
        ID of the definition version whose packages are returned.

    .EXAMPLE
        $package = Get-SqlWizardPackage -Context $context -Id $packageId

        Returns the package to download, or nothing.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(DefaultParameterSetName = 'ById')]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory, ParameterSetName = 'ById')]
        [ValidateNotNullOrEmpty()]
        [string]
        $Id,

        [Parameter(Mandatory, ParameterSetName = 'ByVersion')]
        [ValidateNotNullOrEmpty()]
        [string]
        $DefinitionVersionId
    )

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $access = Get-SqlWizardCustomerAccess -Context $Context -Connection $connection
        if ($access.Count -eq 0) {
            return
        }

        $queryParameters = @{
            Allowed             = ConvertTo-Json -InputObject @($access.Keys) -Compress
            Id                  = if ($PSCmdlet.ParameterSetName -eq 'ById') { $Id } else { $null }
            DefinitionVersionId = if ($PSCmdlet.ParameterSetName -eq 'ByVersion') { $DefinitionVersionId } else { $null }
        }
        $rows = Invoke-SqlWizardQuery -Connection $connection -Parameter $queryParameters -CommandText @'
SELECT p.Id, p.DefinitionVersionId, d.CustomerId, p.ContentHash, p.GeneratorVersion, p.FilePath, p.CreatedAt, p.CreatedBy
FROM Package p
JOIN DefinitionVersion v ON v.Id = p.DefinitionVersionId
JOIN InstallDefinition d ON d.Id = v.DefinitionId
WHERE d.CustomerId IN (SELECT value FROM json_each($Allowed))
  AND ($Id IS NULL OR p.Id = $Id)
  AND ($DefinitionVersionId IS NULL OR p.DefinitionVersionId = $DefinitionVersionId)
ORDER BY p.CreatedAt DESC;
'@

        foreach ($row in $rows) {
            [pscustomobject]@{
                PSTypeName          = 'SqlWizard.Package'
                Id                  = $row.Id
                DefinitionVersionId = $row.DefinitionVersionId
                CustomerId          = $row.CustomerId
                ContentHash         = $row.ContentHash
                GeneratorVersion    = $row.GeneratorVersion
                FilePath            = $row.FilePath
                CreatedAt           = $row.CreatedAt
                CreatedBy           = $row.CreatedBy
            }
        }
    }
    finally {
        $connection.Dispose()
    }
}
