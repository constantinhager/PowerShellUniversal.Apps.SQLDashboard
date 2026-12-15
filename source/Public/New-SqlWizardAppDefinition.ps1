function New-SqlWizardAppDefinition {
    <#
    .SYNOPSIS
        Creates an install definition and its first draft, for the start page.

    .DESCRIPTION
        Called from the start page; the user comes from the app's $User and
        $Roles, never from a parameter. Creates the install definition for
        the customer and saves the user's first draft with the defaults of a
        new definition, so the wizard opens at step 1 and the definition
        appears as Draft on the start page. Needs the Author permission on
        the customer: a Reader is refused, and a customer the user cannot see
        is reported as not found.

    .PARAMETER CustomerId
        ID of the customer that owns the definition.

    .PARAMETER Name
        Name of the definition: 1 to 63 letters, digits, or hyphens, unique
        within the customer.

    .PARAMETER Owner
        Person or team responsible for the definition. Defaults to the
        signed-in user.

    .EXAMPLE
        $definition = New-SqlWizardAppDefinition -CustomerId $customerId -Name 'SQL-DEV-01'

        Creates the definition and returns it; the page then opens the wizard for $definition.Id.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $CustomerId,

        [Parameter(Mandatory)]
        [string]
        $Name,

        [Parameter()]
        [string]
        $Owner
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState

    $nameError = Test-SqlWizardValue -Kind DefinitionName -Value $Name
    if ($nameError) {
        throw [System.ArgumentException]::new($nameError)
    }
    if ([string]::IsNullOrWhiteSpace($Owner)) {
        $Owner = $context.UserName
    }

    if (-not $PSCmdlet.ShouldProcess($Name, 'Create install definition')) {
        return
    }

    $definition = New-SqlWizardDefinition -Context $context -CustomerId $CustomerId -Name $Name -Owner $Owner.Trim() -Confirm:$false
    $state = Get-SqlWizardDraftState -Context $context -DefinitionId $definition.Id
    $document = @{ topology = $state.Topology; sqlVersion = $state.SqlVersion; nodes = @($state.Nodes); answers = $state.Answers }
    Set-SqlWizardDefinitionDraft -Context $context -DefinitionId $definition.Id -CurrentStep 1 -Answers $document -Confirm:$false

    Write-PSFMessage -Level Verbose -Message "$($context.UserName) created install definition $Name." -Tag 'Definition', 'Audit' -Data @{ DefinitionId = $definition.Id; CustomerId = $CustomerId; UserName = $context.UserName }
    Get-SqlWizardDefinition -Context $context -Id $definition.Id
}
