function Get-SqlWizardToolArchive {
    <#
    .SYNOPSIS
        Lists the archives of the optional tools in the tool archive folder.

    .DESCRIPTION
        Returns one entry per tool of the catalog, also for a tool without an
        archive (Present is then false). An archive is <Path>\<Name>.zip;
        packages of definitions that choose the tool carry it as
        Tools/<Name>.zip. Commit is the commit id that GitHub stores as the
        comment of a branch archive; an archive packed another way has none.

    .PARAMETER Name
        Name of one tool, for example WhoIsActive. Without it, every tool is
        returned.

    .PARAMETER Path
        Folder of the archives. Defaults to the setting
        SqlInstallWizard.ToolArchive.Path.

    .EXAMPLE
        Get-SqlWizardToolArchive | Where-Object -Property Present -EQ $false

        Lists the tools that have no archive yet.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [ValidateSet('MaintenanceSolution', 'WhoIsActive', 'FirstResponderKit')]
        [string]
        $Name,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $Path = (Get-PSFConfigValue -FullName 'SqlInstallWizard.ToolArchive.Path')
    )

    $catalogParameters = @{}
    if ($Name) {
        $catalogParameters['Name'] = $Name
    }
    foreach ($tool in Get-SqlWizardToolCatalog @catalogParameters) {
        $filePath = Join-Path -Path $Path -ChildPath "$($tool.Name).zip"
        $file = Get-Item -LiteralPath $filePath -ErrorAction SilentlyContinue
        $commit = $null
        if ($file) {
            $comment = Get-SqlWizardZipComment -Path $filePath
            if ($comment -match '^[0-9a-f]{40}$') {
                $commit = $comment
            }
        }
        [pscustomobject]@{
            PSTypeName = 'SqlWizard.ToolArchive'
            Name       = $tool.Name
            Label      = $tool.Label
            SourceUrl  = $tool.SourceUrl
            FilePath   = $filePath
            Present    = $null -ne $file
            SizeKB     = if ($file) { [math]::Ceiling($file.Length / 1KB) } else { $null }
            Updated    = if ($file) { $file.LastWriteTime } else { $null }
            Sha256     = if ($file) { (Get-FileHash -LiteralPath $filePath -Algorithm SHA256).Hash } else { $null }
            Commit     = $commit
            Repository = $tool.Repository
        }
    }
}
