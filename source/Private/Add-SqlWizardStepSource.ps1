function Add-SqlWizardStepSource {
    <#
    .SYNOPSIS
        Registers a source the step library imports step modules from.

    .DESCRIPTION
        Adds a PSResourceGet repository or a folder as a step source. A
        repository is named as PSResourceGet knows it for the account the PSU
        service runs as (Manage > Modules > Sources lists them); the app never
        registers a repository itself. A folder holds one folder per module,
        <Module>\<Version>\<Module>.psd1 or <Module>\<Module>.psd1, for
        example a Git working copy of the step modules. Only an Administrator
        may add a source.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext.

    .PARAMETER Name
        Display name of the source, unique in the library.

    .PARAMETER Kind
        Repository for a PSResourceGet repository, Folder for a folder.

    .PARAMETER Location
        The repository name, or the full path of the folder.

    .EXAMPLE
        Add-SqlWizardStepSource -Context $context -Name 'Lab feed' -Kind Repository -Location SqlWizardFeed

        Registers the repository SqlWizardFeed as the step source Lab feed.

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
        [ValidatePattern('^\S(.{0,62}\S)?$')]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [ValidateSet('Repository', 'Folder')]
        [string]
        $Kind,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $Location
    )

    if (-not $Context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator manages the step library.')
    }
    $Location = $Location.Trim()
    if ($Kind -eq 'Repository' -and $Location -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$') {
        throw [System.ArgumentException]::new('Name the repository as PSResourceGet knows it, for example SqlWizardFeed.')
    }
    if ($Kind -eq 'Folder' -and -not [System.IO.Path]::IsPathFullyQualified($Location)) {
        throw [System.ArgumentException]::new('Give the full path of the folder, for example \\server\share\steps or D:\StepModules.')
    }
    if (-not $PSCmdlet.ShouldProcess($Name, "Register the step source $Kind $Location")) {
        return
    }

    $id = [guid]::NewGuid().ToString()
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        $exists = Invoke-SqlWizardQuery -Connection $connection -As Scalar -CommandText 'SELECT COUNT(*) FROM StepSource WHERE Name = $Name;' -Parameter @{ Name = $Name }
        if ([int]$exists -gt 0) {
            throw [System.ArgumentException]::new("A step source named $Name exists already.")
        }
        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'INSERT INTO StepSource (Id, Name, Kind, Location, CreatedAt, CreatedBy) VALUES ($Id, $Name, $Kind, $Location, $CreatedAt, $CreatedBy);' -Parameter @{
            Id        = $id
            Name      = $Name
            Kind      = $Kind
            Location  = $Location
            CreatedAt = [datetime]::UtcNow.ToString('o')
            CreatedBy = $Context.UserName
        }
    }
    finally {
        $connection.Dispose()
    }
    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) registered the step source $Name ($Kind $Location)." -Tag 'StepLibrary', 'Audit' -Data @{ Source = $Name; Kind = $Kind; Location = $Location; UserName = $Context.UserName }
    Get-SqlWizardStepSource -Context $Context -Id $id
}
