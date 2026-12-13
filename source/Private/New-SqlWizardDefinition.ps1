function New-SqlWizardDefinition {
    <#
    .SYNOPSIS
        Creates an install definition for one customer.

    .DESCRIPTION
        Inserts the identity of an install definition: customer, optional site
        profile, name, and owner. The answers come later as drafts and saved
        definition versions. The caller needs the Author permission on the
        customer. A customer, or a site profile of another customer, that the
        caller cannot access is reported as not found.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

    .PARAMETER CustomerId
        ID of the customer that owns the definition.

    .PARAMETER Name
        Name of the definition: 1 to 63 letters, digits, or hyphens, starting
        with a letter or digit, unique within the customer regardless of case.

    .PARAMETER Owner
        Person or team responsible for the definition, shown in the definition list.

    .PARAMETER SiteProfileId
        ID of the site profile whose defaults the definition uses. The profile
        must belong to the same customer.

    .EXAMPLE
        New-SqlWizardDefinition -Context $context -CustomerId $customer.Id -Name 'SQL-Dev-01' -Owner 'DBA team'

        Creates the install definition SQL-Dev-01 for the customer.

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
        $CustomerId,

        [Parameter(Mandatory)]
        [ValidateScript({ -not (Test-SqlWizardValue -Kind DefinitionName -Value $_) })]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [ValidateLength(1, 256)]
        [string]
        $Owner,

        [Parameter()]
        [string]
        $SiteProfileId
    )

    if (-not $PSCmdlet.ShouldProcess($Name, 'Create install definition')) {
        return
    }

    $definitionId = [guid]::NewGuid().ToString()
    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        if (-not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Customer -Id $CustomerId -Permission Author)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Customer '$CustomerId' was not found.")
        }

        if ($SiteProfileId) {
            $siteCustomerId = Invoke-SqlWizardQuery -Connection $connection -As Scalar -CommandText 'SELECT e.CustomerId FROM SiteProfile s JOIN EnvironmentProfile e ON e.Id = s.EnvironmentProfileId WHERE s.Id = $Id;' -Parameter @{ Id = $SiteProfileId }
            if ($siteCustomerId -ne $CustomerId) {
                throw [System.Management.Automation.ItemNotFoundException]::new("Site profile '$SiteProfileId' was not found.")
            }
        }

        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText 'INSERT INTO InstallDefinition (Id, CustomerId, SiteProfileId, Name, Owner, CreatedAt, CreatedBy) VALUES ($Id, $CustomerId, $SiteProfileId, $Name, $Owner, $CreatedAt, $CreatedBy);' -Parameter @{
            Id            = $definitionId
            CustomerId    = $CustomerId
            SiteProfileId = if ($SiteProfileId) { $SiteProfileId } else { $null }
            Name          = $Name
            Owner         = $Owner
            CreatedAt     = [datetime]::UtcNow.ToString('o')
            CreatedBy     = $Context.UserName
        }
    }
    finally {
        $connection.Dispose()
    }

    Write-PSFMessage -Level Verbose -Message "$($Context.UserName) created install definition $Name for customer $CustomerId." -Tag 'Definition', 'Audit' -Data @{ DefinitionId = $definitionId; CustomerId = $CustomerId; UserName = $Context.UserName }
    Get-SqlWizardDefinition -Context $Context -Id $definitionId
}
