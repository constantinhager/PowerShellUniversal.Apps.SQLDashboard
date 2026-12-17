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

function Test-SqlStepOptionalToolGitHub {
    <#
    .SYNOPSIS
        Tests once per node run that the run host reaches github.com.

    .PARAMETER Context
        Run context of the node; the answer is kept in its cache.

    .EXAMPLE
        Test-SqlStepOptionalToolGitHub -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    if (-not $Context.Cache.ContainsKey('GitHubReachable')) {
        $client = [System.Net.Http.HttpClient]::new()
        $client.Timeout = [timespan]::FromSeconds(10)
        try {
            $request = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Head, 'https://github.com')
            $null = $client.SendAsync($request).GetAwaiter().GetResult()
            $Context.Cache['GitHubReachable'] = $true
        }
        catch {
            $Context.Cache['GitHubReachable'] = $false
        }
        finally {
            $client.Dispose()
        }
    }
    [bool]$Context.Cache['GitHubReachable']
}

function Get-SqlStepOptionalToolSource {
    <#
    .SYNOPSIS
        Returns where each chosen tool comes from, and why it cannot be installed.

    .DESCRIPTION
        With toolsPath set, every chosen tool comes from <toolsPath>\<Tool>.zip,
        a GitHub download of the tool, read on the run host. Without it,
        dbatools decides: the maintenance solution ships with dbatools, while
        sp_WhoIsActive and the First Responder Kit come from the dbatools
        cache of the run identity or are downloaded from GitHub. A tool
        without a source gets a Problem, so the Prerequisite step stops the
        run before setup instead of this step failing at its end.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepOptionalToolSource -Context $Context | Where-Object Problem
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    # Folder names below the dbatools data path that dbatools 2.x uses as its cache.
    $cacheFolder = @{
        WhoIsActive       = 'WhoIsActive'
        FirstResponderKit = 'SQL-Server-First-Responder-Kit-main'
    }
    $toolsPath = [string]$Context.Settings['toolsPath']
    foreach ($tool in @($Context.Settings['optionalTools'] | Where-Object -FilterScript { $null -ne $_ })) {
        $localFile = $null
        $problem = $null
        if ($toolsPath.Length -gt 0) {
            $localFile = Join-Path -Path $toolsPath -ChildPath "$tool.zip"
            if (-not (Test-Path -LiteralPath $localFile -PathType Leaf)) {
                $problem = "The archive $localFile for $tool is missing or cannot be read from the run host; put the GitHub download of the tool there."
            }
        }
        elseif ($cacheFolder.ContainsKey($tool)) {
            $cached = Join-Path -Path (Get-DbatoolsConfigValue -FullName 'Path.DbatoolsData') -ChildPath $cacheFolder[$tool]
            if (-not (Test-Path -LiteralPath $cached) -and -not (Test-SqlStepOptionalToolGitHub -Context $Context)) {
                $problem = "$tool is downloaded from GitHub, but the run host cannot reach github.com and has no cached copy; set Tool archives in step 8 to a UNC folder with $tool.zip."
            }
        }
        [pscustomobject]@{ Tool = $tool; LocalFile = $localFile; Problem = $problem }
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

    $sources = @{}
    foreach ($source in Get-SqlStepOptionalToolSource -Context $Context) {
        $sources[$source.Tool] = $source
    }
    $installed = foreach ($tool in Get-SqlStepOptionalToolMissing -Context $Context) {
        if (-not $PSCmdlet.ShouldProcess($Context.SqlConnection, "Install $tool")) {
            continue
        }
        if ($sources[$tool].Problem) {
            throw $sources[$tool].Problem
        }
        $toolParameters = @{ SqlInstance = (Connect-SqlInstallInstance -Context $Context); Database = 'master'; EnableException = $true; Confirm = $false }
        if ($sources[$tool].LocalFile) {
            $toolParameters['LocalFile'] = $sources[$tool].LocalFile
        }
        switch ($tool) {
            'MaintenanceSolution' { $null = Install-DbaMaintenanceSolution @toolParameters }
            'WhoIsActive' { $null = Install-DbaWhoIsActive @toolParameters }
            'FirstResponderKit' { $null = Install-DbaFirstResponderKit @toolParameters }
        }
        $tool
    }
    @{ Message = "Installed $(@($installed) -join ', ')." }
}
