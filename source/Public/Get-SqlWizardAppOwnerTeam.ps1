function Get-SqlWizardAppOwnerTeam {
    <#
    .SYNOPSIS
        Returns the owner teams of a customer, for the profiles page.

    .DESCRIPTION
        Called from Customer > Profiles; the user comes from the app's $User
        and $Roles, never from a parameter. Returns the rows of the card Owner
        teams (phase 2 plan P42): first SQL, which is always there (Fixed),
        then the customer's teams with the profiles that set an execution
        mode for them, then the teams a built-in or enabled custom step names
        that the customer has not added (Added false), so the Admin sees what
        to add. Each row names the built-in and custom steps of its team, and
        an added team its identity group, PSU role, and the number of its
        open requests (plan P49). Any
        role of the customer may read them; a customer the caller has no role
        for returns nothing.

    .PARAMETER CustomerId
        ID of the customer whose teams are listed.

    .EXAMPLE
        Get-SqlWizardAppOwnerTeam -CustomerId $customer.Id

        Returns SQL, the customer's owner teams, and the teams its steps name.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter(Mandatory)]
        [string]
        $CustomerId
    )

    $context = Get-SqlWizardCallerContext -SessionState $PSCmdlet.SessionState
    $customer = Get-SqlWizardCustomer -Context $context | Where-Object -Property Id -EQ $CustomerId | Select-Object -First 1
    if (-not $customer) {
        return
    }
    $teams = @(Get-SqlWizardOwnerTeam -Context $context -CustomerId $CustomerId)

    # Steps by team: the built-in ones of the package template and the custom ones the customer has enabled.
    $builtIn = @{}
    $builtInPath = Join-Path -Path $MyInvocation.MyCommand.Module.ModuleBase -ChildPath 'PackageTemplate\Steps'
    foreach ($manifestFile in @(Get-ChildItem -LiteralPath $builtInPath -Filter 'step.psd1' -Recurse -File -ErrorAction SilentlyContinue)) {
        $manifest = Import-PowerShellDataFile -LiteralPath $manifestFile.FullName
        $team = if ($manifest['OwnerTeam']) { [string]$manifest['OwnerTeam'] } else { 'SQL' }
        $builtIn[$team] = @($builtIn[$team]) + [string]$manifest['Name'] | Where-Object -FilterScript { $_ }
    }
    $custom = @{}
    foreach ($module in @(Get-SqlWizardStepLibrary -Context $context -CustomerId $CustomerId)) {
        foreach ($step in @($module.Steps | Where-Object -FilterScript { $_.State -in 'Enabled', 'Deprecated' })) {
            $team = if ($step.OwnerTeam) { [string]$step.OwnerTeam } else { 'SQL' }
            if ([string]$step.Name -notin @($custom[$team])) {
                $custom[$team] = @($custom[$team]) + [string]$step.Name | Where-Object -FilterScript { $_ }
            }
        }
    }
    $newRow = {
        param ($Name, $Id, $Fixed, $Added, $ProfileModes, $Team)
        [pscustomobject]@{
            PSTypeName    = 'SqlWizard.OwnerTeamRow'
            Id            = $Id
            Name          = $Name
            Fixed         = $Fixed
            Added         = $Added
            BuiltInSteps  = [string[]]@($builtIn[$Name] | Sort-Object)
            CustomSteps   = [string[]]@($custom[$Name] | Sort-Object)
            ProfileModes  = @($ProfileModes)
            IdentityGroup = if ($Team) { [string]$Team.IdentityGroup } else { '' }
            RoleName      = if ($Team) { [string]$Team.RoleName } else { '' }
            OpenRequests  = if ($Team) { [int]$Team.OpenRequests } else { 0 }
        }
    }

    & $newRow 'SQL' $null $true $true @() $null
    foreach ($team in $teams) {
        & $newRow $team.Name $team.Id $false $true $team.ProfileModes $team
    }
    $named = @(@($builtIn.Keys) + @($custom.Keys) | Where-Object -FilterScript { $_ -ne 'SQL' -and $_ -notin @($teams.Name) } | Sort-Object -Unique)
    foreach ($teamName in $named) {
        & $newRow $teamName $null $false $false @() $null
    }
}
