function Copy-SqlWizardAppDefinition {
    <#
    .SYNOPSIS
        Clones the latest saved version of a definition into a new definition, for the definitions page.

    .DESCRIPTION
        Called from a customer's definitions page; the user comes from the
        app's $User and $Roles, never from a parameter. Creates a new install
        definition for the same customer and site profile and gives it a
        draft at step 1 with the topology, SQL Server version, and answers of
        the source's latest saved version (spec rule W3). The draft keeps the
        number of nodes but clears their computer names, memory, cores, and
        volumes, because they describe the source's servers; the engineer
        enters the new servers on step 1. Version 1 of the clone is created
        only when the engineer saves it, so no version ever names the
        source's servers. Needs the Author permission on the customer; a
        definition the caller cannot see is reported as not found.

    .PARAMETER DefinitionId
        ID of the install definition to clone. It needs at least one saved version.

    .PARAMETER Name
        Name of the new install definition: 1 to 63 letters, digits, or
        hyphens, unique within the customer.

    .PARAMETER Owner
        Person or team responsible for the new definition. Defaults to the
        owner of the source definition.

    .EXAMPLE
        Copy-SqlWizardAppDefinition -DefinitionId $definition.Id -Name 'SQL-DEV-02'

        Creates SQL-DEV-02 with the answers of the source's latest version and returns it.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $DefinitionId,

        [Parameter(Mandatory)]
        [string]
        $Name,

        [Parameter()]
        [string]
        $Owner
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState

    $source = Get-SqlWizardDefinition -Context $context -Id $DefinitionId
    if (-not $source) {
        throw [System.Management.Automation.ItemNotFoundException]::new("Install definition '$DefinitionId' was not found.")
    }
    if ($source.Permission -ne 'Author') {
        throw [System.UnauthorizedAccessException]::new("Cloning needs the Author permission on customer $($source.CustomerName).")
    }
    if ($source.LatestVersion -lt 1) {
        throw [System.InvalidOperationException]::new("$($source.Name) has no saved version yet. Save it in the wizard before cloning it.")
    }

    $nameError = Test-SqlWizardValue -Kind DefinitionName -Value $Name
    if ($nameError) {
        throw [System.ArgumentException]::new($nameError)
    }
    $Owner = if ([string]::IsNullOrWhiteSpace($Owner)) { $source.Owner } else { $Owner.Trim() }

    if (-not $PSCmdlet.ShouldProcess($Name, "Clone version $($source.LatestVersion) of $($source.Name)")) {
        return
    }

    $version = Get-SqlWizardDefinitionVersion -Context $context -DefinitionId $DefinitionId -Version $source.LatestVersion
    $definitionParameters = @{
        Context    = $context
        CustomerId = $source.CustomerId
        Name       = $Name
        Owner      = $Owner
        Confirm    = $false
    }
    if (@($source.Profiles).Count -gt 0) {
        $definitionParameters['ProfileId'] = [string[]]@($source.Profiles.ProfileId)
    }
    $definition = New-SqlWizardDefinition @definitionParameters

    # The node facts belong to the source's servers; only their number carries over.
    $document = @{
        topology   = $version.Topology
        sqlVersion = $version.SqlVersion
        nodes      = @(foreach ($node in $version.Nodes) {
                @{ ComputerName = ''; MemoryGB = $null; LogicalCores = $null; Volumes = @() }
            })
        answers    = $version.Answers
    }
    Set-SqlWizardDefinitionDraft -Context $context -DefinitionId $definition.Id -CurrentStep 1 -Answers $document -Confirm:$false

    Write-PSFMessage -Level Verbose -Message "$($context.UserName) cloned version $($source.LatestVersion) of $($source.Name) into install definition $Name." -Tag 'Definition', 'Audit' -Data @{ SourceDefinitionId = $DefinitionId; SourceVersionId = $version.Id; DefinitionId = $definition.Id; UserName = $context.UserName }
    Get-SqlWizardDefinition -Context $context -Id $definition.Id
}
