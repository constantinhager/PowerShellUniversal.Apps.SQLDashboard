function Get-SqlStepInstanceOption {
    <#
    .SYNOPSIS
        Builds the SQL Server setup options from the node settings.

    .DESCRIPTION
        Returns the options of setup's configuration file in a fixed order.
        Recomputes the TempDB file count from the node's real logical
        processors when the value is computed. A gMSA gets no password, a
        virtual account no account option (setup's default), a domain user
        its password from the secret. Developer and Express get their free
        product ids; other editions use the product key secret or the key of
        the media. Without update media, setup does not search Microsoft
        Update, so installs work offline (spec N5). The TCP port is set by the
        Network step.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepInstanceOption -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $settings = $Context.Settings
    $media = Get-SqlInstallMediaPath -Context $Context
    $plain = { param ([securestring]$Value) [System.Net.NetworkCredential]::new('', $Value).Password }

    $tempDbFileCount = $settings['tempDbFileCount']
    if ($null -eq $tempDbFileCount -or $Context.Origin['tempDbFileCount'] -in 'Computed', 'RunTime') {
        $info = Get-SqlInstallNodeInfo -Context $Context
        $tempDbFileCount = [math]::Min([math]::Max($info.LogicalProcessors, 1), 8)
    }

    $featureMap = @{ Engine = 'SQLENGINE'; Replication = 'REPLICATION'; FullText = 'FULLTEXT' }
    $option = [ordered]@{
        ACTION                         = 'Install'
        IACCEPTSQLSERVERLICENSETERMS   = 'True'
        QUIET                          = 'True'
        SUPPRESSPRIVACYSTATEMENTNOTICE = 'True'
        INDICATEPROGRESS               = 'False'
        ENU                            = 'True'
        FEATURES                       = (@($settings['features']) | ForEach-Object -Process { $featureMap[$_] }) -join ','
        INSTANCENAME                   = [string]$settings['instanceName']
        INSTANCEID                     = [string]$settings['instanceName']
        SQLCOLLATION                   = [string]$settings['collation']
        SQLSYSADMINACCOUNTS            = [string[]]@($settings['sysadminGroups'])
        SQLUSERDBDIR                   = [string]$settings['dataPath']
        SQLUSERDBLOGDIR                = [string]$settings['logPath']
        SQLTEMPDBDIR                   = [string]$settings['tempDbPath']
        SQLBACKUPDIR                   = [string]$settings['backupPath']
        SQLTEMPDBFILECOUNT             = [string][int]$tempDbFileCount
        SQLSVCINSTANTFILEINIT          = 'True'
        SQLSVCSTARTUPTYPE              = 'Automatic'
        TCPENABLED                     = '1'
    }
    if ($settings['tempDbFileSizeMB']) {
        $option['SQLTEMPDBFILESIZE'] = [string][int]$settings['tempDbFileSizeMB']
    }

    if ($media.Updates) {
        $option['UPDATEENABLED'] = 'True'
        $option['UPDATESOURCE'] = $media.Updates
    }
    else {
        $option['UPDATEENABLED'] = 'False'
    }

    if ($Context.Secrets.Engine) {
        $option['SQLSVCACCOUNT'] = $Context.Secrets.Engine.UserName
        if ($Context.Secrets.Engine.Password.Length -gt 0) {
            $option['SQLSVCPASSWORD'] = & $plain $Context.Secrets.Engine.Password
        }
    }
    if ($settings['edition'] -cne 'Express') {
        $option['AGTSVCSTARTUPTYPE'] = 'Automatic'
        if ($Context.Secrets.Agent) {
            $option['AGTSVCACCOUNT'] = $Context.Secrets.Agent.UserName
            if ($Context.Secrets.Agent.Password.Length -gt 0) {
                $option['AGTSVCPASSWORD'] = & $plain $Context.Secrets.Agent.Password
            }
        }
    }
    if ($Context.Secrets.Sa) {
        $option['SECURITYMODE'] = 'SQL'
        $option['SAPWD'] = & $plain $Context.Secrets.Sa.Password
    }

    $productId = switch -CaseSensitive ($settings['edition']) {
        'Developer' { '22222-00000-00000-00000-00000' }
        'Express' { '11111-00000-00000-00000-00000' }
        default {
            if ($Context.Secrets.ProductKey) {
                & $plain $Context.Secrets.ProductKey
            }
        }
    }
    if ($productId) {
        $option['PID'] = $productId
    }
    $option
}

function Test-SqlStepInstance {
    <#
    .SYNOPSIS
        Tests that the engine service of the instance exists on the node.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepInstance -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $null -ne (Get-SqlInstallSqlService -Context $Context)
}

function Set-SqlStepInstance {
    <#
    .SYNOPSIS
        Installs the instance with SQL Server setup, run as SYSTEM on the node.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepInstance -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    if (-not $PSCmdlet.ShouldProcess($Context.ComputerName, "Install SQL Server $($Context.SqlVersion)")) {
        return @{}
    }

    $setup = Invoke-SqlInstallSetup -Context $Context -Option (Get-SqlStepInstanceOption -Context $Context)
    if ($setup.Result -like 'Error: *') {
        throw "SQL Server setup could not start: $($setup.Result.Substring(7))"
    }
    $exitCode = [long]$setup.Result
    if ($exitCode -notin 0, 3010) {
        throw "SQL Server setup failed with exit code $($exitCode): $($setup.ExitMessage) Setup log on the node: $($setup.SummaryPath)"
    }

    @{ RebootRequired = $exitCode -eq 3010; Message = "Installed SQL Server $($Context.SqlVersion) instance $($Context.Settings['instanceName'])." }
}
