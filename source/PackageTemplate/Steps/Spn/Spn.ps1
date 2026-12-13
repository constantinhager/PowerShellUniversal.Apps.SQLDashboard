function Get-SqlStepSpnMissing {
    <#
    .SYNOPSIS
        Returns the required service principal names of the instance that are not registered.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepSpnMissing -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $credential = Get-SqlInstallCredentialParameter -Context $Context
    Test-DbaSpn -ComputerName $Context.ComputerName @credential -EnableException |
        Where-Object -FilterScript { $_.InstanceName -eq $Context.Settings['instanceName'] -and -not $_.IsSet }
}

function Test-SqlStepSpnApplicable {
    <#
    .SYNOPSIS
        Applies when the definition asks to register service principal names.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepSpnApplicable -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $Context.Settings['registerSpn'] -eq $true
}

function Test-SqlStepSpn {
    <#
    .SYNOPSIS
        Tests that every required service principal name is registered.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepSpn -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    @(Get-SqlStepSpnMissing -Context $Context).Count -eq 0
}

function Set-SqlStepSpn {
    <#
    .SYNOPSIS
        Registers the missing service principal names.

    .DESCRIPTION
        When the run identity has no right to write them in Active Directory,
        returns a warning with the setspn commands for the AD team instead of
        failing (spec: Execute where possible, otherwise Verify and report).

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepSpn -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $credential = Get-SqlInstallCredentialParameter -Context $Context
    $failed = [System.Collections.Generic.List[string]]::new()
    foreach ($spn in Get-SqlStepSpnMissing -Context $Context) {
        if (-not $PSCmdlet.ShouldProcess($spn.RequiredSPN, "Register for $($spn.InstanceServiceAccount)")) {
            continue
        }
        try {
            $null = Set-DbaSpn -SPN $spn.RequiredSPN -ServiceAccount $spn.InstanceServiceAccount @credential -EnableException -Confirm:$false
        }
        catch {
            $failed.Add("setspn -S $($spn.RequiredSPN) $($spn.InstanceServiceAccount)")
        }
    }

    if ($failed.Count -gt 0) {
        return @{ Status = 'Warning'; Message = "The run identity cannot register $($failed.Count) SPN(s). Ask the AD team to run: $($failed -join '; ')" }
    }
    @{}
}
