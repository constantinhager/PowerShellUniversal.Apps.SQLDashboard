function Get-SqlStepAvExclusionPath {
    <#
    .SYNOPSIS
        Returns the folders the step excludes on the node.

    .DESCRIPTION
        Takes the data, log, TempDB, and backup paths of the definition and
        the folders of the step parameter ExtraPaths, without duplicates.

    .PARAMETER Context
        Run context of the node: ComputerName, Settings, an optional
        Credential, and the optional step parameters in Parameters.

    .EXAMPLE
        Get-SqlStepAvExclusionPath -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $paths = foreach ($name in 'dataPath', 'logPath', 'tempDbPath', 'backupPath') {
        [string]$Context.Settings[$name]
    }
    $parameters = if ($Context.PSObject.Properties['Parameters']) { $Context.Parameters } else { $null }
    if ($parameters -is [System.Collections.IDictionary]) {
        $paths += @($parameters['ExtraPaths'])
    }
    $paths | Where-Object -FilterScript { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object -Process { ([string]$_).TrimEnd('\') } | Sort-Object -Unique
}

function Invoke-SqlStepAvExclusionCommand {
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
        Invoke-SqlStepAvExclusionCommand -Context $Context -ScriptBlock { Get-MpPreference }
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

function Test-SqlStepAvExclusionApplicable {
    <#
    .SYNOPSIS
        Applies when Microsoft Defender Antivirus runs on the node.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepAvExclusionApplicable -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    [bool](Invoke-SqlStepAvExclusionCommand -Context $Context -ScriptBlock {
            if (-not (Get-Command -Name Get-MpComputerStatus -ErrorAction SilentlyContinue)) { return $false }
            $status = Get-MpComputerStatus -ErrorAction SilentlyContinue
            [bool]($status -and $status.AntivirusEnabled)
        })
}

function Test-SqlStepAvExclusion {
    <#
    .SYNOPSIS
        Tests that every SQL Server folder is excluded from Defender scans.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepAvExclusion -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $wanted = @(Get-SqlStepAvExclusionPath -Context $Context)
    $present = @(Invoke-SqlStepAvExclusionCommand -Context $Context -ScriptBlock { @((Get-MpPreference).ExclusionPath) })
    @($wanted | Where-Object -FilterScript { $_ -notin @($present | ForEach-Object -Process { ([string]$_).TrimEnd('\') }) }).Count -eq 0
}

function Set-SqlStepAvExclusion {
    <#
    .SYNOPSIS
        Adds the missing SQL Server folders to the Defender exclusions.

    .DESCRIPTION
        Adds only the folders that are missing and never removes an
        exclusion, so a second run changes nothing.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepAvExclusion -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $wanted = @(Get-SqlStepAvExclusionPath -Context $Context)
    if ($PSCmdlet.ShouldProcess($Context.ComputerName, "Exclude $($wanted -join ', ') from Defender scans")) {
        $added = @(Invoke-SqlStepAvExclusionCommand -Context $Context -ArgumentList (, $wanted) -ScriptBlock {
                param ([string[]]$Paths)
                $present = @((Get-MpPreference).ExclusionPath | ForEach-Object -Process { ([string]$_).TrimEnd('\') })
                $missing = @($Paths | Where-Object -FilterScript { $_ -notin $present })
                if ($missing.Count -gt 0) {
                    Add-MpPreference -ExclusionPath $missing -ErrorAction Stop
                }
                $missing
            })
        @{
            Status  = 'Succeeded'
            Message = if ($added.Count -gt 0) { "Excluded from Defender scans: $($added -join ', ')." } else { 'All SQL Server folders were already excluded.' }
        }
    }
}
