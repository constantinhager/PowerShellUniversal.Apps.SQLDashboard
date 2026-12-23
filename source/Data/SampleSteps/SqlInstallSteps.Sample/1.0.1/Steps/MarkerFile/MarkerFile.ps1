function Get-SqlStepMarkerFileText {
    <#
    .SYNOPSIS
        Returns the line the sample step writes.

    .PARAMETER Context
        Run context of the node: ComputerName, Settings, an optional
        Credential, and the optional step parameters in Parameters.

    .EXAMPLE
        Get-SqlStepMarkerFileText -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $parameters = if ($Context.PSObject.Properties['Parameters']) { $Context.Parameters } else { $null }
    $text = if ($parameters -is [System.Collections.IDictionary]) { [string]$parameters['Text'] } else { '' }
    if ([string]::IsNullOrWhiteSpace($text)) { 'Written by the sample step of the SQL Install Wizard.' } else { $text.Trim() }
}

function Invoke-SqlStepMarkerFileCommand {
    <#
    .SYNOPSIS
        Runs a script block on the node, with the credential of the run when there is one.

    .PARAMETER Context
        Run context of the node.

    .PARAMETER ScriptBlock
        The script block to run on the node.

    .PARAMETER ArgumentList
        Arguments of the script block.

    .EXAMPLE
        Invoke-SqlStepMarkerFileCommand -Context $Context -ScriptBlock { $env:COMPUTERNAME }
    #>
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [scriptblock]
        $ScriptBlock,

        [Parameter()]
        [System.Object[]]
        $ArgumentList = @()
    )

    $invoke = @{ ComputerName = $Context.ComputerName; ScriptBlock = $ScriptBlock; ArgumentList = $ArgumentList; ErrorAction = 'Stop' }
    if ($Context.PSObject.Properties['Credential'] -and $Context.Credential) {
        $invoke['Credential'] = $Context.Credential
    }
    Invoke-Command @invoke
}

function Test-SqlStepMarkerFile {
    <#
    .SYNOPSIS
        Tests that the marker file holds the expected line.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepMarkerFile -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $text = Get-SqlStepMarkerFileText -Context $Context
    [bool](Invoke-SqlStepMarkerFileCommand -Context $Context -ArgumentList $text -ScriptBlock {
            param ([string]$Text)
            $path = 'C:\ProgramData\SqlInstallSteps.Sample\marker.txt'
            (Test-Path -LiteralPath $path -PathType Leaf) -and ((Get-Content -LiteralPath $path -Raw).Trim() -ceq $Text)
        })
}

function Set-SqlStepMarkerFile {
    <#
    .SYNOPSIS
        Writes the marker file on the node.

    .DESCRIPTION
        Writes one line to C:\ProgramData\SqlInstallSteps.Sample\marker.txt.
        It changes nothing else, so a second run with the same text leaves
        the node as it is.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepMarkerFile -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $text = Get-SqlStepMarkerFileText -Context $Context
    if ($PSCmdlet.ShouldProcess($Context.ComputerName, 'Write C:\ProgramData\SqlInstallSteps.Sample\marker.txt')) {
        Invoke-SqlStepMarkerFileCommand -Context $Context -ArgumentList $text -ScriptBlock {
            param ([string]$Text)
            $folder = 'C:\ProgramData\SqlInstallSteps.Sample'
            $null = New-Item -Path $folder -ItemType Directory -Force
            # The node runs this in Windows PowerShell 5.1, whose Set-Content knows no utf8NoBOM.
            [System.IO.File]::WriteAllText((Join-Path -Path $folder -ChildPath 'marker.txt'), $Text, [System.Text.UTF8Encoding]::new($false))
        }
        @{
            Status  = 'Succeeded'
            Message = "Wrote the marker file on $($Context.ComputerName)."
        }
    }
}
