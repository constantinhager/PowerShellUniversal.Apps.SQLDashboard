function Initialize-SqlWizardStepLibrary {
    <#
    .SYNOPSIS
        Imports the sample step module that ships with the app.

    .DESCRIPTION
        Makes sure the step library holds the sample module (spec Q7, plan
        P37): registers the built-in source of Data\SampleSteps once and
        imports every sample version that is not imported yet, like an
        Administrator would. The sample is enabled for no customer. A second
        run changes nothing. The app calls it on start, after the database
        update.

    .PARAMETER DatabasePath
        Full path of the SQLite database. Defaults to the setting
        SqlInstallWizard.Database.Path.

    .PARAMETER CachePath
        Folder of the step cache. Defaults to the setting
        SqlInstallWizard.Step.CachePath.

    .EXAMPLE
        Initialize-SqlWizardStepLibrary

        Imports SqlInstallSteps.Sample 1.0.0 on the first start.

    .OUTPUTS
        System.Management.Automation.PSCustomObject
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param (
        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $DatabasePath = (Get-PSFConfigValue -FullName 'SqlInstallWizard.Database.Path'),

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]
        $CachePath = (Get-PSFConfigValue -FullName 'SqlInstallWizard.Step.CachePath')
    )

    $context = New-SqlWizardDataContext -UserName 'SqlInstallWizard' -Role 'Administrator' -DatabasePath $DatabasePath
    $source = Get-SqlWizardStepSource -Context $context | Where-Object -Property Kind -EQ 'BuiltIn' | Select-Object -First 1
    if (-not $source) {
        if (-not $PSCmdlet.ShouldProcess('Sample steps', 'Register the built-in step source')) {
            return
        }
        $connection = Open-SqlWizardConnection -DatabasePath $DatabasePath
        try {
            $null = Invoke-SqlWizardQuery -Connection $connection -As NonQuery -CommandText "INSERT INTO StepSource (Id, Name, Kind, Location, CreatedAt, CreatedBy) VALUES (`$Id, 'Sample steps', 'BuiltIn', 'Data\SampleSteps', `$CreatedAt, 'SqlInstallWizard');" -Parameter @{
                Id        = [guid]::NewGuid().ToString()
                CreatedAt = [datetime]::UtcNow.ToString('o')
            }
        }
        finally {
            $connection.Dispose()
        }
        $source = Get-SqlWizardStepSource -Context $context | Where-Object -Property Kind -EQ 'BuiltIn' | Select-Object -First 1
    }
    foreach ($offer in @(Find-SqlWizardStepModule -Context $context -SourceId $source.Id | Where-Object -FilterScript { -not $_.IsImported })) {
        if ($PSCmdlet.ShouldProcess("$($offer.ModuleName) $($offer.Version)", 'Import the sample step module')) {
            $result = Import-SqlWizardStepModule -Context $context -SourceId $source.Id -ModuleName $offer.ModuleName -Version $offer.Version -CachePath $CachePath -Confirm:$false
            if ($result.Status -ne 'Imported') {
                Write-PSFMessage -Level Warning -Message "The sample step module $($offer.ModuleName) $($offer.Version) was not imported: $($result.Reasons -join ' ')" -Tag 'StepLibrary'
            }
            $result
        }
    }
}
