function Get-SqlWizardComputedDefault {
    <#
    .SYNOPSIS
        Computes max memory, MAXDOP, and the TempDB file count from a node's facts.

    .DESCRIPTION
        Returns the computed defaults of spec rule W1 for one node. Max memory
        follows the formula of dbatools Test-DbaMaxMemory, which the
        orchestrator uses at run time: it reserves 1 GB, plus 1 GB for every
        4 GB up to 16 GB and for every 8 GB above, and half the memory below
        4 GB. SQL Server Express is capped at its 1410 MB buffer pool limit.
        MAXDOP and the TempDB file count are the logical cores, at most 8,
        which matches dbatools Test-DbaMaxDop for a single NUMA node. A value
        whose node fact is missing is returned as $null, so the orchestrator
        computes it from the real hardware.

    .PARAMETER MemoryGB
        Physical memory of the node in GB, as typed in the wizard. May be empty.

    .PARAMETER LogicalCores
        Logical processors of the node, as typed in the wizard. May be empty.

    .PARAMETER Edition
        SQL Server edition of the definition; Express caps max memory.

    .EXAMPLE
        Get-SqlWizardComputedDefault -MemoryGB 32 -LogicalCores 16 -Edition Enterprise

        Returns maxMemoryMB 25600, maxDop 8, and tempDbFileCount 8.

    .OUTPUTS
        System.Collections.Hashtable
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        [Parameter()]
        [Nullable[long]]
        $MemoryGB,

        [Parameter()]
        [Nullable[long]]
        $LogicalCores,

        [Parameter()]
        [AllowEmptyString()]
        [AllowNull()]
        [string]
        $Edition
    )

    $computed = @{
        maxMemoryMB     = $null
        maxDop          = $null
        tempDbFileCount = $null
    }

    if ($MemoryGB -gt 0) {
        $totalMemoryMB = [long]$MemoryGB * 1024
        if ($totalMemoryMB -ge 4096) {
            # Same loop as dbatools Test-DbaMaxMemory, so the preview matches the run.
            $reserveGB = 1
            $remainingMB = $totalMemoryMB
            while ($remainingMB -gt 0) {
                $reserveGB++
                if ($remainingMB -gt 16384) {
                    $remainingMB -= 8192
                }
                else {
                    $remainingMB -= 4096
                }
            }
            $maxMemoryMB = $totalMemoryMB - ($reserveGB * 1024)
        }
        else {
            $maxMemoryMB = [long]($totalMemoryMB / 2)
        }

        if ($Edition -ceq 'Express') {
            $maxMemoryMB = [Math]::Min($maxMemoryMB, 1410)
        }
        $computed.maxMemoryMB = [int]$maxMemoryMB
    }

    if ($LogicalCores -gt 0) {
        $computed.maxDop = [int][Math]::Min([long]$LogicalCores, 8)
        $computed.tempDbFileCount = [int][Math]::Min([long]$LogicalCores, 8)
    }

    $computed
}
