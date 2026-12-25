@{
    # Modules the app imports itself in prefix.ps1 instead of through RequiredModules; prefix.ps1 explains why.
    # MinimumVersion: the PSU host uses its newest installed version, at least this tested one.
    PSFramework      = @{ MinimumVersion = '1.15.479' }
    # Imported only when the step library validates a step module (Test-SqlWizardStepModule), never at app start.
    PSScriptAnalyzer = @{ MinimumVersion = '1.24.0' }
}
