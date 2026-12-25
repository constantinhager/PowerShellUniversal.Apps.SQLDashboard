@{
    ModuleVersion     = '1.0.0'
    GUID              = '5b0e8f3c-6a2d-4c1e-9f47-2d8a3c6e1b90'
    Author            = 'SQL Install Wizard lab'
    CompanyName       = 'SQL Install Wizard lab'
    Copyright         = '(c) SQL Install Wizard lab. MIT License.'
    Description       = 'Sample step module of the SQL Install Wizard lab: one custom step, AvExclusion, that excludes the SQL Server folders from Microsoft Defender Antivirus scans.'
    PowerShellVersion = '7.4'
    FunctionsToExport = @()
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
    FileList          = @(
        'Steps\AvExclusion\step.psd1'
        'Steps\AvExclusion\AvExclusion.ps1'
        'Steps\AvExclusion\README.md'
    )
    PrivateData       = @{
        PSData = @{
            Tags       = @('SqlInstallSteps', 'SqlInstallWizard')
            LicenseUri = 'https://opensource.org/license/mit'
        }
    }
}
