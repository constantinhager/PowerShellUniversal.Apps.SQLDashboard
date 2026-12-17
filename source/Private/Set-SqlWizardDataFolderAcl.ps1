function Set-SqlWizardDataFolderAcl {
    <#
    .SYNOPSIS
        Restricts the wizard's data folders to the PSU service account and administrators.

    .DESCRIPTION
        Creates each folder when it is missing and gives it an ACL without
        inherited entries: full control for the account the process runs as,
        for BUILTIN\Administrators, and for NT AUTHORITY\SYSTEM, inherited by
        all files and subfolders. New-UDSQLDashboardApp calls it when PSU
        starts the app, so the process account is the PSU service account; an
        administrator who runs a wizard command by hand does not change the
        ACL. A folder whose ACL already matches is left alone. Does nothing on
        an operating system other than Windows.

    .PARAMETER Path
        Folders to restrict, such as the database, package, backup, and log
        folders. Duplicates are handled once.

    .EXAMPLE
        Set-SqlWizardDataFolderAcl -Path 'C:\ProgramData\SqlInstallWizard'

        Restricts the data folder to the process account, administrators, and SYSTEM.

    .OUTPUTS
        System.Management.Automation.PSCustomObject

        One object per folder with its path and whether this call changed the ACL.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string[]]
        $Path
    )

    if (-not $IsWindows) {
        return
    }

    $processAccount = [System.Security.Principal.WindowsIdentity]::GetCurrent().User
    $allowed = @(
        $processAccount
        [System.Security.Principal.SecurityIdentifier]::new([System.Security.Principal.WellKnownSidType]::BuiltinAdministratorsSid, $null)
        [System.Security.Principal.SecurityIdentifier]::new([System.Security.Principal.WellKnownSidType]::LocalSystemSid, $null)
    ) | Sort-Object -Property Value -Unique
    $inheritance = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'

    foreach ($folder in ($Path | ForEach-Object -Process { [System.IO.Path]::GetFullPath($_).TrimEnd('\') } | Sort-Object -Unique)) {
        if (-not (Test-Path -LiteralPath $folder) -and $PSCmdlet.ShouldProcess($folder, 'Create folder')) {
            $null = New-Item -Path $folder -ItemType Directory -Force
        }
        if (-not (Test-Path -LiteralPath $folder)) {
            continue
        }

        $directory = [System.IO.DirectoryInfo]::new($folder)
        $acl = [System.IO.FileSystemAclExtensions]::GetAccessControl($directory)
        $rules = @($acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]))
        $aclMatches = $acl.AreAccessRulesProtected -and
            $rules.Count -eq $allowed.Count -and
            -not ($rules | Where-Object -FilterScript {
                    $_.IsInherited -or
                    $_.AccessControlType -ne 'Allow' -or
                    $_.FileSystemRights -ne [System.Security.AccessControl.FileSystemRights]::FullControl -or
                    $_.InheritanceFlags -ne $inheritance -or
                    $_.IdentityReference.Value -notin $allowed.Value
                })

        $changed = $false
        if (-not $aclMatches -and $PSCmdlet.ShouldProcess($folder, 'Restrict the ACL to the PSU service account, administrators, and SYSTEM')) {
            $newAcl = [System.Security.AccessControl.DirectorySecurity]::new()
            $newAcl.SetAccessRuleProtection($true, $false)
            foreach ($identity in $allowed) {
                $newAcl.AddAccessRule([System.Security.AccessControl.FileSystemAccessRule]::new($identity, [System.Security.AccessControl.FileSystemRights]::FullControl, $inheritance, [System.Security.AccessControl.PropagationFlags]::None, [System.Security.AccessControl.AccessControlType]::Allow))
            }
            [System.IO.FileSystemAclExtensions]::SetAccessControl($directory, $newAcl)
            $changed = $true
            Write-PSFMessage -Level Verbose -Message "Restricted the ACL of $folder to $($processAccount.Value), administrators, and SYSTEM." -Tag 'DataFolder', 'Audit' -Data @{ Path = $folder; ProcessAccount = $processAccount.Value }
        }

        [pscustomobject]@{
            Path    = $folder
            Changed = $changed
        }
    }
}
