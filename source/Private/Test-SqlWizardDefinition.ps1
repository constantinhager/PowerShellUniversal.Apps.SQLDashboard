function Test-SqlWizardDefinition {
    <#
    .SYNOPSIS
        Validates the answers of an install definition, per wizard step or as a whole.

    .DESCRIPTION
        Checks the answers of wizard steps 1 to 6 and 8 by type, range, and
        pattern, and applies the topology rules. Returns one validation error
        per problem, with the wizard step, the field, and a message; returns
        nothing when the definition is valid. With -Step only those steps are
        checked, which serves the stepper's per-step validation. Without it
        every step is checked and unknown answers are reported under step 10,
        which is what saving requires, because a click on a step label skips
        the per-step check (spike S1 test 2).

    .PARAMETER Topology
        Topology of the definition: Standalone, FCI, AG, or AGOnFCI.

    .PARAMETER SqlVersion
        SQL Server version key, for example 2022.

    .PARAMETER Answers
        Wizard answers. Numbers must be whole numbers and flags must be
        Boolean values; the page converts text input before validating.

    .PARAMETER Node
        Nodes of the definition, each with ComputerName and optional
        MemoryGB, LogicalCores, and Volumes.

    .PARAMETER SupportedSqlVersion
        Version keys offered today, from Get-SqlWizardSqlVersion.

    .PARAMETER Step
        Wizard steps to check. Defaults to every step phase 1 offers.

    .EXAMPLE
        $errors = Test-SqlWizardDefinition -Topology Standalone -SqlVersion '2022' -Answers $answers -Node $nodes -SupportedSqlVersion (Get-SqlWizardSqlVersion -Context $context).Version

        Returns every problem of the definition; an empty result means it can be saved.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Topology,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $SqlVersion,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]
        $Answers,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [System.Object[]]
        $Node,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]]
        $SupportedSqlVersion,

        [Parameter()]
        [ValidateSet(1, 2, 3, 4, 5, 6, 8)]
        [int[]]
        $Step = @(1, 2, 3, 4, 5, 6, 8)
    )

    $knownAnswers = @(Get-SqlWizardAnswerName)

    $errors = [System.Collections.Generic.List[object]]::new()

    $addError = {
        param ($StepNumber, $Field, $Message)
        $errors.Add([pscustomobject]@{
                PSTypeName = 'SqlWizard.ValidationError'
                Step       = $StepNumber
                Field      = $Field
                Message    = $Message
            })
    }

    $isEmpty = {
        param ($Value)
        $null -eq $Value -or ($Value -is [string] -and $Value.Length -eq 0)
    }

    $checkValue = {
        param ($StepNumber, $Field, $Kind, $Value, [switch]$Optional)
        if ($Optional -and (& $isEmpty $Value)) {
            return
        }
        $message = Test-SqlWizardValue -Kind $Kind -Value $Value
        if ($message) {
            & $addError $StepNumber $Field $message
        }
    }

    $checkInteger = {
        param ($StepNumber, $Field, $Value, [long]$Minimum, [long]$Maximum, [switch]$Optional)
        if ($null -eq $Value) {
            if (-not $Optional) {
                & $addError $StepNumber $Field 'A value is required.'
            }
            return
        }
        if (-not ($Value -is [int] -or $Value -is [long] -or $Value -is [int16] -or $Value -is [byte])) {
            & $addError $StepNumber $Field 'Enter a whole number.'
            return
        }
        if ($Value -lt $Minimum -or $Value -gt $Maximum) {
            & $addError $StepNumber $Field "Enter a number from $Minimum to $Maximum."
        }
    }

    $checkBoolean = {
        param ($StepNumber, $Field, $Value)
        if ($null -ne $Value -and $Value -isnot [bool]) {
            & $addError $StepNumber $Field 'Choose yes or no.'
        }
    }

    $checkChoice = {
        param ($StepNumber, $Field, $Value, [string[]]$Allowed)
        if ($Value -isnot [string] -or $Value -cnotin $Allowed) {
            & $addError $StepNumber $Field "Choose one of: $($Allowed -join ', ')."
        }
    }

    $checkChoiceList = {
        param ($StepNumber, $Field, $Value, [string[]]$Allowed, [int]$MinimumCount)
        $items = @($Value | Where-Object -FilterScript { $null -ne $_ })
        if ($items.Count -lt $MinimumCount) {
            & $addError $StepNumber $Field "Choose at least $MinimumCount of: $($Allowed -join ', ')."
            return
        }
        foreach ($item in $items) {
            if ($item -isnot [string] -or $item -cnotin $Allowed) {
                & $addError $StepNumber $Field "Choose only from: $($Allowed -join ', ')."
                return
            }
        }
        if (@($items | Select-Object -Unique).Count -ne $items.Count) {
            & $addError $StepNumber $Field 'Choose each entry only once.'
        }
    }

    if (1 -in $Step) {
        & $checkValue 1 'domain' 'DomainName' $Answers['domain']

        $nodeNumber = 0
        foreach ($nodeItem in $Node) {
            $nodeNumber++
            $prefix = "nodes[$nodeNumber]"
            & $checkValue 1 "$prefix.ComputerName" 'ComputerName' $nodeItem.ComputerName
            & $checkInteger 1 "$prefix.MemoryGB" $nodeItem.MemoryGB 1 24576 -Optional
            & $checkInteger 1 "$prefix.LogicalCores" $nodeItem.LogicalCores 1 1024 -Optional
        }
    }

    if (1 -in $Step -or 4 -in $Step) {
        foreach ($topologyError in Test-SqlWizardTopology -Topology $Topology -Answers $Answers -Node $Node) {
            if ($topologyError.Step -in $Step) {
                $errors.Add($topologyError)
            }
        }
    }

    if (2 -in $Step) {
        if (& $isEmpty $SqlVersion) {
            & $addError 2 'sqlVersion' 'Choose a SQL Server version.'
        }
        elseif ($SqlVersion -cnotin $SupportedSqlVersion) {
            & $addError 2 'sqlVersion' "SQL Server $SqlVersion is not offered: it is past its extended support, or the pinned dbatools version cannot install it."
        }

        & $checkChoice 2 'edition' $Answers['edition'] @('Express', 'Developer', 'Evaluation', 'Standard', 'Enterprise')
        & $checkValue 2 'mediaPath' 'UncPath' $Answers['mediaPath']
        & $checkValue 2 'updatePath' 'UncPath' $Answers['updatePath'] -Optional
        & $checkValue 2 'productKeySecret' 'SecretName' $Answers['productKeySecret'] -Optional
    }

    if (3 -in $Step) {
        & $checkChoiceList 3 'features' $Answers['features'] @('Engine', 'Replication', 'FullText') 1
        if ('Engine' -cnotin @($Answers['features'])) {
            & $addError 3 'features' 'The Engine feature is required.'
        }
        & $checkValue 3 'instanceName' 'InstanceName' $Answers['instanceName']
        & $checkValue 3 'collation' 'Collation' $Answers['collation']
    }

    if (4 -in $Step) {
        foreach ($accountField in 'engineAccount', 'agentAccount') {
            $account = $Answers[$accountField]
            # SQL Server Express has no SQL Server Agent, so it needs no agent account.
            if ($accountField -eq 'agentAccount' -and $Answers['edition'] -ceq 'Express' -and $null -eq $account) {
                continue
            }
            if ($account -isnot [System.Collections.IDictionary]) {
                & $addError 4 $accountField 'Choose a gMSA, a domain user, or a virtual account.'
                continue
            }

            switch -CaseSensitive ($account['type']) {
                'Gmsa' {
                    & $checkValue 4 "$accountField.name" 'GmsaAccount' $account['name']
                }
                'DomainUser' {
                    & $checkValue 4 "$accountField.name" 'DomainUserAccount' $account['name']
                    & $checkValue 4 "$accountField.secretName" 'SecretName' $account['secretName']
                }
                'Virtual' {
                }
                default {
                    & $addError 4 "$accountField.type" 'Choose Gmsa, DomainUser, or Virtual.'
                }
            }
        }

        & $checkChoice 4 'authenticationMode' $Answers['authenticationMode'] @('Windows', 'Mixed')
        if ($Answers['authenticationMode'] -ceq 'Mixed') {
            & $checkValue 4 'saSecretName' 'SecretName' $Answers['saSecretName']
        }

        $sysadminGroups = @($Answers['sysadminGroups'] | Where-Object -FilterScript { $null -ne $_ })
        if ($sysadminGroups.Count -eq 0) {
            & $addError 4 'sysadminGroups' 'Add at least one Windows group as sysadmin.'
        }
        $groupNumber = 0
        foreach ($group in $sysadminGroups) {
            $groupNumber++
            & $checkValue 4 "sysadminGroups[$groupNumber]" 'WindowsGroup' $group
        }
    }

    if (5 -in $Step) {
        & $checkBoolean 5 'checkAllocationUnit' $Answers['checkAllocationUnit']

        # Node volumes are entered on step 5, in the volume check per node.
        $nodeNumber = 0
        foreach ($nodeItem in $Node) {
            $nodeNumber++
            $volumeNumber = 0
            foreach ($volume in @($nodeItem.Volumes | Where-Object -FilterScript { $null -ne $_ })) {
                $volumeNumber++
                if ($volume.Letter -isnot [string] -or $volume.Letter -cnotmatch '^[A-Za-z]$') {
                    & $addError 5 "nodes[$nodeNumber].Volumes[$volumeNumber].Letter" 'Enter a single drive letter.'
                }
                & $checkInteger 5 "nodes[$nodeNumber].Volumes[$volumeNumber].SizeGB" $volume.SizeGB 1 1048576 -Optional
            }
        }

        foreach ($pathField in 'dataPath', 'logPath', 'tempDbPath', 'backupPath') {
            $path = $Answers[$pathField]
            $message = Test-SqlWizardValue -Kind LocalPath -Value $path
            if ($message) {
                & $addError 5 $pathField $message
                continue
            }

            $driveLetter = ([string]$path).Substring(0, 1).ToUpperInvariant()
            foreach ($nodeItem in $Node) {
                $nodeLetters = @($nodeItem.Volumes | Where-Object -FilterScript { $null -ne $_ } | ForEach-Object -Process { ([string]$_.Letter).ToUpperInvariant() })
                if ($nodeLetters.Count -gt 0 -and $driveLetter -notin $nodeLetters) {
                    & $addError 5 $pathField "Drive $($driveLetter): is not among the volumes of node $($nodeItem.ComputerName)."
                }
            }
        }
    }

    if (6 -in $Step) {
        & $checkValue 6 'tcpPort' 'TcpPort' $Answers['tcpPort']
        & $checkBoolean 6 'openFirewall' $Answers['openFirewall']
        & $checkValue 6 'tlsThumbprint' 'Thumbprint' $Answers['tlsThumbprint'] -Optional
        & $checkBoolean 6 'registerSpn' $Answers['registerSpn']
    }

    if (8 -in $Step) {
        $smallestMemoryMB = $Node |
            Where-Object -FilterScript { $_.MemoryGB -is [int] -or $_.MemoryGB -is [long] } |
            ForEach-Object -Process { [long]$_.MemoryGB * 1024 } |
            Measure-Object -Minimum
        $maxMemoryLimit = if ($smallestMemoryMB.Count -gt 0) { [long]$smallestMemoryMB.Minimum } else { [int]::MaxValue }

        & $checkInteger 8 'maxMemoryMB' $Answers['maxMemoryMB'] 512 $maxMemoryLimit -Optional
        & $checkInteger 8 'maxDop' $Answers['maxDop'] 0 64 -Optional
        & $checkInteger 8 'costThreshold' $Answers['costThreshold'] 0 32767 -Optional
        & $checkInteger 8 'tempDbFileCount' $Answers['tempDbFileCount'] 1 64 -Optional
        & $checkInteger 8 'tempDbFileSizeMB' $Answers['tempDbFileSizeMB'] 8 1048576 -Optional
        & $checkInteger 8 'errorLogCount' $Answers['errorLogCount'] 6 99 -Optional
        if ($null -ne $Answers['optionalTools']) {
            & $checkChoiceList 8 'optionalTools' $Answers['optionalTools'] @('MaintenanceSolution', 'WhoIsActive', 'FirstResponderKit') 0
        }
        & $checkBoolean 8 'installSsms' $Answers['installSsms']
        & $checkValue 8 'ssmsPath' 'UncPath' $Answers['ssmsPath'] -Optional
        if ($Answers['installSsms'] -eq $true -and [string]::IsNullOrWhiteSpace([string]$Answers['ssmsPath'])) {
            & $addError 8 'ssmsPath' 'Enter the UNC path of the SSMS layout, the folder vs_SSMS.exe --layout created.'
        }
    }

    if (-not $PSBoundParameters.ContainsKey('Step')) {
        foreach ($key in $Answers.Keys) {
            if ($key -cnotin $knownAnswers) {
                & $addError 10 ([string]$key) 'This answer is not part of the definition.'
            }
        }
    }

    $errors | Sort-Object -Property Step -Stable
}
