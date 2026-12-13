function Get-SqlStepInstallMediaPair {
    <#
    .SYNOPSIS
        Pairs each media source folder with its folder on the node.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepInstallMediaPair -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $target = Get-SqlInstallMediaPath -Context $Context
    [pscustomobject]@{ Source = [string]$Context.Settings['mediaPath']; Destination = $target.Setup }
    if ($target.Updates) {
        [pscustomobject]@{ Source = [string]$Context.Settings['updatePath']; Destination = $target.Updates }
    }
}

function Test-SqlStepInstallMediaApplicable {
    <#
    .SYNOPSIS
        Applies in media mode Copy; in mode CredSSP setup reads the share.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepInstallMediaApplicable -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $Context.Settings['mediaMode'] -ceq 'Copy'
}

function Test-SqlStepInstallMedia {
    <#
    .SYNOPSIS
        Tests that every media file is on the node with the same SHA-256 hash.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepInstallMedia -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    foreach ($pair in Get-SqlStepInstallMediaPair -Context $Context) {
        $cacheKey = "SourceHash:$($pair.Source)"
        if (-not $Context.Cache.ContainsKey($cacheKey)) {
            $Context.Cache[$cacheKey] = Get-SqlInstallSourceFileHash -Path $pair.Source
        }
        $sourceHashes = $Context.Cache[$cacheKey]
        if ($sourceHashes.Count -eq 0) {
            throw "The media folder $($pair.Source) is empty or cannot be read from the run host."
        }

        $nodeHashes = Get-SqlInstallNodeFileHash -Context $Context -Path $pair.Destination
        foreach ($relativePath in $sourceHashes.Keys) {
            if ($nodeHashes[$relativePath] -ne $sourceHashes[$relativePath]) {
                return $false
            }
        }
    }
    $true
}

function Set-SqlStepInstallMedia {
    <#
    .SYNOPSIS
        Copies the media folders to the node over the WinRM session.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepInstallMedia -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    foreach ($pair in Get-SqlStepInstallMediaPair -Context $Context) {
        if ($PSCmdlet.ShouldProcess($Context.ComputerName, "Copy $($pair.Source) to $($pair.Destination)")) {
            Copy-SqlInstallMedia -Context $Context -Source $pair.Source -Destination $pair.Destination
        }
    }
    @{ Message = 'Copied the media to the node.' }
}
