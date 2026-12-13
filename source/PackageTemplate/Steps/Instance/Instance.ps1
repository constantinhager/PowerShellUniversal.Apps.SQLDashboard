function Get-SqlStepInstanceParameter {
    <#
    .SYNOPSIS
        Builds the Install-DbaInstance parameters from the node settings.

    .DESCRIPTION
        Recomputes the TempDB file count from the node's real logical
        processors when the value is computed. Developer and Express get
        their free product ids; other editions use the product key secret or
        the key of the media.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepInstanceParameter -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $settings = $Context.Settings
    $media = Get-SqlInstallMediaPath -Context $Context

    $tempDbFileCount = $settings['tempDbFileCount']
    if ($null -eq $tempDbFileCount -or $Context.Origin['tempDbFileCount'] -in 'Computed', 'RunTime') {
        $info = Get-SqlInstallNodeInfo -Context $Context
        $tempDbFileCount = [math]::Min([math]::Max($info.LogicalProcessors, 1), 8)
    }
    $configuration = @{ SQLTEMPDBFILECOUNT = [int]$tempDbFileCount }
    if ($settings['tempDbFileSizeMB']) {
        $configuration['SQLTEMPDBFILESIZE'] = [int]$settings['tempDbFileSizeMB']
    }

    $parameters = @{
        SqlInstance                   = $Context.ComputerName
        InstanceName                  = [string]$settings['instanceName']
        Version                       = $Context.SqlVersion
        Feature                       = [string[]]@($settings['features'])
        Path                          = $media.Setup
        DataPath                      = [string]$settings['dataPath']
        LogPath                       = [string]$settings['logPath']
        TempPath                      = [string]$settings['tempDbPath']
        BackupPath                    = [string]$settings['backupPath']
        AdminAccount                  = [string[]]@($settings['sysadminGroups'])
        AuthenticationMode            = [string]$settings['authenticationMode']
        SqlCollation                  = [string]$settings['collation']
        Port                          = [int]$settings['tcpPort']
        PerformVolumeMaintenanceTasks = $true
        Authentication                = if ($settings['mediaMode'] -ceq 'CredSSP') { 'Credssp' } else { 'Default' }
        Configuration                 = $configuration
        EnableException               = $true
        Confirm                       = $false
    }
    if ($media.Updates) {
        $parameters['UpdateSourcePath'] = $media.Updates
    }
    if ($Context.Credential) {
        $parameters['Credential'] = $Context.Credential
    }
    if ($Context.Secrets.Engine) {
        $parameters['EngineCredential'] = $Context.Secrets.Engine
    }
    if ($Context.Secrets.Agent) {
        $parameters['AgentCredential'] = $Context.Secrets.Agent
    }
    if ($Context.Secrets.Sa) {
        $parameters['SaCredential'] = $Context.Secrets.Sa
    }

    $productId = switch -CaseSensitive ($settings['edition']) {
        'Developer' { '22222-00000-00000-00000-00000' }
        'Express' { '11111-00000-00000-00000-00000' }
        default {
            if ($Context.Secrets.ProductKey) {
                [System.Net.NetworkCredential]::new('', $Context.Secrets.ProductKey).Password
            }
        }
    }
    if ($productId) {
        $parameters['ProductID'] = $productId
    }
    $parameters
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
        Installs the instance with Install-DbaInstance.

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

    $parameters = Get-SqlStepInstanceParameter -Context $Context
    $result = Install-DbaInstance @parameters
    if (-not $result -or -not $result.Successful) {
        throw "Install-DbaInstance failed with exit code $($result.ExitCode): $(@($result.Notes) -join ' ') Setup log on the node: $($result.LogFile)"
    }

    $needsReboot = $result.ExitCode -eq 3010 -or @(@($result.Notes) -match 'restart').Count -gt 0
    @{ RebootRequired = [bool]$needsReboot; Message = "Installed SQL Server $($Context.SqlVersion) instance $($Context.Settings['instanceName'])." }
}
