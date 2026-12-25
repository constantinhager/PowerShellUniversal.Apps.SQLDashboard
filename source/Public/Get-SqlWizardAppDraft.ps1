function Get-SqlWizardAppDraft {
    <#
    .SYNOPSIS
        Returns the wizard state of an install definition for the signed-in user.

    .DESCRIPTION
        Called from the wizard page; the user comes from the app's $User and
        $Roles, never from a parameter. Returns the user's own draft of the
        definition: topology, SQL Server version, nodes, the other answers,
        and the wizard step the user reached. Without a draft, the state
        starts from the latest saved version, or from defaults for a new
        definition (Standalone, the Engine feature, the default instance).
        Also returns the definition and the user's permission on it, Read or
        Author, the chosen profiles (ProfileIds, Layers), and ProfileLayers:
        the customer's layers in merge order with their profiles (Id, Name),
        from which step 1 chooses at most one per layer (phase 2 plan P33),
        and ExecutionModes: per owner team the mode the chosen profiles set,
        with its origin (P43), and OwnerTeams: the names of the teams the
        customer added; a step of a team not added runs with the SQL team
        (P42). A definition the user cannot access is
        reported as not found.

    .PARAMETER DefinitionId
        ID of the install definition.

    .EXAMPLE
        $state = Get-SqlWizardAppDraft -DefinitionId $DefinitionId

        Returns the state the wizard page renders, for example $state.CurrentStep.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $DefinitionId
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $state = Get-SqlWizardDraftState -Context $context -DefinitionId $DefinitionId
    $profileLayers = @(foreach ($layer in Get-SqlWizardProfileLayer -Context $context -CustomerId $state.Definition.CustomerId) {
            [pscustomobject]@{
                Id       = $layer.Id
                Name     = $layer.Name
                Profiles = @(foreach ($layerProfile in @($layer.Profiles)) { [pscustomobject]@{ Id = $layerProfile.Id; Name = $layerProfile.Name } })
            }
        })
    $state | Add-Member -NotePropertyName 'ProfileLayers' -NotePropertyValue $profileLayers
    $state | Add-Member -NotePropertyName 'OwnerTeams' -NotePropertyValue ([string[]]@(Get-SqlWizardOwnerTeam -Context $context -CustomerId $state.Definition.CustomerId | ForEach-Object -Process { $_.Name }))
    $state | Add-Member -NotePropertyName 'ExecutionModes' -NotePropertyValue (Get-SqlWizardExecutionMode -Layers $state.Layers) -PassThru
}
