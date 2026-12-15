function Get-SqlWizardAppNodeFact {
    <#
    .SYNOPSIS
        Looks up the memory, logical cores, and volumes of a node over CIM.

    .DESCRIPTION
        Called from step 1 of the wizard page; the user comes from the app's
        $User and $Roles. Opens a CIM session from the PSU host to the node,
        with a time limit, and reads its total memory, logical processors, and
        local fixed disks with their allocation unit, and its operating system.
        Nothing is changed on the node. The lookup runs as the PSU service
        account, which needs read access over WinRM and WMI on the node. The lookup is
        optional: in many networks the PSU host cannot reach the nodes, and
        the user types the facts instead. Only an Administrator or an Author
        of at least one customer may look up nodes.

    .PARAMETER ComputerName
        NetBIOS name of the node.

    .PARAMETER Domain
        DNS domain of the node. When given, the lookup uses the fully
        qualified name ComputerName.Domain.

    .PARAMETER TimeoutSeconds
        Time limit of the CIM connection and each query, in seconds.

    .EXAMPLE
        Get-SqlWizardAppNodeFact -ComputerName 'SQL01' -Domain 'contoso.com'

        Returns MemoryGB, LogicalCores, OperatingSystem, and Volumes of SQL01.contoso.com.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [string]
        $ComputerName,

        [Parameter()]
        [string]
        $Domain,

        [Parameter()]
        [ValidateRange(5, 120)]
        [int]
        $TimeoutSeconds = 15
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    if (-not $context.IsAdministrator -and -not (@(Get-SqlWizardCustomer -Context $context) | Where-Object -FilterScript { $_.Permission -eq 'Author' })) {
        throw [System.UnauthorizedAccessException]::new('Only an Author of a customer can look up nodes.')
    }

    $nameError = Test-SqlWizardValue -Kind ComputerName -Value $ComputerName
    if ($nameError) {
        throw [System.ArgumentException]::new("Computer name: $nameError")
    }
    $target = $ComputerName
    if (-not [string]::IsNullOrWhiteSpace($Domain)) {
        $domainError = Test-SqlWizardValue -Kind DomainName -Value $Domain.Trim()
        if ($domainError) {
            throw [System.ArgumentException]::new("Domain: $domainError")
        }
        $target = "$ComputerName.$($Domain.Trim())"
    }

    # The lookup runs as the PSU service account; as LocalSystem it reaches the node as the PSU host's computer account.
    $explain = {
        param ($ErrorRecord)
        if ($ErrorRecord.Exception.Message -match 'Access is denied|0x80070005') {
            "The PSU service account ($([System.Security.Principal.WindowsIdentity]::GetCurrent().Name)) may not read $target over WinRM. Grant it read access on the node (Remote Management Users and WMI remote access on root\cimv2), or enter the facts by hand."
        }
        else {
            "$target cannot be reached from the PSU host over WinRM, so enter its facts by hand: $($ErrorRecord.Exception.Message)"
        }
    }

    $sessionOption = New-CimSessionOption -Protocol Wsman
    try {
        $session = New-CimSession -ComputerName $target -SessionOption $sessionOption -OperationTimeoutSec $TimeoutSeconds -ErrorAction Stop
    }
    catch {
        throw [System.InvalidOperationException]::new((& $explain $_))
    }

    try {
        $system = Get-CimInstance -CimSession $session -ClassName Win32_ComputerSystem -OperationTimeoutSec $TimeoutSeconds -ErrorAction Stop
        $operatingSystem = Get-CimInstance -CimSession $session -ClassName Win32_OperatingSystem -OperationTimeoutSec $TimeoutSeconds -ErrorAction Stop
        $disks = @(Get-CimInstance -CimSession $session -ClassName Win32_LogicalDisk -Filter 'DriveType = 3' -OperationTimeoutSec $TimeoutSeconds -ErrorAction Stop)
        $volumes = @(Get-CimInstance -CimSession $session -ClassName Win32_Volume -Filter 'DriveType = 3' -OperationTimeoutSec $TimeoutSeconds -ErrorAction Stop)
    }
    catch {
        throw [System.InvalidOperationException]::new((& $explain $_))
    }
    finally {
        Remove-CimSession -CimSession $session -ErrorAction SilentlyContinue
    }

    Write-PSFMessage -Level Verbose -Message "$($context.UserName) looked up the facts of node $target." -Tag 'Node' -Data @{ ComputerName = $target; UserName = $context.UserName }
    [pscustomobject]@{
        PSTypeName      = 'SqlWizard.NodeFact'
        ComputerName    = $ComputerName
        MemoryGB        = [int][Math]::Round([double]$system.TotalPhysicalMemory / 1GB)
        LogicalCores    = [int]$system.NumberOfLogicalProcessors
        OperatingSystem = [string]$operatingSystem.Caption
        Volumes         = @(foreach ($disk in $disks | Sort-Object -Property DeviceID) {
                $volume = $volumes | Where-Object -FilterScript { $_.DriveLetter -eq $disk.DeviceID } | Select-Object -First 1
                @{
                    Letter           = ([string]$disk.DeviceID).TrimEnd(':')
                    SizeGB           = [int][Math]::Floor([double]$disk.Size / 1GB)
                    AllocationUnitKB = if ($volume -and $volume.BlockSize) { [int]($volume.BlockSize / 1KB) } else { $null }
                }
            })
    }
}
