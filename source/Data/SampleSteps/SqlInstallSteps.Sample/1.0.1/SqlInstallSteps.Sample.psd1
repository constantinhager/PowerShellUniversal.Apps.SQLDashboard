@{
    ModuleVersion     = '1.0.1'
    GUID              = '9d3c51e2-7f4a-4b8e-a0c6-2e5f8b1d7a34'
    Author            = 'SQL Install Wizard'
    CompanyName       = 'SQL Install Wizard'
    Copyright         = '(c) SQL Install Wizard. MIT License.'
    Description       = 'Sample step module of the SQL Install Wizard: one harmless step, MarkerFile, and the template for a team''s own step module.'
    PowerShellVersion = '7.4'
    FunctionsToExport = @()
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
    FileList          = @(
        'Steps\MarkerFile\step.psd1'
        'Steps\MarkerFile\MarkerFile.ps1'
        'Steps\MarkerFile\README.md'
    )
    PrivateData       = @{
        PSData = @{
            Tags = @('SqlInstallSteps', 'SqlInstallWizard')
        }
    }
}
