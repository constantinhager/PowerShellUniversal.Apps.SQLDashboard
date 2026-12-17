function Get-SqlWizardToolCatalog {
    <#
    .SYNOPSIS
        Lists the optional tools of step 8 with their GitHub source.

    .DESCRIPTION
        Returns one entry per tool that step 8 offers: its name in the
        definition, its label, its GitHub repository and branch, the archive
        of that branch the Tool archives page downloads, and the names the
        single top folder of an archive may have. dbatools
        (Save-DbaCommunitySoftware) accepts an archive with -LocalFile only
        when its top folder has one of these names.

    .PARAMETER Name
        Name of one tool, for example WhoIsActive. Without it, every tool is
        returned.

    .EXAMPLE
        Get-SqlWizardToolCatalog -Name WhoIsActive

        Returns the entry of sp_WhoIsActive.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [ValidateSet('MaintenanceSolution', 'WhoIsActive', 'FirstResponderKit')]
        [string]
        $Name
    )

    $catalog = @(
        [pscustomobject]@{
            PSTypeName    = 'SqlWizard.ToolCatalogEntry'
            Name          = 'MaintenanceSolution'
            Label         = 'Ola Hallengren maintenance solution'
            Repository    = 'olahallengren/sql-server-maintenance-solution'
            Branch        = 'main'
            SourceUrl     = 'https://github.com/olahallengren/sql-server-maintenance-solution/archive/refs/heads/main.zip'
            FolderPattern = @('sql-server-maintenance-solution-main')
        }
        [pscustomobject]@{
            PSTypeName    = 'SqlWizard.ToolCatalogEntry'
            Name          = 'WhoIsActive'
            Label         = 'sp_WhoIsActive'
            Repository    = 'amachanic/sp_whoisactive'
            Branch        = 'master'
            SourceUrl     = 'https://github.com/amachanic/sp_whoisactive/archive/refs/heads/master.zip'
            FolderPattern = @('*sp_whoisactive-*', 'WhoIsActive')
        }
        [pscustomobject]@{
            PSTypeName    = 'SqlWizard.ToolCatalogEntry'
            Name          = 'FirstResponderKit'
            Label         = 'First Responder Kit'
            Repository    = 'BrentOzarULTD/SQL-Server-First-Responder-Kit'
            Branch        = 'main'
            SourceUrl     = 'https://github.com/BrentOzarULTD/SQL-Server-First-Responder-Kit/archive/refs/heads/main.zip'
            FolderPattern = @('SQL-Server-First-Responder-Kit-main', 'SQL-Server-First-Responder-Kit-20*')
        }
    )
    $catalog | Where-Object -FilterScript { -not $Name -or $_.Name -ceq $Name }
}
