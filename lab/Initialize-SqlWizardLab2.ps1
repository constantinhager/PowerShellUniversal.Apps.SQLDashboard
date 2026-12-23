<#
    .SYNOPSIS
        Extends the lab for phase 2 (LAB2): OU structure, AD team and deploy identity, step module, and a test mail server.

    .DESCRIPTION
        Builds what the phase 2 work packages need on the lab and checks it:

        - Takes the Hyper-V checkpoint BeforeLAB2 of SQLLabDC1, SQLLabPSU1,
          and SQLLabRUN1 unless it exists.
        - On SQLLabDC1: creates the OU structure under OU=SqlWizardLab, moves
          the servers, gMSAs, Contoso users and groups, and lab groups there,
          and creates
          - the AD team group AD-SqlServiceAccounts with the user adteam1. The
            group may create, change, and delete gMSAs in
            OU=SQL gMSAs, including their SPNs;
          - the SQL deploy identity svc-sqldeploy in the group SQL-Deploy,
            which is local administrator on the SQL nodes and the run host
            but has no rights in AD;
          - the user lab-outsider, who is in none of the customer's groups;
          - the group Contoso-StepMaintainer with the user contoso-steps, for
            the customer's PSU role Contoso-StepMaintainer (WP12).
          Passwords are random and kept in the local vault, as the
          PSCredential secrets SqlWizardLab-<account>; they are never printed.
        - Checks the delegation: adteam1 creates a gMSA, adds an SPN, and
          deletes it; svc-sqldeploy gets access denied on New-ADServiceAccount
          and on Set-ADServiceAccount -ServicePrincipalNames.
        - Publishes the step module SqlInstallSteps.Lab from the lab folder to
          the file share feed \\SQLLabPSU1\PSRepo and saves it on SQLLabRUN1
          with Save-PSResource.
        - Installs smtp4dev on SQLLabPSU1 as the Windows service Smtp4dev:
          SMTP on port 25 and the web interface on WebPort, open to the lab
          subnet. The download is checked against its SHA-256 digest. A test
          mail sent from SQLLabRUN1 must arrive.

        Writes the result to lab\results\lab2\Lab2Result.json. Every step can
        run again. Run elevated in PowerShell 7.4 or later on the Hyper-V
        host, with AutomatedLab and Microsoft.PowerShell.SecretStore
        installed.

    .PARAMETER LabName
        Name of the AutomatedLab lab that Deploy-SqlWizardLab.ps1 created.

    .PARAMETER SnapshotName
        Name of the Hyper-V checkpoint taken before the first change.

    .PARAMETER Vault
        SecretManagement vault on the Hyper-V host that keeps the passwords
        of the lab accounts.

    .PARAMETER Smtp4devVersion
        Release of smtp4dev to install.

    .PARAMETER Smtp4devSha256
        SHA-256 digest of Rnwood.Smtp4dev-win-x64-<version>.zip, as the
        GitHub release lists it.

    .PARAMETER WebPort
        Port of the smtp4dev web interface; 5000 and 5001 belong to
        PowerShell Universal.

    .EXAMPLE
        .\lab\Initialize-SqlWizardLab2.ps1

        Extends the lab and prints the checks.
#>
#Requires -Version 7.4
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'The password is generated here and goes straight into the vault; it is never printed or stored as text.')]
[CmdletBinding()]
param (
    [Parameter()]
    [ValidatePattern('^[A-Za-z0-9]+$')]
    [string]
    $LabName = 'SqlWizardLab',

    [Parameter()]
    [ValidatePattern('^[A-Za-z0-9-]+$')]
    [string]
    $SnapshotName = 'BeforeLAB2',

    [Parameter()]
    [string]
    $Vault = 'SqlWizardLocal',

    [Parameter()]
    [ValidatePattern('^\d+\.\d+\.\d+$')]
    [string]
    $Smtp4devVersion = '3.16.1',

    [Parameter()]
    [ValidatePattern('^[0-9a-f]{64}$')]
    [string]
    $Smtp4devSha256 = '0c69374d909ab7b61312f8c4edce4da46474d6dd4f25e289fe1d61643e62a3a1',

    [Parameter()]
    [ValidateRange(1024, 65535)]
    [int]
    $WebPort = 5100
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 1.0

$principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this script elevated: Hyper-V checkpoints need administrator rights.'
}

$result = [ordered]@{ Date = (Get-Date).ToString('s') }
$dc = 'SQLLabDC1'; $psuHost = 'SQLLabPSU1'; $runHost = 'SQLLabRUN1'; $sqlNodes = @('SQLLabSQL1', 'SQLLabSQL2')

Import-Lab -Name $LabName -NoValidation -NoDisplay -ErrorAction SilentlyContinue

# 1. Checkpoints before the first change.
foreach ($vm in $dc, $psuHost, $runHost) {
    if (-not (Get-VMSnapshot -VMName $vm -Name $SnapshotName -ErrorAction SilentlyContinue)) {
        Checkpoint-LabVM -ComputerName $vm -SnapshotName $SnapshotName
        Write-Information -InformationAction Continue -MessageData "Checkpoint $SnapshotName of $vm taken."
    }
}

# 2. Passwords of the new accounts: random, kept in the local vault, never printed.
$netBios = 'sqlwizard'
$accounts = [ordered]@{
    adteam1         = 'Member of the AD team: creates gMSAs and registers SPNs'
    'svc-sqldeploy' = 'SQL deploy identity: local administrator on the SQL nodes, no rights in AD'
    'lab-outsider'  = 'Lab user in none of the customer groups'
    'contoso-steps' = 'Step maintainer of the customer Contoso'
}
$newPassword = {
    $sets = 'ABCDEFGHJKLMNPQRSTUVWXYZ', 'abcdefghijkmnopqrstuvwxyz', '23456789', '!#%+=?@'
    $chars = foreach ($set in $sets) { $set[[System.Security.Cryptography.RandomNumberGenerator]::GetInt32($set.Length)] }
    $all = -join $sets
    $chars += foreach ($i in 1..20) { $all[[System.Security.Cryptography.RandomNumberGenerator]::GetInt32($all.Length)] }
    -join ($chars | Sort-Object -Property { [System.Security.Cryptography.RandomNumberGenerator]::GetInt32([int]::MaxValue) })
}
$credentials = @{}
foreach ($name in $accounts.Keys) {
    $secretName = "SqlWizardLab-$name"
    if (-not (Get-SecretInfo -Vault $Vault -Name $secretName -ErrorAction SilentlyContinue)) {
        $secure = ConvertTo-SecureString -String (& $newPassword) -AsPlainText -Force
        Set-Secret -Vault $Vault -Name $secretName -Secret ([pscredential]::new("$netBios\$name", $secure))
        Write-Information -InformationAction Continue -MessageData "Password of $name created in vault $Vault as $secretName."
    }
    $credentials[$name] = Get-Secret -Vault $Vault -Name $secretName
}

# AutomatedLab copies the caller's preference and turns errors it normally ignores into stops; each remote step is checked below instead.
$ErrorActionPreference = 'Continue'

# 3. OU structure, accounts, groups, moves, and the delegation on SQLLabDC1.
$adResult = Invoke-LabCommand -ComputerName $dc -PassThru -NoDisplay -ArgumentList $credentials['adteam1'], $credentials['svc-sqldeploy'], $credentials['lab-outsider'], $credentials['contoso-steps'] -ScriptBlock {
    param ([pscredential]$TeamCredential, [pscredential]$DeployCredential, [pscredential]$OutsiderCredential, [pscredential]$StepsCredential)
    $ErrorActionPreference = 'Stop'
    $domainDn = (Get-ADDomain).DistinguishedName
    $root = "OU=SqlWizardLab,$domainDn"
    $ous = @(
        , @('SqlWizardLab', $domainDn, 'Everything the SQL Install Wizard lab adds to AD')
        , @('Servers', $root, 'Member servers of the lab')
        , @('SQL', "OU=Servers,$root", 'SQL Server nodes')
        , @('Management', "OU=Servers,$root", 'PowerShell Universal host and run host')
        , @('Service Accounts', $root, 'Service accounts and the deploy identity')
        , @('SQL gMSAs', "OU=Service Accounts,$root", 'gMSAs of the SQL Server services; managed by AD-SqlServiceAccounts')
        , @('Deploy', "OU=Service Accounts,$root", 'Identities that run install packages')
        , @('Users', $root, 'People of the lab')
        , @('Contoso', "OU=Users,$root", 'Users of the customer Contoso')
        , @('Teams', "OU=Users,$root", 'Members of the teams that hold rights, for example the AD team')
        , @('Staff', "OU=Users,$root", 'Lab users without a customer')
        , @('Groups', $root, 'Groups of the lab')
        , @('Contoso', "OU=Groups,$root", 'Groups of the customer Contoso')
        , @('Roles', "OU=Groups,$root", 'Groups that map to roles: SQL sysadmins, readers, deployers')
        , @('Delegation', "OU=Groups,$root", 'Groups that hold delegated rights in AD')
    )
    foreach ($ou in $ous) {
        $dn = "OU=$($ou[0]),$($ou[1])"
        if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$dn'" -ErrorAction SilentlyContinue)) {
            New-ADOrganizationalUnit -Name $ou[0] -Path $ou[1] -Description $ou[2] -ProtectedFromAccidentalDeletion $true
            "Created $dn"
        }
    }
    $gmsaOu = "OU=SQL gMSAs,OU=Service Accounts,$root"

    $ensureGroup = {
        param ($Name, $Path, $Description)
        $group = Get-ADGroup -Filter "Name -eq '$Name'" -ErrorAction SilentlyContinue
        if (-not $group) {
            New-ADGroup -Name $Name -SamAccountName $Name -GroupScope Global -GroupCategory Security -Path $Path -Description $Description
            "Created group $Name"
        }
        elseif ($group.DistinguishedName -notlike "*,$Path") {
            Move-ADObject -Identity $group.DistinguishedName -TargetPath $Path
            "Moved group $Name to $Path"
        }
    }
    & $ensureGroup 'AD-SqlServiceAccounts' "OU=Delegation,OU=Groups,$root" 'AD team: creates, changes, and deletes the gMSAs of SQL Server, including their SPNs'
    & $ensureGroup 'SQL-Deploy' "OU=Roles,OU=Groups,$root" 'Run SQL Server install packages: local administrator on the SQL nodes and the run host'
    foreach ($name in 'SQL-Admins', 'Lab-Reader') { & $ensureGroup $name "OU=Roles,OU=Groups,$root" '' }
    foreach ($name in 'Contoso-Admins', 'Contoso-Author', 'Contoso-Reader', 'Contoso-StepMaintainer') { & $ensureGroup $name "OU=Contoso,OU=Groups,$root" '' }

    $ensureUser = {
        param ([pscredential]$Credential, $DisplayName, $Path, $Description)
        $sam = $Credential.UserName.Split('\')[-1]
        $user = Get-ADUser -Filter "SamAccountName -eq '$sam'" -ErrorAction SilentlyContinue
        if (-not $user) {
            New-ADUser -Name $DisplayName -SamAccountName $sam -UserPrincipalName "$sam@$((Get-ADDomain).DNSRoot)" -DisplayName $DisplayName -Description $Description -Path $Path -AccountPassword $Credential.Password -Enabled $true -PasswordNeverExpires $true -CannotChangePassword $true
            "Created user $sam"
        }
        else {
            # The vault is the source of the password, so a run after a new vault keeps both in step.
            Set-ADAccountPassword -Identity $user -Reset -NewPassword $Credential.Password
            if ($user.DistinguishedName -notlike "*,$Path") {
                Move-ADObject -Identity $user.DistinguishedName -TargetPath $Path
                "Moved user $sam to $Path"
            }
        }
    }
    & $ensureUser $TeamCredential 'AD Team Member' "OU=Teams,OU=Users,$root" 'Member of the AD team (AD-SqlServiceAccounts)'
    & $ensureUser $DeployCredential 'SQL Deploy' "OU=Deploy,OU=Service Accounts,$root" 'SQL deploy identity: runs install packages, no rights in AD'
    & $ensureUser $OutsiderCredential 'Lab Outsider' "OU=Staff,OU=Users,$root" 'In none of the customer groups'
    & $ensureUser $StepsCredential 'Contoso Steps' "OU=Contoso,OU=Users,$root" 'Step maintainer of the customer Contoso (Contoso-StepMaintainer)'

    foreach ($membership in @(@('AD-SqlServiceAccounts', 'adteam1'), @('SQL-Deploy', 'svc-sqldeploy'), @('Contoso-StepMaintainer', 'contoso-steps'))) {
        if (-not (Get-ADGroupMember -Identity $membership[0] | Where-Object -Property SamAccountName -EQ $membership[1])) {
            Add-ADGroupMember -Identity $membership[0] -Members $membership[1]
            "Added $($membership[1]) to $($membership[0])"
        }
    }

    # Existing lab objects: by name, from wherever they are now.
    $moves = @(
        , @('user', 'Contoso Admin', "OU=Contoso,OU=Users,$root")
        , @('user', 'Contoso Author', "OU=Contoso,OU=Users,$root")
        , @('user', 'Contoso Reader', "OU=Contoso,OU=Users,$root")
        , @('user', 'Lab Reader', "OU=Staff,OU=Users,$root")
        , @('msDS-GroupManagedServiceAccount', 'sqlsvc1', $gmsaOu)
        , @('msDS-GroupManagedServiceAccount', 'sqlsvc2', $gmsaOu)
        , @('computer', 'SQLLABSQL1', "OU=SQL,OU=Servers,$root")
        , @('computer', 'SQLLABSQL2', "OU=SQL,OU=Servers,$root")
        , @('computer', 'SQLLABPSU1', "OU=Management,OU=Servers,$root")
        , @('computer', 'SQLLABRUN1', "OU=Management,OU=Servers,$root")
    )
    foreach ($move in $moves) {
        $object = Get-ADObject -Filter "objectClass -eq '$($move[0])' -and Name -eq '$($move[1])'"
        if ($object -and $object.DistinguishedName -notlike "*,$($move[2])") {
            Move-ADObject -Identity $object.DistinguishedName -TargetPath $move[2]
            "Moved $($move[1]) to $($move[2])"
        }
    }

    # Delegation: the AD team creates and deletes gMSAs in the gMSA OU and has full control of them.
    $gmsaClass = [guid](Get-ADObject -SearchBase (Get-ADRootDSE).schemaNamingContext -Filter "lDAPDisplayName -eq 'msDS-GroupManagedServiceAccount'" -Properties schemaIDGUID).schemaIDGUID
    $team = [System.Security.Principal.SecurityIdentifier](Get-ADGroup -Identity 'AD-SqlServiceAccounts').SID
    $acl = Get-Acl -Path "AD:$gmsaOu"
    $rules = @(
        [System.DirectoryServices.ActiveDirectoryAccessRule]::new($team, [System.DirectoryServices.ActiveDirectoryRights]'CreateChild, DeleteChild', [System.Security.AccessControl.AccessControlType]::Allow, $gmsaClass, [System.DirectoryServices.ActiveDirectorySecurityInheritance]::All)
        [System.DirectoryServices.ActiveDirectoryAccessRule]::new($team, [System.DirectoryServices.ActiveDirectoryRights]::GenericAll, [System.Security.AccessControl.AccessControlType]::Allow, [System.DirectoryServices.ActiveDirectorySecurityInheritance]::Descendents, $gmsaClass)
    )
    $changed = $false
    foreach ($rule in $rules) {
        $present = $acl.Access | Where-Object -FilterScript {
            $_.IdentityReference.Translate([System.Security.Principal.SecurityIdentifier]) -eq $team -and $_.ActiveDirectoryRights -eq $rule.ActiveDirectoryRights -and
            $_.ObjectType -eq $rule.ObjectType -and $_.InheritedObjectType -eq $rule.InheritedObjectType -and -not $_.IsInherited
        }
        if (-not $present) { $acl.AddAccessRule($rule); $changed = $true }
    }
    if ($changed) {
        Set-Acl -Path "AD:$gmsaOu" -AclObject $acl
        "Delegated gMSA management in $gmsaOu to AD-SqlServiceAccounts"
    }

    # Checks with the credentials of the two identities.
    $checks = [ordered]@{}
    $probe = 'lab2probe'
    $dnsRoot = (Get-ADDomain).DNSRoot
    try {
        Get-ADServiceAccount -Filter "Name -eq '$probe'" | Remove-ADServiceAccount -Confirm:$false
        New-ADServiceAccount -Name $probe -DNSHostName "$probe.$dnsRoot" -Path $gmsaOu -Credential $TeamCredential -Server $env:COMPUTERNAME
        Set-ADServiceAccount -Identity $probe -ServicePrincipalNames @{ Add = "MSSQLSvc/$probe.$($dnsRoot):1433" } -Credential $TeamCredential -Server $env:COMPUTERNAME
        Remove-ADServiceAccount -Identity $probe -Confirm:$false -Credential $TeamCredential -Server $env:COMPUTERNAME
        $checks['TeamCreatesGmsaWithSpn'] = 'Passed'
    }
    catch {
        $checks['TeamCreatesGmsaWithSpn'] = "Failed: $($_.Exception.Message)"
        Get-ADServiceAccount -Filter "Name -eq '$probe'" | Remove-ADServiceAccount -Confirm:$false
    }
    $expectDenied = {
        param ($Name, [scriptblock]$Action, [scriptblock]$Undo)
        try {
            & $Action
            & $Undo
            $checks[$Name] = 'Failed: the deploy identity was allowed'
        }
        catch [System.UnauthorizedAccessException] {
            $checks[$Name] = 'Passed: access denied'
        }
        catch {
            $checks[$Name] = if ($_.Exception.Message -match 'Access is denied|Insufficient access') { 'Passed: access denied' } else { "Failed: $($_.Exception.Message)" }
        }
    }
    & $expectDenied 'DeployDeniedNewGmsa' {
        New-ADServiceAccount -Name 'lab2deny' -DNSHostName "lab2deny.$dnsRoot" -Path $gmsaOu -Credential $DeployCredential -Server $env:COMPUTERNAME
    } { Get-ADServiceAccount -Filter "Name -eq 'lab2deny'" | Remove-ADServiceAccount -Confirm:$false }
    & $expectDenied 'DeployDeniedNewGmsaDefaultContainer' {
        New-ADServiceAccount -Name 'lab2deny' -DNSHostName "lab2deny.$dnsRoot" -Credential $DeployCredential -Server $env:COMPUTERNAME
    } { Get-ADServiceAccount -Filter "Name -eq 'lab2deny'" | Remove-ADServiceAccount -Confirm:$false }
    & $expectDenied 'DeployDeniedSetSpn' {
        Set-ADServiceAccount -Identity 'sqlsvc1' -ServicePrincipalNames @{ Add = "MSSQLSvc/lab2deny.$($dnsRoot):1433" } -Credential $DeployCredential -Server $env:COMPUTERNAME
    } { Set-ADServiceAccount -Identity 'sqlsvc1' -ServicePrincipalNames @{ Remove = "MSSQLSvc/lab2deny.$($dnsRoot):1433" } }
    $outsiderGroups = @(Get-ADPrincipalGroupMembership -Identity 'lab-outsider' | ForEach-Object -Process { $_.Name })
    $checks['OutsiderGroups'] = $outsiderGroups -join ', '
    $checks
}
$checks = $adResult | Where-Object -FilterScript { $_ -is [System.Collections.IDictionary] } | Select-Object -Last 1
if (-not $checks) { throw 'The AD part on SQLLabDC1 failed; see the errors above.' }
$adResult | Where-Object -FilterScript { $_ -is [string] } | ForEach-Object -Process { Write-Information -InformationAction Continue -MessageData $_ }
$result['AdChecks'] = [ordered]@{}
foreach ($key in 'TeamCreatesGmsaWithSpn', 'DeployDeniedNewGmsa', 'DeployDeniedNewGmsaDefaultContainer', 'DeployDeniedSetSpn', 'OutsiderGroups') { $result['AdChecks'][$key] = $checks[$key] }

# 4. The deploy identity may install on the SQL nodes and run on the run host.
Invoke-LabCommand -ComputerName ($sqlNodes + $runHost) -NoDisplay -ScriptBlock {
    if (-not (Get-LocalGroupMember -Group 'Administrators' | Where-Object -Property Name -EQ 'SQLWIZARD\SQL-Deploy')) {
        Add-LocalGroupMember -Group 'Administrators' -Member 'SQLWIZARD\SQL-Deploy'
    }
}
$result['DeployLocalAdmin'] = $sqlNodes + $runHost

# 5. The step module: publish to the file share feed and save it on the run host.
$moduleSource = Join-Path -Path $PSScriptRoot -ChildPath 'SqlInstallSteps.Lab'
$moduleVersion = (Import-PowerShellDataFile -Path (Join-Path -Path $moduleSource -ChildPath 'SqlInstallSteps.Lab.psd1')).ModuleVersion
Invoke-LabCommand -ComputerName $psuHost -NoDisplay -ScriptBlock { Remove-Item -Path 'C:\Windows\Temp\Lab2Module' -Recurse -Force -ErrorAction SilentlyContinue; $null = New-Item -Path 'C:\Windows\Temp\Lab2Module' -ItemType Directory }
Copy-LabFileItem -Path $moduleSource -ComputerName $psuHost -DestinationFolderPath 'C:\Windows\Temp\Lab2Module'
$published = Invoke-LabCommand -ComputerName $psuHost -PassThru -NoDisplay -ArgumentList $moduleVersion -ScriptBlock {
    param ($Version)
    $package = "C:\Shares\PSRepo\SqlInstallSteps.Lab.$Version.nupkg"
    if (Test-Path -LiteralPath $package) {
        "SqlInstallSteps.Lab $Version is already in the feed."
    }
    else {
        $script = @'
$ErrorActionPreference = 'Stop'
if (-not (Get-PSResourceRepository -Name 'Lab2Publish' -ErrorAction SilentlyContinue)) {
    Register-PSResourceRepository -Name 'Lab2Publish' -Uri 'C:\Shares\PSRepo' -Trusted
}
try {
    Publish-PSResource -Path 'C:\Windows\Temp\Lab2Module\SqlInstallSteps.Lab' -Repository 'Lab2Publish'
}
finally {
    Unregister-PSResourceRepository -Name 'Lab2Publish'
}
'@
        Set-Content -Path 'C:\Windows\Temp\lab2-publish.ps1' -Value $script -Encoding UTF8
        & 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -NonInteractive -File 'C:\Windows\Temp\lab2-publish.ps1' 2>&1 | ForEach-Object -Process { "$_" }
        Remove-Item -Path 'C:\Windows\Temp\lab2-publish.ps1'
        if (Test-Path -LiteralPath $package) { "Published SqlInstallSteps.Lab $Version." } else { throw "Publishing SqlInstallSteps.Lab $Version failed." }
    }
    Remove-Item -Path 'C:\Windows\Temp\Lab2Module' -Recurse -Force
}
$published | ForEach-Object -Process { Write-Information -InformationAction Continue -MessageData $_ }
$saved = Invoke-LabCommand -ComputerName $runHost -PassThru -NoDisplay -ArgumentList $moduleVersion -ScriptBlock {
    param ($Version)
    $script = @"
`$ErrorActionPreference = 'Stop'
if (-not (Get-PSResourceRepository -Name 'SqlWizardLab' -ErrorAction SilentlyContinue)) {
    Register-PSResourceRepository -Name 'SqlWizardLab' -Uri '\\SQLLabPSU1\PSRepo' -Trusted
}
`$target = 'C:\Windows\Temp\Lab2Save'
Remove-Item -Path `$target -Recurse -Force -ErrorAction SilentlyContinue
`$null = New-Item -Path `$target -ItemType Directory
Save-PSResource -Name 'SqlInstallSteps.Lab' -Version '$Version' -Repository 'SqlWizardLab' -Path `$target -TrustRepository
`$manifest = Get-ChildItem -Path `$target -Filter 'step.psd1' -Recurse | Select-Object -First 1
`$step = Import-PowerShellDataFile -Path `$manifest.FullName
`$tokens = `$null; `$errors = `$null
`$ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path -Path `$manifest.DirectoryName -ChildPath "`$(`$step.Name).ps1"), [ref]`$tokens, [ref]`$errors)
`$functions = @(`$ast.FindAll({ param (`$node) `$node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, `$false) | ForEach-Object -Process { `$_.Name })
[pscustomobject]@{
    Step        = `$step.Name
    Idempotent  = `$step.Idempotent
    HasTestSet  = ("Test-SqlStep`$(`$step.Name)" -in `$functions) -and ("Set-SqlStep`$(`$step.Name)" -in `$functions)
    ParseErrors = @(`$errors).Count
} | ConvertTo-Json -Compress
Remove-Item -Path `$target -Recurse -Force
"@
    Set-Content -Path 'C:\Windows\Temp\lab2-save.ps1' -Value $script -Encoding UTF8
    & 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -NonInteractive -File 'C:\Windows\Temp\lab2-save.ps1' 2>&1 | ForEach-Object -Process { "$_" }
    Remove-Item -Path 'C:\Windows\Temp\lab2-save.ps1'
}
$savedJson = @($saved | Where-Object -FilterScript { "$_".StartsWith('{') }) | Select-Object -Last 1
if (-not $savedJson) { throw "Save-PSResource on $runHost failed: $($saved -join ' ')" }
$result['StepModule'] = $savedJson | ConvertFrom-Json

# 6. smtp4dev on the PSU host.
$smtp = Invoke-LabCommand -ComputerName $psuHost -PassThru -NoDisplay -ArgumentList $Smtp4devVersion, $Smtp4devSha256, $WebPort -ScriptBlock {
    param ($Version, $Sha256, $Port)
    $ErrorActionPreference = 'Stop'
    $installPath = 'C:\Program Files\smtp4dev'
    $exe = Join-Path -Path $installPath -ChildPath 'Rnwood.Smtp4dev.exe'
    if (-not (Get-Service -Name 'Smtp4dev' -ErrorAction SilentlyContinue)) {
        $zip = "C:\Windows\Temp\Rnwood.Smtp4dev-win-x64-$Version.zip"
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri "https://github.com/rnwood/smtp4dev/releases/download/$Version/Rnwood.Smtp4dev-win-x64-$Version.zip" -OutFile $zip -UseBasicParsing
        $actual = (Get-FileHash -Path $zip -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne $Sha256) {
            Remove-Item -Path $zip
            throw "The smtp4dev download has the SHA-256 $actual, expected $Sha256."
        }
        Expand-Archive -Path $zip -DestinationPath $installPath -Force
        Remove-Item -Path $zip
        $found = Get-ChildItem -Path $installPath -Filter 'Rnwood.Smtp4dev.exe' -Recurse | Select-Object -First 1
        if (-not $found) { throw 'Rnwood.Smtp4dev.exe is not in the download.' }
        $exe = $found.FullName
        $null = New-Item -Path 'C:\ProgramData\smtp4dev' -ItemType Directory -Force
        $arguments = "--service --urls=http://*:$Port --smtpport=25 --allowremoteconnections+ --hostname=$env:COMPUTERNAME.$((Get-CimInstance -ClassName Win32_ComputerSystem).Domain) --db=C:\ProgramData\smtp4dev\database.db --nousersettings"
        $null = New-Service -Name 'Smtp4dev' -DisplayName 'smtp4dev (lab test mail server)' -BinaryPathName "`"$exe`" $arguments" -StartupType Automatic -Description "Keeps every mail sent to port 25 for inspection; web interface on port $Port. Lab only."
        "Installed smtp4dev $Version as service Smtp4dev."
    }
    foreach ($rule in @(@('smtp4dev SMTP', 25), @('smtp4dev web', $Port))) {
        if (-not (Get-NetFirewallRule -DisplayName $rule[0] -ErrorAction SilentlyContinue)) {
            $null = New-NetFirewallRule -DisplayName $rule[0] -Direction Inbound -Protocol TCP -LocalPort $rule[1] -RemoteAddress LocalSubnet -Action Allow
        }
    }
    $service = Get-Service -Name 'Smtp4dev'
    if ($service.Status -ne 'Running') { Start-Service -Name 'Smtp4dev'; Start-Sleep -Seconds 10 }
    "Service Smtp4dev: $((Get-Service -Name 'Smtp4dev').Status)"
}
if (-not ($smtp | Where-Object -FilterScript { "$_" -like 'Service Smtp4dev: Running' })) { throw 'smtp4dev does not run on SQLLabPSU1; see the errors above.' }
$smtp | ForEach-Object -Process { Write-Information -InformationAction Continue -MessageData $_ }
$subject = "LAB2 test mail $(Get-Date -Format 'yyyyMMddHHmmss')"
Invoke-LabCommand -ComputerName $runHost -NoDisplay -ArgumentList $subject -ScriptBlock {
    param ($Subject)
    $client = [System.Net.Mail.SmtpClient]::new('SQLLabPSU1.sqlwizard.lab', 25)
    try { $client.Send('sqlwizard@sqlwizard.lab', 'owner@sqlwizard.lab', $Subject, 'Sent by Initialize-SqlWizardLab2.ps1 from SQLLabRUN1.') } finally { $client.Dispose() }
}
$arrived = Invoke-LabCommand -ComputerName $psuHost -PassThru -NoDisplay -ArgumentList $subject, $WebPort -ScriptBlock {
    param ($Subject, $Port)
    foreach ($attempt in 1..6) {
        $page = Invoke-RestMethod -Uri "http://localhost:$Port/api/messages" -UseBasicParsing
        $messages = if ($page.PSObject.Properties['results']) { $page.results } else { $page }
        if (@($messages | Where-Object -Property subject -EQ $Subject).Count -gt 0) { return $true }
        Start-Sleep -Seconds 5
    }
    $false
}
$result['TestMailArrived'] = [bool]($arrived | Select-Object -Last 1)
$result['Smtp4dev'] = "smtp://SQLLabPSU1.sqlwizard.lab:25, web http://SQLLabPSU1.sqlwizard.lab:$WebPort"
$result['Accounts'] = foreach ($name in $accounts.Keys) { [ordered]@{ Account = "$netBios\$name"; Purpose = $accounts[$name]; VaultSecret = "SqlWizardLab-$name" } }

$resultPath = Join-Path -Path $PSScriptRoot -ChildPath 'results\lab2'
$null = New-Item -Path $resultPath -ItemType Directory -Force
$result | ConvertTo-Json -Depth 5 | Set-Content -Path (Join-Path -Path $resultPath -ChildPath 'Lab2Result.json') -Encoding utf8NoBOM
$result | ConvertTo-Json -Depth 5
