function Get-SqlWizardDefinitionDraft {
    <#
    .SYNOPSIS
        Returns the caller's own draft of one install definition.

    .DESCRIPTION
        Returns the in-progress answers and the current wizard step that the
        signed-in user saved for the definition. Drafts of other users are never
        returned. Returns nothing when there is no draft, or when the definition
        does not exist or belongs to a customer the caller cannot read.

    .PARAMETER Context
        Caller context from New-SqlWizardDataContext, with the user's PSU roles.

    .PARAMETER DefinitionId
        ID of the install definition the draft belongs to.

    .EXAMPLE
        $draft = Get-SqlWizardDefinitionDraft -Context $context -DefinitionId $definition.Id

        Restores the wizard at $draft.CurrentStep with $draft.Answers.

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
        $DefinitionId
    )

    $connection = Open-SqlWizardConnection -DatabasePath $Context.DatabasePath
    try {
        if (-not (Resolve-SqlWizardItemAccess -Context $Context -Connection $connection -ItemType Definition -Id $DefinitionId -Permission Read)) {
            return
        }

        $row = Invoke-SqlWizardQuery -Connection $connection -CommandText 'SELECT DefinitionId, UserName, CurrentStep, Answers, UpdatedAt FROM DefinitionDraft WHERE DefinitionId = $DefinitionId AND UserName = $UserName;' -Parameter @{
            DefinitionId = $DefinitionId
            UserName     = $Context.UserName
        }

        if ($row) {
            [pscustomobject]@{
                PSTypeName   = 'SqlWizard.DefinitionDraft'
                DefinitionId = $row.DefinitionId
                UserName     = $row.UserName
                CurrentStep  = [int]$row.CurrentStep
                Answers      = ConvertFrom-Json -InputObject $row.Answers -AsHashtable -NoEnumerate -Depth 32
                UpdatedAt    = $row.UpdatedAt
            }
        }
    }
    finally {
        $connection.Dispose()
    }
}
