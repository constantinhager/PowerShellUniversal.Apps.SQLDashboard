<#
    .SYNOPSIS
        Installs the app from a feed and checks that install and removal change nothing else in PSU (N8).

    .DESCRIPTION
        Runs on the Hyper-V host. Puts the packed module (.nupkg) into the
        feed that -Feed names:

        - FileShare copies it into the lab's file share feed
          \\SQLLabPSU1\PSRepo.
        - Acr publishes it to the Azure Container Registry -FeedUri with the
          Azure sign-in of this session, unless the registry already holds
          that version. The PSU host gets a short-lived Azure access token
          for the registry's subscription from the Azure CLI (az login), or
          from Az PowerShell when the CLI is missing. ACR refuses a token of
          another tenant.
        - AzureArtifacts publishes it to the Azure Artifacts feed -FeedUri
          (NuGet v3 URL) with the PSCredential (user name and PAT) stored in
          -CredentialVault under -CredentialSecretName, unless the feed
          already holds that version. The PSU host gets the same credential
          and passes it to Save-PSResource, because PSResourceGet 1.2.1
          otherwise asks for the Azure Artifacts Credential Provider.

        For the Azure feeds the PSU host keeps the token or credential in a
        SecretStore vault of the lab account, which PSResourceGet reads
        through the repository's CredentialInfo; the script removes the
        secret and the repository registration afterwards. For ACR,
        PSResourceGet reads the secret as an Azure AD access token and the
        secret name as the tenant ID.

        Then, on the PSU host, it runs four phases, each with a PSU restart,
        because PSU picks up module changes only when it starts:

        1. Removes the app module and records a SHA-256 list of every file
           under PSU's Repository folder except the app's module folder.
        2. Installs the module from the feed with Save-PSResource into
           Repository\Modules, the folder Manage > Modules installs into, and
           records the list again.
        3. Removes the module and records the list a third time.
        4. Installs the module from the feed again, so the lab keeps the app.

        The check passes when the three lists are equal, the installed module
        holds .universal\ and lib\e_sqlite3.dll, and PSU answers on the app's
        URL only while the module is installed. The app's database and the
        customer roles it created stay, as the removal guide says. The script
        reports a table, writes it to a Markdown file when -ResultPath is
        given, and fails when a check fails.

        Pack the module first with .\build.ps1 -Tasks pack in its own process.
        The script must run elevated on the Hyper-V host, with AutomatedLab
        installed.

    .PARAMETER LabName
        Name of the AutomatedLab lab that Deploy-SqlWizardLab.ps1 created.

    .PARAMETER PackagePath
        Path of the module's .nupkg. Defaults to the newest
        PowerShellUniversal.Apps.SQLDashboard.*.nupkg under output.

    .PARAMETER ResultPath
        Optional path of a Markdown file that receives the result.

    .PARAMETER Feed
        The feed to install from: FileShare (default), Acr, or AzureArtifacts.

    .PARAMETER FeedUri
        For Acr the registry URL, for example https://myregistry.azurecr.io;
        for AzureArtifacts the NuGet v3 URL of the feed, ending in
        /nuget/v3/index.json. Not used for FileShare.

    .PARAMETER CredentialVault
        SecretManagement vault on this host that holds the Azure Artifacts
        credential.

    .PARAMETER CredentialSecretName
        Name of the PSCredential secret (any user name, the PAT as password)
        for Azure Artifacts.

    .EXAMPLE
        .\lab\Test-SqlWizardFeedInstall.ps1 -ResultPath .\output\N8-feed-install.md

        Installs and removes the newest packed module on SQLLabPSU1 and writes the result to output\N8-feed-install.md.

    .EXAMPLE
        .\lab\Test-SqlWizardFeedInstall.ps1 -Feed Acr -FeedUri https://myregistry.azurecr.io

        Publishes the newest packed module to the registry if it is missing there and installs it on SQLLabPSU1 from the registry.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', '', Justification = 'CredentialVault and CredentialSecretName name a vault and a secret; they hold no secret.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'The Azure token and the piped secret arrive as plain text and only become SecureString.')]
[CmdletBinding()]
param (
    [Parameter()]
    [ValidatePattern('^[A-Za-z0-9]+$')]
    [string]
    $LabName = 'SqlWizardLab',

    [Parameter()]
    [string]
    $PackagePath,

    [Parameter()]
    [string]
    $ResultPath,

    [Parameter()]
    [ValidateSet('FileShare', 'Acr', 'AzureArtifacts')]
    [string]
    $Feed = 'FileShare',

    [Parameter()]
    [string]
    $FeedUri,

    [Parameter()]
    [string]
    $CredentialVault = 'SqlWizardLocal',

    [Parameter()]
    [string]
    $CredentialSecretName = 'SqlWizardArtifactsPat'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 1.0

$currentIdentity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]$currentIdentity
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'This script must run in an elevated (Run as Administrator) PowerShell session.'
}

$moduleName = 'PowerShellUniversal.Apps.SQLDashboard'
if (-not $PackagePath) {
    $PackagePath = Get-ChildItem -Path (Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'output') -Filter "$moduleName.*.nupkg" -File -Recurse -ErrorAction SilentlyContinue |
        Sort-Object -Property LastWriteTime -Descending |
        Select-Object -First 1 -ExpandProperty FullName
    if (-not $PackagePath) {
        throw 'No packed module found under output. Run .\build.ps1 -Tasks pack first.'
    }
}
$packageName = Split-Path -Path $PackagePath -Leaf
if ($packageName -notmatch "^$([regex]::Escape($moduleName))\.(?<Version>\d+\.\d+\.\d+)(-(?<Prerelease>[0-9A-Za-z]+))?\.nupkg$") {
    throw "$packageName is not a package of $moduleName."
}
$version = $Matches.Version
$prerelease = $Matches.Prerelease

# Runs on the PSU host in its own PowerShell 7 process, which has PSResourceGet, and writes one JSON document.
$phases = {
    param ([string] $ModuleName, [string] $Version, [string] $Prerelease, [string] $FeedName, [string] $FeedUri)

    $ErrorActionPreference = 'Stop'
    $repository = 'C:\ProgramData\UniversalAutomation\Repository'
    $moduleRoot = Join-Path -Path $repository -ChildPath "Modules\$ModuleName"
    $vaultName = 'SqlWizardLabVault'
    # PSCredentialInfo below is a type of this module.
    Import-Module -Name Microsoft.PowerShell.PSResourceGet

    # The secret arrives on standard input, so it never appears on a command line.
    $secretInput = [Console]::In.ReadToEnd() | ConvertFrom-Json
    $registerParameters = @{
        Name    = $FeedName
        Uri     = $FeedUri
        Trusted = $true
    }
    $secretName = $null
    # Dot-sourced inside the try below, so the finally block removes a secret that was stored before a failure.
    $prepareFeed = {
        if ($secretInput.Kind -ne 'None') {
            foreach ($secretModule in 'Microsoft.PowerShell.SecretManagement', 'Microsoft.PowerShell.SecretStore') {
                if (-not (Get-Module -Name $secretModule -ListAvailable)) {
                    Install-PSResource -Name $secretModule -Repository PSGallery -Scope CurrentUser -TrustRepository -Quiet
                }
            }
            Import-Module -Name Microsoft.PowerShell.SecretStore
            # A store with a password would prompt; the lab account's store only holds the secrets of this check.
            $storeReady = $false
            try {
                $storeReady = (Get-SecretStoreConfiguration -ErrorAction Stop).Authentication -eq 'None'
            }
            catch {
                $storeReady = $false
            }
            if (-not $storeReady) {
                Reset-SecretStore -Authentication None -Interaction None -Force -Confirm:$false
            }
            if (-not (Get-SecretVault -Name $vaultName -ErrorAction SilentlyContinue)) {
                Register-SecretVault -Name $vaultName -ModuleName Microsoft.PowerShell.SecretStore
            }
            $secureSecret = ConvertTo-SecureString -String $secretInput.Secret -AsPlainText -Force
            if ($secretInput.Kind -eq 'Acr') {
                # PSResourceGet reads an ACR secret as an Azure AD access token and its name as the tenant ID.
                $secretName = $secretInput.Name
                Set-Secret -Vault $vaultName -Name $secretName -SecureStringSecret $secureSecret
            }
            else {
                $secretName = 'SqlWizardLabFeedCredential'
                Set-Secret -Vault $vaultName -Name $secretName -Secret ([pscredential]::new($secretInput.Name, $secureSecret))
                # For an Azure Artifacts URL PSResourceGet looks for the Azure Artifacts Credential Provider unless told not to.
                $hasCredentialProvider = (Get-Command -Name Register-PSResourceRepository).Parameters.ContainsKey('CredentialProvider')
                Write-Information -MessageData "PSResourceGet $((Get-Module -Name Microsoft.PowerShell.PSResourceGet).Version), -CredentialProvider: $hasCredentialProvider" -InformationAction Continue
                if ($hasCredentialProvider) {
                    $registerParameters.CredentialProvider = 'None'
                }
            }
            $registerParameters.CredentialInfo = [Microsoft.PowerShell.PSResourceGet.UtilClasses.PSCredentialInfo]::new($vaultName, $secretName)
        }
        if (Get-PSResourceRepository -Name $FeedName -ErrorAction SilentlyContinue) {
            Unregister-PSResourceRepository -Name $FeedName
        }
        Register-PSResourceRepository @registerParameters
    }

    $stopUniversal = {
        # Stop-Service waits forever on a service that hangs in StopPending; wait with a limit instead.
        Stop-Service -Name PowerShellUniversal -NoWait
        $deadline = (Get-Date).AddMinutes(2)
        while ((Get-Service -Name PowerShellUniversal).Status -ne 'Stopped' -and (Get-Date) -lt $deadline) {
            Start-Sleep -Seconds 2
        }
        $deadline = (Get-Date).AddMinutes(1)
        while ($universalProcesses = Get-Process -Name 'Universal.Server', 'PowerShellUniversal.Host' -ErrorAction SilentlyContinue) {
            if ((Get-Date) -gt $deadline) {
                $universalProcesses | ForEach-Object -Process { Stop-Process -Id $_.Id -Force }
                break
            }
            Start-Sleep -Seconds 2
        }
    }
    $startUniversal = {
        Start-Service -Name PowerShellUniversal
        $deadline = (Get-Date).AddMinutes(3)
        while (-not (Test-NetConnection -ComputerName localhost -Port 5000 -InformationLevel Quiet -WarningAction SilentlyContinue)) {
            if ((Get-Date) -gt $deadline) {
                throw 'PowerShell Universal did not listen on port 5000 within 3 minutes of the start.'
            }
            Start-Sleep -Seconds 5
        }
        # PSU reads the module configuration after it starts listening.
        Start-Sleep -Seconds 30
    }
    $getFileList = {
        $prefix = $repository.TrimEnd('\') + '\'
        Get-ChildItem -LiteralPath $repository -Recurse -File -Force |
            Where-Object -FilterScript { -not $_.FullName.StartsWith($moduleRoot + '\', [System.StringComparison]::OrdinalIgnoreCase) } |
            ForEach-Object -Process { '{0} {1}' -f (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash, $_.FullName.Substring($prefix.Length) } |
            Sort-Object
    }
    $getAppStatus = {
        # HttpClient reports a redirect as it is; Invoke-WebRequest throws on one.
        $handler = [System.Net.Http.HttpClientHandler]::new()
        $handler.AllowAutoRedirect = $false
        $handler.UseDefaultCredentials = $true
        $client = [System.Net.Http.HttpClient]::new($handler)
        try {
            $client.Timeout = [timespan]::FromSeconds(60)
            [int]$client.GetAsync('http://localhost:5000/sql-install-wizard').GetAwaiter().GetResult().StatusCode
        }
        finally {
            $client.Dispose()
        }
    }
    $installFromFeed = {
        $saveParameters = @{
            Name                = $ModuleName
            Version             = if ($Prerelease) { "$Version-$Prerelease" } else { $Version }
            Repository          = $FeedName
            Path                = Join-Path -Path $repository -ChildPath 'Modules'
            TrustRepository     = $true
            SkipDependencyCheck = $true
        }
        if ($Prerelease) {
            $saveParameters.Prerelease = $true
        }
        if ($secretInput.Kind -eq 'Credential') {
            # PSResourceGet 1.2.1 asks the Azure Artifacts Credential Provider for a pkgs.dev.azure.com URL
            # despite the CredentialInfo; an explicit credential takes precedence.
            $saveParameters.Credential = Get-Secret -Vault $vaultName -Name $secretName
        }
        Save-PSResource @saveParameters
    }
    $removeModule = {
        if (Test-Path -LiteralPath $moduleRoot) {
            Remove-Item -LiteralPath $moduleRoot -Recurse -Force
        }
    }

    try {
        . $prepareFeed

        & $stopUniversal
        & $removeModule
        & $startUniversal
        $before = @(& $getFileList)
        $statusBefore = & $getAppStatus

        & $stopUniversal
        & $installFromFeed
        $installedFolder = Join-Path -Path $moduleRoot -ChildPath $Version
        $installedFiles = [pscustomobject]@{
            Universal = Test-Path -LiteralPath (Join-Path -Path $installedFolder -ChildPath '.universal\schedules.ps1')
            Sqlite    = Test-Path -LiteralPath (Join-Path -Path $installedFolder -ChildPath 'lib\e_sqlite3.dll')
        }
        & $startUniversal
        $installed = @(& $getFileList)
        $statusInstalled = & $getAppStatus

        & $stopUniversal
        & $removeModule
        & $startUniversal
        $removed = @(& $getFileList)
        $statusRemoved = & $getAppStatus

        & $stopUniversal
        & $installFromFeed
        & $startUniversal
        $statusFinal = & $getAppStatus
    }
    finally {
        if ($secretName) {
            # The token or PAT stays on the PSU host only for the check.
            Remove-Secret -Vault $vaultName -Name $secretName -ErrorAction SilentlyContinue
            Unregister-PSResourceRepository -Name $FeedName -ErrorAction SilentlyContinue
        }
        if ((Get-Service -Name PowerShellUniversal).Status -ne 'Running') {
            Start-Service -Name PowerShellUniversal
        }
    }

    [pscustomobject]@{
        FileCount            = $before.Count
        ChangedByInstall     = @(Compare-Object -ReferenceObject $before -DifferenceObject $installed | ForEach-Object -Process { "$($_.SideIndicator) $($_.InputObject)" })
        ChangedByRemoval     = @(Compare-Object -ReferenceObject $before -DifferenceObject $removed | ForEach-Object -Process { "$($_.SideIndicator) $($_.InputObject)" })
        UniversalFolder      = $installedFiles.Universal
        SqliteLibrary        = $installedFiles.Sqlite
        StatusWithoutModule  = $statusBefore
        StatusInstalled      = $statusInstalled
        StatusAfterRemoval   = $statusRemoved
        StatusReinstalled    = $statusFinal
    } | ConvertTo-Json -Depth 4 -Compress
}

try {
    Import-Module -Name AutomatedLab -ErrorAction Stop
}
catch {
    throw "AutomatedLab could not load: $($_.Exception.Message) Start a new PowerShell 7 session and run the script there."
}
Import-Lab -Name $LabName -NoValidation -NoDisplay -ErrorAction SilentlyContinue
$psuHost = Get-LabVM | Where-Object -FilterScript { $_.Name -like '*PSU1' } | Select-Object -First 1 -ExpandProperty Name
if (-not $psuHost) {
    throw "Lab $LabName has no PSU host."
}

$fullVersion = if ($prerelease) { "$version-$prerelease" } else { $version }
# The secret for the PSU host: user name = tenant ID (Acr) or feed user (AzureArtifacts), password = token or PAT.
$feedCredential = $null
switch ($Feed) {
    'FileShare' {
        $feedName = 'SqlWizardLabFeed'
        $FeedUri = 'C:\Shares\PSRepo'
        Write-Information -MessageData "Publishing $packageName to the file share feed of $psuHost." -InformationAction Continue
        Invoke-LabCommand -ComputerName $psuHost -ActivityName 'Remove the package from the feed' -NoDisplay -ArgumentList $packageName -ScriptBlock {
            param ($PackageName)
            Remove-Item -LiteralPath (Join-Path -Path 'C:\Shares\PSRepo' -ChildPath $PackageName) -Force -ErrorAction SilentlyContinue
        }
        Copy-LabFileItem -Path $PackagePath -ComputerName $psuHost -DestinationFolderPath 'C:\Shares\PSRepo'
    }
    'Acr' {
        if ($FeedUri -notmatch '^https://[a-z0-9]+\.azurecr\.io/?$') {
            throw "-FeedUri must be the registry URL, for example https://myregistry.azurecr.io; got '$FeedUri'."
        }
        $feedName = 'SqlWizardLabAcr'
        # ACR accepts only a token of the registry's own tenant, so ask for the registry's subscription.
        if (Get-Command -Name az -ErrorAction SilentlyContinue) {
            $registryName = ([uri]$FeedUri).Host.Split('.')[0]
            $registryId = az acr show --name $registryName --query id --output tsv
            if ($LASTEXITCODE -ne 0 -or $registryId -notmatch '^/subscriptions/(?<Subscription>[^/]+)/') {
                throw "The Azure CLI does not find the registry $registryName. Sign in with az login."
            }
            $cliToken = az account get-access-token --subscription $Matches.Subscription --resource 'https://management.azure.com' --query '{token:accessToken, tenant:tenant}' --output json | ConvertFrom-Json
            if ($LASTEXITCODE -ne 0 -or -not $cliToken.token) {
                throw 'The Azure CLI returned no access token. Sign in with az login.'
            }
            $feedCredential = [pscredential]::new($cliToken.tenant, (ConvertTo-SecureString -String $cliToken.token -AsPlainText -Force))
            $cliToken = $null
        }
        else {
            Import-Module -Name Az.Accounts -ErrorAction Stop
            $accessToken = Get-AzAccessToken -ResourceUrl 'https://management.azure.com' -ErrorAction Stop
            $secureToken = if ($accessToken.Token -is [securestring]) { $accessToken.Token } else { ConvertTo-SecureString -String $accessToken.Token -AsPlainText -Force }
            $feedCredential = [pscredential]::new($accessToken.TenantId, $secureToken)
        }
    }
    'AzureArtifacts' {
        if ($FeedUri -notmatch '^https://pkgs\.dev\.azure\.com/.+/nuget/v3/index\.json$') {
            throw "-FeedUri must be the NuGet v3 URL of the feed, ending in /nuget/v3/index.json; got '$FeedUri'."
        }
        $feedName = 'SqlWizardLabArtifacts'
        $feedCredential = Get-Secret -Vault $CredentialVault -Name $CredentialSecretName -ErrorAction Stop
        if ($feedCredential -isnot [pscredential]) {
            throw "Secret $CredentialSecretName in vault $CredentialVault must be a PSCredential with the PAT as password."
        }
    }
}

if ($Feed -ne 'FileShare') {
    # Publish from this host unless the feed holds the version already; feeds refuse to overwrite a version.
    $hostRepository = "SqlWizard$Feed"
    $existing = Get-PSResourceRepository -Name $hostRepository -ErrorAction SilentlyContinue
    if ($existing -and $existing.Uri.AbsoluteUri.TrimEnd('/') -ne $FeedUri.TrimEnd('/')) {
        Unregister-PSResourceRepository -Name $hostRepository
        $existing = $null
    }
    if (-not $existing) {
        Register-PSResourceRepository -Name $hostRepository -Uri $FeedUri -Trusted
    }
    $credentialParameter = @{}
    if ($Feed -eq 'AzureArtifacts') {
        $credentialParameter.Credential = $feedCredential
    }
    $published = Find-PSResource -Name $moduleName -Version $fullVersion -Prerelease -Repository $hostRepository @credentialParameter -ErrorAction SilentlyContinue
    if ($published) {
        Write-Information -MessageData "$moduleName $fullVersion is already in $FeedUri." -InformationAction Continue
    }
    else {
        Write-Information -MessageData "Publishing $packageName to $FeedUri." -InformationAction Continue
        $publishParameters = @{
            NupkgPath  = $PackagePath
            Repository = $hostRepository
        }
        if ($Feed -eq 'AzureArtifacts') {
            $publishParameters.Credential = $feedCredential
            # Azure Artifacts ignores the API key, but NuGet needs one.
            $publishParameters.ApiKey = 'AzureArtifacts'
        }
        Publish-PSResource @publishParameters
    }
}

Write-Information -MessageData "Installing and removing $moduleName $version from $Feed on $psuHost; PSU restarts four times." -InformationAction Continue
$output = Invoke-LabCommand -ComputerName $psuHost -ActivityName 'Install and remove the app' -PassThru -NoDisplay -ArgumentList $phases.ToString(), $moduleName, $version, ([string]$prerelease), $feedName, $FeedUri, $feedCredential -ScriptBlock {
    param ($Script, $ModuleName, $Version, $Prerelease, $FeedName, $FeedUri, [pscredential] $FeedCredential)
    $scriptPath = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "sqlwizard-feed-$([guid]::NewGuid().ToString('N')).ps1"
    Set-Content -LiteralPath $scriptPath -Value "param ([string] `$ModuleName, [string] `$Version, [string] `$Prerelease, [string] `$FeedName, [string] `$FeedUri)`n& {`n$Script`n} -ModuleName `$ModuleName -Version `$Version -Prerelease `$Prerelease -FeedName `$FeedName -FeedUri `$FeedUri" -Encoding UTF8
    $secretInput = if ($FeedCredential) {
        $kind = if ($FeedName -eq 'SqlWizardLabAcr') { 'Acr' } else { 'Credential' }
        @{ Kind = $kind; Name = $FeedCredential.UserName; Secret = $FeedCredential.GetNetworkCredential().Password } | ConvertTo-Json -Compress
    }
    else {
        @{ Kind = 'None' } | ConvertTo-Json -Compress
    }
    try {
        $secretInput | & 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -NonInteractive -File $scriptPath -ModuleName $ModuleName -Version $Version -Prerelease $Prerelease -FeedName $FeedName -FeedUri $FeedUri 2>&1 | ForEach-Object -Process { "$_" }
    }
    finally {
        $secretInput = $null
        Remove-Item -LiteralPath $scriptPath -Force -ErrorAction SilentlyContinue
    }
}

$json = @($output) | Where-Object -FilterScript { $_ -like '{*' } | Select-Object -Last 1
if (-not $json) {
    throw "The install run on $psuHost returned no result:`n$(@($output) -join "`n")"
}
$result = $json | ConvertFrom-Json

$checks = @(
    [pscustomobject]@{ Check = 'Install changes no other file in Repository'; Passed = @($result.ChangedByInstall).Count -eq 0; Detail = "$($result.FileCount) files compared; $(@($result.ChangedByInstall).Count) differ" }
    [pscustomobject]@{ Check = 'Removal changes no other file in Repository'; Passed = @($result.ChangedByRemoval).Count -eq 0; Detail = "$(@($result.ChangedByRemoval).Count) differ" }
    [pscustomobject]@{ Check = 'The installed module holds .universal and the SQLite library'; Passed = $result.UniversalFolder -and $result.SqliteLibrary; Detail = ".universal: $($result.UniversalFolder), e_sqlite3.dll: $($result.SqliteLibrary)" }
    [pscustomobject]@{ Check = 'PSU serves the app only while the module is installed'; Passed = $result.StatusInstalled -ne $result.StatusWithoutModule -and $result.StatusAfterRemoval -eq $result.StatusWithoutModule -and $result.StatusReinstalled -eq $result.StatusInstalled; Detail = "HTTP without module $($result.StatusWithoutModule), installed $($result.StatusInstalled), removed $($result.StatusAfterRemoval), reinstalled $($result.StatusReinstalled)" }
)

$lines = @(
    "# Install from the $Feed feed and coexistence (N8)"
    ''
    "Checked $(Get-Date -Format 'yyyy-MM-dd HH:mm') on $psuHost with $packageName from $FeedUri."
    ''
    '| Check | Passed | Detail |'
    '| --- | --- | --- |'
)
foreach ($check in $checks) {
    $lines += "| $($check.Check) | $(if ($check.Passed) { 'Yes' } else { 'No' }) | $($check.Detail) |"
}
foreach ($difference in @($result.ChangedByInstall) + @($result.ChangedByRemoval)) {
    $lines += ''
    $lines += "- $difference"
}
$lines | Write-Output

if ($ResultPath) {
    $parent = Split-Path -Path $ResultPath -Parent
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        $null = New-Item -Path $parent -ItemType Directory -Force
    }
    Set-Content -LiteralPath $ResultPath -Value $lines -Encoding utf8
}

$failed = @($checks | Where-Object -FilterScript { -not $_.Passed })
if ($failed) {
    throw "The feed install check failed: $(@($failed.Check) -join '; ')."
}
