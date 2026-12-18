function Get-SqlStepPrerequisitePortUser {
    <#
    .SYNOPSIS
        Lists the processes on the node that listen on a TCP port, with their services.

    .PARAMETER Context
        Run context of the node.

    .PARAMETER Port
        TCP port to look at.

    .EXAMPLE
        Get-SqlStepPrerequisitePortUser -Context $Context -Port 1433
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [int]
        $Port
    )

    Invoke-Command -Session $Context.Session -ErrorAction Stop -ArgumentList $Port -ScriptBlock {
        param ($TcpPort)
        $processIds = @(Get-NetTCPConnection -LocalPort $TcpPort -State Listen -ErrorAction SilentlyContinue | Select-Object -ExpandProperty OwningProcess -Unique)
        foreach ($processId in $processIds) {
            [pscustomobject]@{
                ProcessId   = [int]$processId
                ProcessName = [string](Get-Process -Id $processId -ErrorAction SilentlyContinue).ProcessName
                ServiceName = @(Get-CimInstance -ClassName Win32_Service -Filter "ProcessId = $processId" | ForEach-Object -Process { [string]$_.Name })
            }
        }
    }
}

function Get-SqlStepPrerequisiteFinding {
    <#
    .SYNOPSIS
        Lists what keeps the node from installing SQL Server.

    .DESCRIPTION
        Returns one finding per problem. Only a pending restart can be fixed
        by the step; every other finding needs the node owner. The TCP port
        of the definition must be free, or used by this instance itself (a
        rerun); another instance or program on it would make the install or
        the service start fail later. Every chosen optional tool needs a
        source the run host can read (see Get-SqlStepOptionalToolSource), or
        the run would fail at its last step. A definition that installs SSMS
        needs a required version; a node that still needs SSMS also needs a
        readable layout that is not older than that version and trust in the
        Microsoft roots (see Get-SqlStepManagementStudioProblem).

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepPrerequisiteFinding -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $minimumBuild = @{ '2017' = 14393; '2019' = 14393; '2022' = 14393; '2025' = 17763 }
    $info = Get-SqlInstallNodeInfo -Context $Context

    $required = $minimumBuild[$Context.SqlVersion]
    if ($required -and $info.OsBuild -lt $required) {
        [pscustomobject]@{ Fixable = $false; Message = "SQL Server $($Context.SqlVersion) needs Windows build $required or later; the node runs $($info.OsCaption) build $($info.OsBuild)." }
    }

    $letters = @($info.Volumes | ForEach-Object -Process { $_.Letter })
    foreach ($field in 'dataPath', 'logPath', 'tempDbPath', 'backupPath') {
        $path = [string]$Context.Settings[$field]
        if ($path.Length -gt 0 -and $path.Substring(0, 1) -notin $letters) {
            [pscustomobject]@{ Fixable = $false; Message = "Drive $($path.Substring(0, 1)): for $field does not exist on the node." }
        }
    }

    $systemDrive = $info.Volumes | Where-Object -FilterScript { $_.Letter -eq 'C' } | Select-Object -First 1
    if ($systemDrive -and $systemDrive.FreeGB -lt 6) {
        [pscustomobject]@{ Fixable = $false; Message = "Drive C: has $($systemDrive.FreeGB) GB free; setup needs at least 6 GB." }
    }

    $port = $Context.Settings['tcpPort']
    if ($port) {
        $instanceName = [string]$Context.Settings['instanceName']
        $ownService = if ($instanceName -eq 'MSSQLSERVER') { 'MSSQLSERVER' } else { "MSSQL`$$instanceName" }
        foreach ($user in @(Get-SqlStepPrerequisitePortUser -Context $Context -Port ([int]$port))) {
            if (@($user.ServiceName) -contains $ownService) {
                continue
            }
            $owner = if (@($user.ServiceName).Count -gt 0) { "service $(@($user.ServiceName) -join ', ') ($($user.ProcessName), process $($user.ProcessId))" } else { "$($user.ProcessName) (process $($user.ProcessId))" }
            [pscustomobject]@{ Fixable = $false; Message = "TCP port $port is already in use by $owner; choose another port in the definition." }
        }
    }

    if (Test-SqlStepOptionalToolApplicable -Context $Context) {
        foreach ($source in @(Get-SqlStepOptionalToolSource -Context $Context | Where-Object -FilterScript { $_.Problem })) {
            [pscustomobject]@{ Fixable = $false; Message = $source.Problem }
        }
    }

    if (Test-SqlStepManagementStudioApplicable -Context $Context) {
        foreach ($problem in @(Get-SqlStepManagementStudioProblem -Context $Context)) {
            [pscustomobject]@{ Fixable = $false; Message = $problem }
        }
    }

    if ($info.PendingReboot) {
        [pscustomobject]@{ Fixable = $true; Message = 'A restart is pending.' }
    }
}

function Test-SqlStepPrerequisite {
    <#
    .SYNOPSIS
        Tests that the node meets the install prerequisites.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepPrerequisite -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    @(Get-SqlStepPrerequisiteFinding -Context $Context).Count -eq 0
}

function Set-SqlStepPrerequisite {
    <#
    .SYNOPSIS
        Requests a restart for a pending restart; stops on every other finding.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepPrerequisite -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $findings = @(Get-SqlStepPrerequisiteFinding -Context $Context)
    $blocking = @($findings | Where-Object -FilterScript { -not $_.Fixable })
    if ($blocking.Count -gt 0) {
        throw ($blocking.Message -join ' ')
    }
    if ($findings.Count -gt 0 -and $PSCmdlet.ShouldProcess($Context.ComputerName, 'Restart to clear the pending restart')) {
        return @{ RebootRequired = $true; Message = 'Restarted the node to clear a pending restart.' }
    }
    @{}
}
