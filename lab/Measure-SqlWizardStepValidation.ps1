<#
    .SYNOPSIS
        Times the validation of every wizard step on the PSU host of the lab (requirement N3).

    .DESCRIPTION
        Runs on the Hyper-V host. On the lab's PSU host it starts a new
        PowerShell 7 process with the installed app module, the same module
        PSU loads, and points the module at a temporary test database, so the
        app's own database stays untouched. As an Author of a test customer
        it creates a definition and then calls, per step, the command the
        wizard page runs when the engineer leaves the step:
        Save-SqlWizardAppDraft for steps 1 to 6 and 8, which saves the draft
        and validates the step, and Get-SqlWizardAppReview for steps 10 and
        11, which validate the whole definition. Each call runs once to warm
        up and then the given number of times. The script reports the median,
        the 95th percentile, and the maximum per step, writes them to a
        Markdown file when -ResultPath is given, deletes the test database,
        and fails when a 95th percentile reaches the threshold. The time
        covers the module command, not PSU's round trip from the browser.

        Copy the built module to the lab first with Copy-SqlWizardModule.ps1.
        The script must run elevated on the Hyper-V host, with AutomatedLab
        installed.

    .PARAMETER LabName
        Name of the AutomatedLab lab that Deploy-SqlWizardLab.ps1 created.

    .PARAMETER Iterations
        Timed runs per step after the warm-up run. N3 asks for 20.

    .PARAMETER ThresholdMilliseconds
        Limit for the 95th percentile of every step. N3 asks for 2000.

    .PARAMETER ResultPath
        Optional path of a Markdown file that receives the result table.

    .EXAMPLE
        .\lab\Measure-SqlWizardStepValidation.ps1 -ResultPath .\output\N3-timing.md

        Times every step 20 times on SQLLabPSU1 and writes the table to output\N3-timing.md.
#>
[CmdletBinding()]
param (
    [Parameter()]
    [ValidatePattern('^[A-Za-z0-9]+$')]
    [string]
    $LabName = 'SqlWizardLab',

    [Parameter()]
    [ValidateRange(1, 1000)]
    [int]
    $Iterations = 20,

    [Parameter()]
    [ValidateRange(1, 60000)]
    [int]
    $ThresholdMilliseconds = 2000,

    [Parameter()]
    [string]
    $ResultPath
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 1.0

$currentIdentity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]$currentIdentity
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'This script must run in an elevated (Run as Administrator) PowerShell session.'
}

# Runs on the PSU host in its own PowerShell 7 process and writes one JSON document.
$measurement = {
    param ([int] $Iterations)

    $ErrorActionPreference = 'Stop'
    $env:PSModulePath = 'C:\ProgramData\UniversalAutomation\Repository\Modules;' + $env:PSModulePath
    Import-Module -Name 'PowerShellUniversal.Apps.SQLDashboard'
    $module = Get-Module -Name 'PowerShellUniversal.Apps.SQLDashboard'

    $databasePath = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "sqlwizard-timing-$([guid]::NewGuid().ToString('N')).db"
    Set-PSFConfig -FullName 'SqlInstallWizard.Database.Path' -Value $databasePath
    try {
        $null = Update-SqlWizardDatabase -DatabasePath $databasePath
        $customerId = & $module {
            param ($DatabasePath)
            $admin = New-SqlWizardDataContext -UserName 'timing-admin' -Role 'Administrator' -DatabasePath $DatabasePath
            $customer = New-SqlWizardCustomer -Context $admin -Name 'Timing'
            $null = Add-SqlWizardCustomerRole -Context $admin -CustomerId $customer.Id -RoleName 'Timing-Author' -Permission Author -IdentityGroup 'LAB\Timing-Authors'
            $customer.Id
        } $databasePath

        # The app commands read the signed-in user from these variables, as in a PSU endpoint.
        $User = 'timing-author'
        $Roles = @('SqlWizard-User', 'Timing-Author')
        $definition = New-SqlWizardAppDefinition -CustomerId $customerId -Name 'SQL-TIMING-01' -Confirm:$false

        # Valid input per step, in the form the wizard page sends it.
        $stepInput = [ordered]@{
            1 = @{ topology = 'Standalone'; domain = 'sqlwizard.lab'; nodes = @(@{ ComputerName = 'SQLLABSQL1'; MemoryGB = '16'; LogicalCores = '4' }) }
            2 = @{ sqlVersion = '2022'; edition = 'Developer'; mediaPath = '\\SQLLABPSU1\Media\SQL2022' }
            3 = @{ features = 'Engine'; instanceType = 'Default'; collation = 'Latin1_General_CI_AS' }
            4 = @{ accountType = 'Gmsa'; engineAccountName = 'SQLWIZARD\svcsql1$'; authenticationMode = 'Windows'; sysadminGroups = 'SQLWIZARD\SQL-Admins' }
            5 = @{ dataPath = 'S:\MSSQL\Data'; logPath = 'S:\MSSQL\Log'; tempDbPath = 'S:\MSSQL\TempDB'; backupPath = 'S:\MSSQL\Backup'; checkAllocationUnit = $true; nodeVolumes = @(@{ S = '40' }) }
            6 = @{ tcpPort = '1433'; openFirewall = $true; registerSpn = $false }
            8 = @{ maxMemoryMB = '12288'; maxDop = '4'; optionalTools = 'MaintenanceSolution' }
        }

        $results = [System.Collections.Generic.List[object]]::new()
        $measure = {
            param ($Step, $Name, $Action)
            $first = [System.Diagnostics.Stopwatch]::StartNew()
            $outcome = & $Action
            $first.Stop()
            $times = for ($run = 1; $run -le $Iterations; $run++) {
                $watch = [System.Diagnostics.Stopwatch]::StartNew()
                $null = & $Action
                $watch.Stop()
                $watch.Elapsed.TotalMilliseconds
            }
            $sorted = @($times | Sort-Object)
            $results.Add([pscustomobject]@{
                    Step         = $Step
                    Name         = $Name
                    Valid        = [bool]$outcome.Valid
                    Errors       = @($outcome.Errors | ForEach-Object -Process { "$($_.Field): $($_.Message)" })
                    WarmUpMs     = [math]::Round($first.Elapsed.TotalMilliseconds, 1)
                    MedianMs     = [math]::Round($sorted[[math]::Floor(($sorted.Count - 1) / 2)], 1)
                    P95Ms        = [math]::Round($sorted[[math]::Ceiling(0.95 * $sorted.Count) - 1], 1)
                    MaxMs        = [math]::Round($sorted[-1], 1)
                    Runs         = $sorted.Count
                })
        }

        $names = @{ 1 = 'Topology'; 2 = 'Media'; 3 = 'Features and instance'; 4 = 'Service accounts'; 5 = 'Storage'; 6 = 'Network'; 8 = 'Configuration' }
        # An [ordered] dictionary reads an integer index by position, so walk its entries.
        foreach ($entry in $stepInput.GetEnumerator()) {
            $step = $entry.Key
            $value = $entry.Value
            & $measure $step $names[$step] { Save-SqlWizardAppDraft -DefinitionId $definition.Id -Step $step -Value $value -CurrentStep $step -Confirm:$false }
        }
        & $measure 10 'Review and validate' {
            $review = Get-SqlWizardAppReview -DefinitionId $definition.Id
            [pscustomobject]@{ Valid = $review.Errors.Count -eq 0; Errors = $review.Errors }
        }
        & $measure 11 'Generate (review and packages)' {
            $review = Get-SqlWizardAppReview -DefinitionId $definition.Id
            $null = Get-SqlWizardAppPackage -DefinitionId $definition.Id -IncludeContent
            [pscustomobject]@{ Valid = $review.Errors.Count -eq 0; Errors = $review.Errors }
        }

        [pscustomobject]@{
            ComputerName = $env:COMPUTERNAME
            PSVersion    = $PSVersionTable.PSVersion.ToString()
            ModuleVersion = $module.Version.ToString()
            Steps        = $results
        } | ConvertTo-Json -Depth 5 -Compress
    }
    finally {
        [Microsoft.Data.Sqlite.SqliteConnection]::ClearAllPools()
        Remove-Item -Path "$databasePath*" -Force -ErrorAction SilentlyContinue
    }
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

Write-Information -MessageData "Timing the step validation $Iterations times per step on $psuHost." -InformationAction Continue
$output = Invoke-LabCommand -ComputerName $psuHost -ActivityName 'Time the step validation' -PassThru -NoDisplay -ArgumentList $measurement.ToString(), $Iterations -ScriptBlock {
    param ($Script, $Iterations)
    $scriptPath = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "sqlwizard-timing-$([guid]::NewGuid().ToString('N')).ps1"
    Set-Content -LiteralPath $scriptPath -Value "param ([int] `$Iterations)`n& {`n$Script`n} -Iterations `$Iterations" -Encoding UTF8
    try {
        & 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -NonInteractive -File $scriptPath -Iterations $Iterations 2>&1 | ForEach-Object -Process { "$_" }
    }
    finally {
        Remove-Item -LiteralPath $scriptPath -Force -ErrorAction SilentlyContinue
    }
}

$json = @($output) | Where-Object -FilterScript { $_ -like '{*' } | Select-Object -Last 1
if (-not $json) {
    throw "The timing run on $psuHost returned no result:`n$(@($output) -join "`n")"
}
$result = $json | ConvertFrom-Json

$lines = @(
    "# Step validation timing (N3)"
    ''
    "Measured $(Get-Date -Format 'yyyy-MM-dd HH:mm') on $($result.ComputerName), PowerShell $($result.PSVersion), module $($result.ModuleVersion); $Iterations timed runs per step after one warm-up run; limit for the 95th percentile $ThresholdMilliseconds ms."
    ''
    '| Step | Name | Valid input | Warm-up ms | Median ms | 95th percentile ms | Max ms | Within limit |'
    '| --- | --- | --- | --- | --- | --- | --- | --- |'
)
foreach ($step in $result.Steps) {
    $lines += "| $($step.Step) | $($step.Name) | $(if ($step.Valid) { 'Yes' } else { 'No' }) | $($step.WarmUpMs) | $($step.MedianMs) | $($step.P95Ms) | $($step.MaxMs) | $(if ($step.P95Ms -lt $ThresholdMilliseconds) { 'Yes' } else { 'No' }) |"
}
$lines | Write-Output

$invalid = @($result.Steps | Where-Object -FilterScript { -not $_.Valid })
foreach ($step in $invalid) {
    Write-Warning -Message "Step $($step.Step) did not validate, so its time is not the time of a valid step: $(@($step.Errors) -join '; ')"
}

if ($ResultPath) {
    $parent = Split-Path -Path $ResultPath -Parent
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        $null = New-Item -Path $parent -ItemType Directory -Force
    }
    Set-Content -LiteralPath $ResultPath -Value $lines -Encoding utf8
}

$slow = @($result.Steps | Where-Object -FilterScript { $_.P95Ms -ge $ThresholdMilliseconds })
if ($slow) {
    throw "N3 is not met: the 95th percentile of step(s) $(@($slow.Step) -join ', ') reaches $ThresholdMilliseconds ms."
}
