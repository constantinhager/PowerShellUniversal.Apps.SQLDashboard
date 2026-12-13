function Test-SqlWizardTopology {
    <#
    .SYNOPSIS
        Checks the topology rules of a definition and returns the violations.

    .DESCRIPTION
        Returns one validation error per violated topology rule, or nothing.
        Phase 1 offers only the Standalone topology, with one or more
        independent nodes whose computer names are unique. Virtual accounts
        are refused for every other topology, because all nodes of an FCI or
        an availability group must run the instance as one domain identity.

    .PARAMETER Topology
        Topology of the definition: Standalone, FCI, AG, or AGOnFCI.

    .PARAMETER Answers
        Wizard answers; the rules read engineAccount and agentAccount.

    .PARAMETER Node
        Nodes of the definition, each with a ComputerName.

    .EXAMPLE
        Test-SqlWizardTopology -Topology AG -Answers @{ engineAccount = @{ type = 'Virtual' } } -Node @(@{ ComputerName = 'SQL1' })

        Returns two errors: AG is not offered in phase 1, and virtual accounts need a standalone server.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Topology,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Answers,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Object[]]
        $Node
    )

    $newError = {
        param ($StepNumber, $Field, $Message)
        [pscustomobject]@{
            PSTypeName = 'SqlWizard.ValidationError'
            Step       = $StepNumber
            Field      = $Field
            Message    = $Message
        }
    }

    if ($Topology -cne 'Standalone') {
        if ($Topology -cin 'FCI', 'AG', 'AGOnFCI') {
            & $newError 1 'topology' "Phase 1 offers only the Standalone topology; $Topology follows in phase 3."
        }
        else {
            & $newError 1 'topology' 'Choose Standalone, FCI, AG, or AGOnFCI.'
        }

        foreach ($accountField in 'engineAccount', 'agentAccount') {
            $account = $Answers[$accountField]
            if ($account -is [System.Collections.IDictionary] -and $account['type'] -ceq 'Virtual') {
                & $newError 4 "$accountField.type" 'Virtual accounts are offered only for a standalone server: every node of an FCI or an availability group must run the instance as one domain identity.'
            }
        }
    }

    if ($Node.Count -eq 0) {
        & $newError 1 'nodes' 'Add at least one node.'
    }

    $duplicateNames = $Node |
        Where-Object -FilterScript { -not [string]::IsNullOrWhiteSpace($_.ComputerName) } |
        Group-Object -Property { ([string]$_.ComputerName).ToUpperInvariant() } |
        Where-Object -FilterScript { $_.Count -gt 1 }
    foreach ($duplicate in $duplicateNames) {
        & $newError 1 'nodes' "The computer name $($duplicate.Name) appears more than once."
    }
}
