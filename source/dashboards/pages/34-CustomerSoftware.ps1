# Customer > Software (phase 2 plan WP17, P26, P31, P57; mockup 9-4).
# Shown to the Admin role of a customer that manages its software; Administration > Software shows the same form for the customers the MSP manages.
New-UDPage -Name 'Customer software' -Url '/customer-software' -Content {
    $customers = @(Get-SqlWizardAppCustomerSoftware -SkipArchives | Where-Object -FilterScript { $_.ManagedBy -eq 'Customer' -and $_.CanEdit -and $_.Status -eq 'Active' })
    if ($customers.Count -eq 0) {
        New-UDAlert -Severity 'info' -Text 'No customer of yours manages its own software. The MSP sets the SSMS version, the layout share, and the tool archives on Administration > Software; an Administrator hands them to a customer on Administration > Customers.'
        return
    }
    if (-not $Session:SqlWizardSoftwareCustomerId -or $Session:SqlWizardSoftwareCustomerId -notin $customers.CustomerId) {
        $Session:SqlWizardSoftwareCustomerId = $customers[0].CustomerId
    }

    New-UDCard -Content {
        if ($customers.Count -gt 1) {
            New-UDElement -Tag 'div' -Attributes @{ style = @{ marginBottom = '16px'; maxWidth = '320px' } } -Content {
                New-UDSelect -Id 'softwareCustomer' -Sx @{ '& .MuiSelect-select' = @{ paddingLeft = '14px'; paddingTop = '10px'; paddingBottom = '10px' } } -Label 'Customer' -Variant 'outlined' -FullWidth -DefaultValue $Session:SqlWizardSoftwareCustomerId -Option {
                    foreach ($choice in $customers) {
                        New-UDSelectOption -Name $choice.CustomerName -Value $choice.CustomerId
                    }
                } -OnChange {
                    $Session:SqlWizardSoftwareCustomerId = $EventData
                    Sync-UDElement -Id 'customerSoftwareView'
                }
            }
        }
        New-UDDynamic -Id 'customerSoftwareView' -Content {
            $software = Get-SqlWizardAppCustomerSoftware -CustomerId $Session:SqlWizardSoftwareCustomerId -CheckGitHub
            if (-not $software) {
                New-UDAlert -Severity 'error' -Text 'This customer does not exist, is deactivated, or you have no role for it.'
                return
            }
            New-UDTypography -Text "Software of $($software.CustomerName)" -Variant 'h5'
            New-UDTypography -Text "$($software.CustomerName) manages its software: the SSMS version its packages require, the share that holds its SSMS layout, and the community tool archives its packages carry. Changes apply to packages generated from now on; packages generated earlier keep their values." -Variant 'body2' -GutterBottom -Sx @{ color = 'text.secondary' }
            $latest = (Get-SqlWizardAppSsmsVersion -CheckMicrosoft).LatestVersion
            Show-SqlWizardAppCustomerSoftware -Software $software -LatestSsms $latest -RefreshId 'customerSoftwareView'
        }
    }
}
