function Get-SqlWizardStepManifestRule {
    <#
    .SYNOPSIS
        Returns the values a step manifest may use.

    .DESCRIPTION
        Lists the phases, scopes, topologies, execution modes, and parameter
        types that a step.psd1 may name, the pattern of step and module
        names, and the names of the built-in steps of the package, which a
        custom step may name in DependsOn. Test-SqlWizardStepModule checks
        every manifest against these values.

    .EXAMPLE
        (Get-SqlWizardStepManifestRule).Phases

        Returns PreInstall, Cluster, Install, HighAvailability, PostInstall, and Validate.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param ()

    $builtInPath = Join-Path -Path $MyInvocation.MyCommand.Module.ModuleBase -ChildPath 'PackageTemplate\Steps'
    [pscustomobject]@{
        PSTypeName        = 'SqlWizard.StepManifestRule'
        ModuleNamePattern = '^SqlInstallSteps\.[A-Za-z][A-Za-z0-9]{0,62}$'
        StepNamePattern   = '^[A-Za-z][A-Za-z0-9]{0,63}$'
        VersionPattern    = '^\d{1,9}\.\d{1,9}\.\d{1,9}$'
        Phases            = [string[]]@('PreInstall', 'Cluster', 'Install', 'HighAvailability', 'PostInstall', 'Validate')
        Scopes            = [string[]]@('EveryNode', 'FirstNode', 'Cluster')
        Topologies        = [string[]]@('Standalone', 'FCI', 'AG', 'AGOnFCI')
        ExecutionModes    = [string[]]@('Execute', 'Verify', 'Handoff')
        ParameterTypes    = [string[]]@('string', 'string[]', 'int', 'bool')
        RequiredFields    = [string[]]@('Name', 'Version', 'Owner', 'OwnerTeam', 'Description', 'Phase', 'Order', 'Scope', 'Topologies', 'RequiresReboot', 'Idempotent', 'ExecutionModes')
        BuiltInSteps      = [string[]]@(Get-ChildItem -LiteralPath $builtInPath -Directory -ErrorAction SilentlyContinue | ForEach-Object -Process { $_.Name } | Sort-Object)
    }
}
