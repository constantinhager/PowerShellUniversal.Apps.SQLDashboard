@{
    RootModule           = 'SqlInstall.psm1'
    ModuleVersion        = '1.0.0'
    GUID                 = '5c2f7d0e-9a41-4f6b-8e3d-2b7c61a4f0d9'
    Author               = 'SQL Install Wizard'
    CompanyName          = 'SQL Install Wizard'
    Copyright            = '(c) SQL Install Wizard contributors.'
    Description          = 'Orchestrator of a generated SQL Server install package: runs the package steps on every node over WinRM.'
    PowerShellVersion    = '7.4'
    CompatiblePSEditions = @('Core')
    # Must match the PSFramework MinimumVersion in RequiredModules.psd1 of the package.
    RequiredModules      = @(@{ ModuleName = 'PSFramework'; ModuleVersion = '1.15.479'; GUID = '8028b914-132b-431f-baa9-94a6952f21ff' })
    FunctionsToExport    = @(
        'Find-SqlInstallLogSecret'
        'Get-SqlInstallContentHash'
        'Get-SqlInstallStep'
        'Import-SqlInstallPackage'
        'Import-SqlInstallRequiredModule'
        'Invoke-SqlInstall'
        'Invoke-SqlInstallNode'
        'Resolve-SqlInstallSecret'
    )
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()
}
