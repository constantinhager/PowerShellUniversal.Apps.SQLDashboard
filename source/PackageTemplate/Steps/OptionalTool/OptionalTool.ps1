function Get-SqlStepOptionalToolMissing {
    <#
    .SYNOPSIS
        Returns the chosen tools whose marker procedure is missing in master.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepOptionalToolMissing -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $marker = @{
        MaintenanceSolution = 'dbo.CommandExecute'
        WhoIsActive         = 'dbo.sp_WhoIsActive'
        FirstResponderKit   = 'dbo.sp_Blitz'
    }
    foreach ($tool in @($Context.Settings['optionalTools'] | Where-Object -FilterScript { $null -ne $_ })) {
        $objectId = Invoke-DbaQuery -SqlInstance (Connect-SqlInstallInstance -Context $Context) -Database master -Query 'SELECT OBJECT_ID(@Name) AS Id;' -SqlParameter @{ Name = $marker[$tool] } -As SingleValue -EnableException
        if ($null -eq $objectId -or $objectId -is [System.DBNull]) {
            $tool
        }
    }
}

function Test-SqlStepOptionalToolApplicable {
    <#
    .SYNOPSIS
        Applies when optional tools are chosen.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepOptionalToolApplicable -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    @($Context.Settings['optionalTools'] | Where-Object -FilterScript { $null -ne $_ }).Count -gt 0
}

function Test-SqlStepOptionalTool {
    <#
    .SYNOPSIS
        Tests that every chosen tool is installed in master.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepOptionalTool -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    @(Get-SqlStepOptionalToolMissing -Context $Context).Count -eq 0
}

function Set-SqlStepOptionalTool {
    <#
    .SYNOPSIS
        Installs the missing tools into master.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepOptionalTool -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $installed = foreach ($tool in Get-SqlStepOptionalToolMissing -Context $Context) {
        if (-not $PSCmdlet.ShouldProcess($Context.SqlConnection, "Install $tool")) {
            continue
        }
        $toolParameters = @{ SqlInstance = (Connect-SqlInstallInstance -Context $Context); Database = 'master'; EnableException = $true; Confirm = $false }
        switch ($tool) {
            'MaintenanceSolution' { $null = Install-DbaMaintenanceSolution @toolParameters }
            'WhoIsActive' { $null = Install-DbaWhoIsActive @toolParameters }
            'FirstResponderKit' { $null = Install-DbaFirstResponderKit @toolParameters }
        }
        $tool
    }
    @{ Message = "Installed $(@($installed) -join ', ')." }
}
