function Get-SqlStepManagementStudioConstant {
    <#
    .SYNOPSIS
        Returns the fixed names and thumbprints the ManagementStudio step relies on.

    .DESCRIPTION
        Offline, the SSMS installer verifies its signature only when the node
        trusts the Microsoft roots and has the intermediate certificate
        Microsoft Windows Code Signing PCA 2024, which the layout lacks (WP9
        slice 1 on LAB). The package carries that public certificate.

    .EXAMPLE
        (Get-SqlStepManagementStudioConstant).IntermediateThumbprint
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param ()

    @{
        MajorVersion           = 22
        IntermediateFile       = 'Certificates\MicrosoftWindowsCodeSigningPCA2024.crt'
        IntermediateName       = 'Microsoft Windows Code Signing PCA 2024'
        IntermediateThumbprint = 'D30F05F637E605239C0070D1EA9860D434AC2A94'
        Root                   = [ordered]@{
            '3B1EFD3A66EA28B16697394703A72CA340A05BD5' = 'Microsoft Root Certificate Authority 2010'
            '8F43288AD272F3103B6FB1428485EA3014C0BCFE' = 'Microsoft Root Certificate Authority 2011'
        }
    }
}

function Get-SqlStepManagementStudioInstalled {
    <#
    .SYNOPSIS
        Lists the SSMS installations of the node from its uninstall keys.

    .DESCRIPTION
        Returns one entry per SQL Server Management Studio the node lists
        among its installed programs: SSMS 21 and later as "SQL Server
        Management Studio <major>", SSMS 20 and earlier as "Microsoft SQL
        Server Management Studio - <version>". The keys need no vswhere.exe,
        which exists only after the first SSMS 21 or later install.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepManagementStudioInstalled -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $entries = Invoke-Command -Session $Context.Session -ErrorAction Stop -ScriptBlock {
        Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
            Where-Object -FilterScript { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -match '^(Microsoft )?SQL Server Management Studio( - | )\d' } |
            ForEach-Object -Process { [pscustomobject]@{ Name = [string]$_.DisplayName; Version = [string]$_.DisplayVersion; InstallLocation = [string]$_.InstallLocation } }
    }
    foreach ($entry in @($entries)) {
        $version = $null
        if ([version]::TryParse([string]$entry.Version, [ref]$version)) {
            [pscustomobject]@{
                Name            = [string]$entry.Name
                Version         = $version
                Major           = $version.Major
                InstallLocation = [string]$entry.InstallLocation
            }
        }
    }
}

function Get-SqlStepManagementStudioLayout {
    <#
    .SYNOPSIS
        Reads the version of the SSMS layout on the media share.

    .DESCRIPTION
        Reads <ssmsPath>\ChannelManifest.json from the run host, which
        vs_SSMS.exe --layout writes, and returns the version it names
        (info.productDisplayVersion, for example 22.13.2) or the problem
        that keeps the layout from being used. The answer is kept for the
        node run.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        (Get-SqlStepManagementStudioLayout -Context $Context).Version
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    if ($Context.Cache.ContainsKey('SsmsLayout')) {
        return $Context.Cache['SsmsLayout']
    }
    $path = [string]$Context.Settings['ssmsPath']
    $version = $null
    $problem = $null
    if (-not $path) {
        $problem = 'The definition installs SSMS but the package names no SSMS layout share; generate it again after an administrator sets the customer''s share on the Software page.'
    }
    elseif (-not (Test-Path -LiteralPath (Join-Path -Path $path -ChildPath 'vs_SSMS.exe') -PathType Leaf)) {
        $problem = "The SSMS layout $path has no vs_SSMS.exe, or the run host cannot read it; create it with the layout script from the Software page of the SQL Install Wizard."
    }
    else {
        try {
            $manifest = Get-Content -LiteralPath (Join-Path -Path $path -ChildPath 'ChannelManifest.json') -Raw -ErrorAction Stop | ConvertFrom-Json
            $text = [string]$manifest.info.productDisplayVersion
            if (-not [version]::TryParse($text, [ref]$version)) {
                $problem = "The channel manifest of the SSMS layout $path names no version."
            }
        }
        catch {
            $problem = "The SSMS layout $path has no readable ChannelManifest.json: $($_.Exception.Message)"
        }
    }
    $layout = [pscustomobject]@{ Path = $path; Version = $version; Problem = $problem }
    $Context.Cache['SsmsLayout'] = $layout
    $layout
}

function Get-SqlStepManagementStudioMissingRoot {
    <#
    .SYNOPSIS
        Lists the Microsoft root certificates the node does not trust.

    .DESCRIPTION
        Looks for each root of Get-SqlStepManagementStudioConstant in the node's
        LocalMachine Root and AuthRoot stores and returns the names of the
        missing ones. Adding a root to a customer's server is not the
        package's decision, so the step only reports them.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepManagementStudioMissingRoot -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $roots = (Get-SqlStepManagementStudioConstant).Root
    $missing = Invoke-Command -Session $Context.Session -ErrorAction Stop -ArgumentList (, [string[]]@($roots.Keys)) -ScriptBlock {
        param ([string[]]$Thumbprints)
        foreach ($thumbprint in $Thumbprints) {
            if (-not (Test-Path -LiteralPath "Cert:\LocalMachine\Root\$thumbprint") -and -not (Test-Path -LiteralPath "Cert:\LocalMachine\AuthRoot\$thumbprint")) {
                $thumbprint
            }
        }
    }
    foreach ($thumbprint in @($missing)) {
        $roots[[string]$thumbprint]
    }
}

function Get-SqlStepManagementStudioProblem {
    <#
    .SYNOPSIS
        Lists what keeps the ManagementStudio step from installing SSMS on the node.

    .DESCRIPTION
        Used by the Prerequisite step before setup, so a run stops before it
        changes anything. Checks that the package names the required SSMS
        version. Only when the node needs an install or an update, it also
        checks that the layout can be read and is not older than that
        version, and that the node trusts the Microsoft roots the offline
        signature check needs: a stale share does not block a node that is
        already current (Get-SqlStepManagementStudioReport notes it).

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepManagementStudioProblem -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $required = $null
    if (-not [version]::TryParse([string]$Context.Settings['ssmsRequiredVersion'], [ref]$required)) {
        'The package names no required SSMS version; generate it again after an administrator sets the version on the Software page.'
        return
    }
    if (Test-SqlStepManagementStudio -Context $Context) {
        return
    }
    $layoutProblem = Get-SqlStepManagementStudioLayoutProblem -Context $Context -Required $required
    if ($layoutProblem) {
        $layoutProblem
    }
    foreach ($root in @(Get-SqlStepManagementStudioMissingRoot -Context $Context)) {
        "The node does not trust the root certificate $root, which the offline SSMS install needs; the node owner adds it."
    }
}

function Get-SqlStepManagementStudioLayoutProblem {
    <#
    .SYNOPSIS
        Says why the SSMS layout cannot serve the required version, if it cannot.

    .PARAMETER Context
        Run context of the node.

    .PARAMETER Required
        SSMS version the package requires; an older layout is a problem.

    .EXAMPLE
        Get-SqlStepManagementStudioLayoutProblem -Context $Context -Required ([version]'22.13.2')
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context,

        [Parameter(Mandatory)]
        [version]
        $Required
    )

    $layout = Get-SqlStepManagementStudioLayout -Context $Context
    if ($layout.Problem) {
        $layout.Problem
    }
    elseif ($layout.Version -lt $Required) {
        "The SSMS layout $($layout.Path) holds version $($layout.Version), older than the required $Required; refresh it with the layout script from the Software page of the SQL Install Wizard."
    }
}

function Add-SqlStepManagementStudioCertificate {
    <#
    .SYNOPSIS
        Adds the intermediate certificate of the SSMS installer to the node.

    .DESCRIPTION
        Reads Certificates\MicrosoftWindowsCodeSigningPCA2024.crt (PEM) from
        the package, checks its thumbprint, and adds it to the node's
        LocalMachine\CA store when it is not there. An intermediate
        certificate adds no trust anchor; it lets the installer build the
        chain to a Microsoft root without internet. Returns $true when it
        added the certificate.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Add-SqlStepManagementStudioCertificate -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $constant = Get-SqlStepManagementStudioConstant
    $bytes = [System.IO.File]::ReadAllBytes((Join-Path -Path $Context.PackageRoot -ChildPath $constant.IntermediateFile))
    $certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($bytes)
    if ($certificate.Thumbprint -cne $constant.IntermediateThumbprint) {
        throw "The package's certificate $($constant.IntermediateFile) has the thumbprint $($certificate.Thumbprint), not $($constant.IntermediateThumbprint)."
    }
    if (-not $PSCmdlet.ShouldProcess($Context.ComputerName, "Add the certificate $($constant.IntermediateName)")) {
        return $false
    }
    [bool](Invoke-Command -Session $Context.Session -ErrorAction Stop -ArgumentList ([System.Convert]::ToBase64String($certificate.RawData)), $constant.IntermediateThumbprint -ScriptBlock {
            param ($Base64, $Thumbprint)
            if (Test-Path -LiteralPath "Cert:\LocalMachine\CA\$Thumbprint") {
                return $false
            }
            $store = [System.Security.Cryptography.X509Certificates.X509Store]::new('CA', 'LocalMachine')
            $store.Open('ReadWrite')
            try {
                $store.Add([System.Security.Cryptography.X509Certificates.X509Certificate2]::new([System.Convert]::FromBase64String($Base64)))
            }
            finally {
                $store.Close()
            }
            $true
        })
}

function Get-SqlStepManagementStudioInstallerError {
    <#
    .SYNOPSIS
        Returns the last error lines of the SSMS installer log on the node.

    .DESCRIPTION
        The installer runs as SYSTEM and writes dd_bootstrapper_*.log and
        dd_setup_*.log to the SYSTEM temp folder: C:\Windows\SystemTemp on
        Windows Server 2025, C:\Windows\Temp before. Returns up to three
        error lines of the newest log of the last two hours.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Get-SqlStepManagementStudioInstallerError -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    Invoke-Command -Session $Context.Session -ErrorAction Stop -ScriptBlock {
        $log = Get-ChildItem -Path 'C:\Windows\SystemTemp', 'C:\Windows\Temp' -Filter 'dd_*.log' -File -ErrorAction SilentlyContinue |
            Where-Object -FilterScript { $_.Name -match '^dd_(bootstrapper|setup)_' -and $_.LastWriteTime -gt (Get-Date).AddHours(-2) } |
            Sort-Object -Property LastWriteTime | Select-Object -Last 1
        if ($log) {
            Select-String -LiteralPath $log.FullName -Pattern '\bError\b' | Select-Object -Last 3 | ForEach-Object -Process { ($_.Line -replace '^\[[^\]]*\]\[[^\]]*\]\s*', '').Trim() }
        }
    }
}

function Test-SqlStepManagementStudioApplicable {
    <#
    .SYNOPSIS
        Applies when the definition installs SSMS (answer installSsms).

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepManagementStudioApplicable -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    [bool]$Context.Settings['installSsms']
}

function Test-SqlStepManagementStudio {
    <#
    .SYNOPSIS
        Tests that SSMS 22 is installed in the required version or later.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Test-SqlStepManagementStudio -Context $Context
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $required = $null
    if (-not [version]::TryParse([string]$Context.Settings['ssmsRequiredVersion'], [ref]$required)) {
        throw 'The package names no required SSMS version.'
    }
    $major = (Get-SqlStepManagementStudioConstant).MajorVersion
    $current = @(Get-SqlStepManagementStudioInstalled -Context $Context | Where-Object -Property Major -EQ $major) | Sort-Object -Property Version | Select-Object -Last 1
    [bool]($current -and $current.Version -ge $required)
}

function Set-SqlStepManagementStudio {
    <#
    .SYNOPSIS
        Installs SSMS 22 from the layout, or updates an older SSMS 22.

    .DESCRIPTION
        Adds the intermediate certificate the offline signature check needs,
        then runs vs_SSMS.exe from the layout on the media share as SYSTEM
        with --noWeb and --noUpdateInstaller, so nothing is downloaded: a
        plain install on a node without SSMS 22, the update command for an
        older SSMS 22. SSMS 20 and earlier stay as they are. Exit code 3010
        asks the orchestrator for a restart; any other code but 0 fails the
        step with the installer's error lines.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        Set-SqlStepManagementStudio -Context $Context
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $problems = @(Get-SqlStepManagementStudioProblem -Context $Context)
    if ($problems.Count -gt 0) {
        throw ($problems -join ' ')
    }
    $layout = Get-SqlStepManagementStudioLayout -Context $Context
    $major = (Get-SqlStepManagementStudioConstant).MajorVersion
    $current = @(Get-SqlStepManagementStudioInstalled -Context $Context | Where-Object -Property Major -EQ $major) | Sort-Object -Property Version | Select-Object -Last 1
    $installer = Join-Path -Path $layout.Path -ChildPath 'vs_SSMS.exe'
    $arguments = '--noWeb --noUpdateInstaller --quiet --wait --norestart'
    if ($current) {
        $arguments = "update $arguments --installPath `"$($current.InstallLocation)`""
        $message = "Updated SSMS from $($current.Version) to $($layout.Version)."
    }
    else {
        $message = "Installed SSMS $($layout.Version)."
    }
    if (-not $PSCmdlet.ShouldProcess($Context.ComputerName, $message)) {
        return @{}
    }

    if (Add-SqlStepManagementStudioCertificate -Context $Context -Confirm:$false) {
        $message += " Added the certificate $((Get-SqlStepManagementStudioConstant).IntermediateName)."
    }
    $timeoutMinutes = [int](Get-PSFConfigValue -FullName 'SqlInstall.Ssms.TimeoutMinutes')
    $exitCode = Invoke-SqlInstallSystemCommand -Context $Context -Name 'Ssms' -FilePath $installer -ArgumentList $arguments -TimeoutMinutes $timeoutMinutes
    if ($exitCode -notin 0, 3010) {
        $detail = @(Get-SqlStepManagementStudioInstallerError -Context $Context)
        throw "The SSMS installer ended with exit code $exitCode$(if ($exitCode -eq 5003) { ' (signature or download error)' }).$(if ($detail.Count -gt 0) { ' ' + ($detail -join ' ') })"
    }
    @{ Message = $message; RebootRequired = ($exitCode -eq 3010) }
}

function Get-SqlStepManagementStudioReport {
    <#
    .SYNOPSIS
        Reports the SSMS versions of the node against the required version.

    .DESCRIPTION
        Runs for every node, also when the definition does not install SSMS,
        and changes nothing. Marks for attention an SSMS 22 older than the
        required version and any SSMS of an earlier major version: Microsoft
        supports only the newest release. When the definition installs SSMS,
        also marks a layout share that is unreadable or older than the
        required version, which the run did not need on a current node but
        the next node or update will.

    .PARAMETER Context
        Run context of the node.

    .EXAMPLE
        (Get-SqlStepManagementStudioReport -Context $Context).Text
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        [Parameter(Mandatory)]
        [System.Object]
        $Context
    )

    $required = $null
    $hasRequired = [version]::TryParse([string]$Context.Settings['ssmsRequiredVersion'], [ref]$required)
    $major = (Get-SqlStepManagementStudioConstant).MajorVersion
    $installed = @(Get-SqlStepManagementStudioInstalled -Context $Context | Sort-Object -Property Version -Descending)
    if ($installed.Count -eq 0) {
        return @{ Text = 'No SSMS on the node.'; Attention = $false }
    }
    $attention = $false
    $parts = foreach ($entry in $installed) {
        if ($entry.Major -lt $major) {
            $attention = $true
            "SSMS $($entry.Version), out of support"
        }
        elseif (-not $hasRequired) {
            "SSMS $($entry.Version), no required version in the package"
        }
        elseif ($entry.Major -eq $major -and $entry.Version -lt $required) {
            $attention = $true
            "SSMS $($entry.Version), older than the required $required"
        }
        else {
            "SSMS $($entry.Version), required $required"
        }
    }
    if ($hasRequired -and (Test-SqlStepManagementStudioApplicable -Context $Context)) {
        $layoutProblem = Get-SqlStepManagementStudioLayoutProblem -Context $Context -Required $required
        if ($layoutProblem) {
            $attention = $true
            $parts = @($parts) + $layoutProblem.TrimEnd('.')
        }
    }
    @{ Text = (@($parts) -join '; ') + '.'; Attention = $attention }
}
