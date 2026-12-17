function Save-SqlWizardToolArchive {
    <#
    .SYNOPSIS
        Checks an archive of an optional tool and stores it in the tool archive folder.

    .DESCRIPTION
        The archive must be a zip file with exactly one top folder whose name
        dbatools accepts for the tool (see Get-SqlWizardToolCatalog), as the
        GitHub download of a branch or a release has. The file is copied next
        to its target first and then moved over it, so a failed copy never
        leaves a broken archive. The source file is left in place.

    .PARAMETER Name
        Name of the tool, for example WhoIsActive.

    .PARAMETER SourcePath
        Zip file to store, for example the temporary file of an upload.

    .PARAMETER Path
        Folder of the archives. Defaults to the setting
        SqlInstallWizard.ToolArchive.Path.

    .EXAMPLE
        Save-SqlWizardToolArchive -Name WhoIsActive -SourcePath C:\Temp\sp_whoisactive-master.zip

        Stores the archive as WhoIsActive.zip and returns its entry.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [ValidateSet('MaintenanceSolution', 'WhoIsActive', 'FirstResponderKit')]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]
        $SourcePath,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $Path = (Get-PSFConfigValue -FullName 'SqlInstallWizard.ToolArchive.Path')
    )

    $tool = Get-SqlWizardToolCatalog -Name $Name
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    try {
        $zip = [System.IO.Compression.ZipFile]::OpenRead($SourcePath)
    }
    catch {
        throw [System.ArgumentException]::new("The file for $($tool.Label) is not a zip archive.")
    }
    try {
        $topNames = @($zip.Entries | ForEach-Object -Process { ($_.FullName -split '[/\\]')[0] } | Where-Object -FilterScript { $_ } | Sort-Object -Unique)
    }
    finally {
        $zip.Dispose()
    }

    $accepted = @($tool.FolderPattern | Where-Object -FilterScript { $topNames.Count -eq 1 -and $topNames[0] -like $_ })
    if ($accepted.Count -eq 0) {
        $found = if ($topNames.Count -eq 0) { 'nothing' } else { $topNames -join ', ' }
        throw [System.ArgumentException]::new("The archive for $($tool.Label) must hold one folder named $($tool.FolderPattern -join ' or '), as the GitHub download has; it holds $found.")
    }

    if (-not $PSCmdlet.ShouldProcess("$($tool.Label) archive in $Path", 'Store')) {
        return
    }

    $null = New-Item -Path $Path -ItemType Directory -Force
    $target = Join-Path -Path $Path -ChildPath "$Name.zip"
    $temporary = "$target.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        Copy-Item -LiteralPath $SourcePath -Destination $temporary
        Move-Item -LiteralPath $temporary -Destination $target -Force
    }
    finally {
        Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
    }
    Get-SqlWizardToolArchive -Name $Name -Path $Path
}
