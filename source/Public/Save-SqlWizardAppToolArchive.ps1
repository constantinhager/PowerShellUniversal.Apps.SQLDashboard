function Save-SqlWizardAppToolArchive {
    <#
    .SYNOPSIS
        Stores the archive of an optional tool, downloaded from GitHub or uploaded, for the Software page.

    .DESCRIPTION
        Called from the Software admin page by a signed-in PSU
        Administrator; the user comes from the app's $User and $Roles, never
        from a parameter. With -FromGitHub the PSU host downloads the tool's
        GitHub archive, which needs internet on the PSU host only. With
        -Path it stores an uploaded file, for a PSU host without internet.
        Either way the archive is checked before it replaces the stored one
        (Save-SqlWizardToolArchive). Packages generated afterwards carry the
        new archive; packages generated before keep theirs.

        With -CustomerId the archive becomes the customer's own (plan P57):
        it replaces the MSP's archive of the tool for that customer's packages
        only. The editor of the customer's software stores it: a PSU
        Administrator for a customer the MSP manages, the customer's Admin
        role for a customer that manages its software.

    .PARAMETER Name
        Name of the tool: MaintenanceSolution, WhoIsActive, or
        FirstResponderKit.

    .PARAMETER Path
        Zip file to store, for example the temporary file of an upload.

    .PARAMETER FromGitHub
        Downloads the tool's archive from GitHub on the PSU host.

    .PARAMETER CustomerId
        Stores the archive as this customer's own, used by its packages in
        place of the MSP's archive.

    .EXAMPLE
        Save-SqlWizardAppToolArchive -Name WhoIsActive -FromGitHub

        Downloads sp_WhoIsActive from GitHub and stores it.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Upload')]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateSet('MaintenanceSolution', 'WhoIsActive', 'FirstResponderKit')]
        [string]
        $Name,

        [Parameter(Mandatory, ParameterSetName = 'Upload')]
        [ValidateNotNullOrEmpty()]
        [string]
        $Path,

        [Parameter(Mandatory, ParameterSetName = 'GitHub')]
        [switch]
        $FromGitHub,

        [Parameter()]
        [string]
        $CustomerId
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $archivePath = Get-PSFConfigValue -FullName 'SqlInstallWizard.ToolArchive.Path'
    $owner = 'the MSP'
    if ($CustomerId) {
        $software = Assert-SqlWizardSoftwareEditor -Context $context -CustomerId $CustomerId -SkipArchives
        $archivePath = Get-SqlWizardCustomerToolArchivePath -CustomerId $CustomerId -Path $archivePath
        $owner = $software.CustomerName
    }
    elseif (-not $context.IsAdministrator) {
        throw [System.UnauthorizedAccessException]::new('Only a PSU Administrator can change the tool archives.')
    }
    $tool = Get-SqlWizardToolCatalog -Name $Name
    if (-not $PSCmdlet.ShouldProcess("$($tool.Label) archive of $owner", 'Store')) {
        return
    }

    $download = $null
    try {
        if ($FromGitHub) {
            $download = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "SqlWizardTool-$([guid]::NewGuid().ToString('N')).zip"
            try {
                $null = Invoke-WebRequest -Uri $tool.SourceUrl -OutFile $download -UseBasicParsing -TimeoutSec 120 -ErrorAction Stop
            }
            catch {
                throw [System.InvalidOperationException]::new("The PSU host could not download $($tool.SourceUrl): $($_.Exception.Message) Download it on a machine with internet and upload it here.")
            }
            $Path = $download
        }

        $archive = Save-SqlWizardToolArchive -Name $Name -SourcePath $Path -Path $archivePath -Confirm:$false
        $source = if ($FromGitHub) { $tool.SourceUrl } else { 'an upload' }
        Write-PSFMessage -Level Verbose -Message "$($context.UserName) stored the $($tool.Label) archive of $owner from $source, SHA-256 $($archive.Sha256)." -Tag 'ToolArchive', 'Audit' -Data @{ Tool = $Name; CustomerId = $CustomerId; Source = $source; Sha256 = $archive.Sha256; UserName = $context.UserName }
        $archive
    }
    finally {
        if ($download) {
            Remove-Item -LiteralPath $download -Force -ErrorAction SilentlyContinue
        }
    }
}
