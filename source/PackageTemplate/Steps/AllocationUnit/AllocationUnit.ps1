function Test-SqlStepAllocationUnitApplicable {
    <#
    .SYNOPSIS
        Applies when the definition asks for the 64 KB allocation unit check.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepAllocationUnitApplicable -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $Context.Settings['checkAllocationUnit'] -eq $true
}

function Get-SqlStepAllocationUnitFinding {
    <#
    .SYNOPSIS
        Returns the data, log, and TempDB volumes of the node whose allocation unit is not 64 KB.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepAllocationUnitFinding -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $letters = @(foreach ($pathName in 'dataPath', 'logPath', 'tempDbPath') {
            $path = [string]$Context.Settings[$pathName]
            if ($path -match '^([A-Za-z]):') {
                $Matches[1].ToUpperInvariant()
            }
        }) | Sort-Object -Unique

    $credential = Get-SqlInstallCredentialParameter -Context $Context
    # -NoSqlCheck: SQL Server is not installed yet. IsBestPractice compares with the run host's system drive, so BlockSize is checked here.
    $disks = @(Test-DbaDiskAllocation -ComputerName $Context.ComputerName -NoSqlCheck @credential -EnableException)
    foreach ($letter in $letters) {
        $disk = $disks | Where-Object -FilterScript { ([string]$_.DiskName).ToUpperInvariant().StartsWith("$($letter):") } | Select-Object -First 1
        if (-not $disk) {
            "$($letter): (not found)"
        }
        elseif ([long]$disk.BlockSize -ne 65536) {
            '{0}: ({1} KB)' -f $letter, ([long]$disk.BlockSize / 1KB)
        }
    }
}

function Test-SqlStepAllocationUnit {
    <#
    .SYNOPSIS
        Tests that the data, log, and TempDB volumes use a 64 KB allocation unit.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepAllocationUnit -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    @(Get-SqlStepAllocationUnitFinding -Context $Context).Count -eq 0
}

function Set-SqlStepAllocationUnit {
    <#
    .SYNOPSIS
        Reports the volumes without a 64 KB allocation unit as a warning.

    .DESCRIPTION
        Formatting would destroy data, so the step never formats a volume. It
        names the volumes to reformat before SQL Server is installed, and the
        run continues.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepAllocationUnit -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $findings = @(Get-SqlStepAllocationUnitFinding -Context $Context)
    if ($PSCmdlet.ShouldProcess($Context.ComputerName, 'Report volumes without a 64 KB allocation unit')) {
        @{
            Status  = 'Warning'
            Message = "These volumes do not use the 64 KB allocation unit SQL Server recommends: $($findings -join ', '). Reformat them before you install, or clear the check in step 5."
        }
    }
}
