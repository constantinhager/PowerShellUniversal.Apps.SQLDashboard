function Set-SqlWizardDefinitionDraft {
    <#
    .SYNOPSIS
        Saves the caller's in-progress wizard answers for one install definition.

    .DESCRIPTION
        Stores the answers and the current wizard step as the caller's draft of
        the definition, replacing the previous draft. There is one draft per
        definition and user, so the wizard can save after every step. Drafts
        never change saved definition versions. The caller needs the Author
        permission on the definition's customer; a definition the caller cannot
        access is reported as not found.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

    .PARAMETER DefinitionId
        ID of the install definition the draft belongs to.

    .PARAMETER CurrentStep
        Zero-based index of the wizard step the user reached.

    .PARAMETER Answers
        Wizard answers collected so far, stored as JSON.

    .EXAMPLE
        Set-SqlWizardDefinitionDraft -Context $context -DefinitionId $definition.Id -CurrentStep 2 -Answers @{ topology = 'Standalone' }

        Saves the draft after the user finished step 2.

    .OUTPUTS
        None
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([void])]
    param (
        [Parameter(Mandatory)]
        [PSTypeName('SqlWizard.DataContext')]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $DefinitionId,

        [Parameter(Mandatory)]
        [ValidateRange(0, 100)]
        [int]
        $CurrentStep,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Answers
    )

    if (-not $PSCmdlet.ShouldProcess($DefinitionId, 'Save draft')) {
        return
    }

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        if (-not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Definition -Id $DefinitionId -Permission Author)) {
            throw [System.Management.Automation.ItemNotFoundException]::new("Install definition '$DefinitionId' was not found.")
        }

        $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText @'
INSERT INTO DefinitionDraft (DefinitionId, UserName, CurrentStep, Answers, UpdatedAt)
VALUES ($DefinitionId, $UserName, $CurrentStep, $Answers, $UpdatedAt)
ON CONFLICT (DefinitionId, UserName) DO UPDATE SET
    CurrentStep = excluded.CurrentStep,
    Answers = excluded.Answers,
    UpdatedAt = excluded.UpdatedAt;
'@ -Parameter @{
            DefinitionId = $DefinitionId
            UserName     = $Context.UserName
            CurrentStep  = $CurrentStep
            Answers      = ConvertTo-Json -InputObject $Answers -Depth 32 -Compress
            UpdatedAt    = [datetime]::UtcNow.ToString('o')
        }
    }
    finally {
        $connection.Dispose()
    }
}
