New-UDPage -Name 'Start' -Url '/' -Content {
    New-UDCard -Content {
        New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'flex-start' -Children {
            New-UDStack -Direction 'column' -Spacing 0 -Children {
                New-UDTypography -Text 'Install definitions' -Variant 'h5'
                New-UDTypography -Text 'Saved wizard runs. Every save creates a new version; nothing is overwritten.' -Variant 'body2' -Sx @{ color = 'text.secondary' }
            }
            # Cloning and the wizard arrive with the next WP6 slice; the buttons show where they will be.
            New-UDStack -Direction 'row' -Spacing 2 -Children {
                New-UDButton -Text 'Clone selected' -Variant 'outlined' -Disabled
                New-UDButton -Text '+ New definition' -Variant 'contained' -Disabled
            }
        }

        New-UDDynamic -Id 'definitionTable' -Content {
            $customers = @(Get-SqlWizardAppCustomer)
            if ($customers.Count -eq 0) {
                New-UDAlert -Severity 'info' -Text 'You have no customer role yet, so there is nothing to show. Ask an administrator to add you to the Reader or Author group of your customer.'
                return
            }

            $definitions = @(Get-SqlWizardAppDefinition | ForEach-Object -Process {
                    [pscustomobject]@{
                        Name        = $_.Name
                        Customer    = $_.CustomerName
                        Topology    = if ($_.Topology) { $_.Topology } else { '-' }
                        Environment = if ($_.EnvironmentName) { $_.EnvironmentName } else { '-' }
                        Version     = if ($_.LatestVersion -gt 0) { "v$($_.LatestVersion)" } else { '-' }
                        Status      = $_.Status
                        LastPackage = if ($_.LastPackageAt) { '{0}  v{1}' -f ([datetime]::Parse($_.LastPackageAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind)).ToUniversalTime().ToString('yyyy-MM-dd'), $_.LastPackageVersion } else { '-' }
                    }
                })

            if ($definitions.Count -eq 0) {
                New-UDAlert -Severity 'info' -Text "No install definitions yet for $(@($customers.Name) -join ', ')."
                return
            }

            New-UDTable -Data $definitions -ShowSearch -ShowSort -ShowFilter -Dense -RemoveCard -Columns @(
                New-UDTableColumn -Property 'Name' -Title 'Name' -ShowSort -IncludeInSearch -DefaultSortColumn
                if (@($customers).Count -gt 1) {
                    New-UDTableColumn -Property 'Customer' -Title 'Customer' -ShowSort -ShowFilter -FilterType 'select'
                }
                New-UDTableColumn -Property 'Topology' -Title 'Topology' -ShowFilter -FilterType 'select'
                New-UDTableColumn -Property 'Environment' -Title 'Environment' -ShowFilter -FilterType 'select'
                New-UDTableColumn -Property 'Version' -Title 'Version'
                New-UDTableColumn -Property 'Status' -Title 'Status' -OnRender {
                    New-UDChip -Label $EventData.Status -Size 'small' -Color (@{ Draft = 'info'; Saved = 'default'; Generated = 'success' })[$EventData.Status]
                }
                New-UDTableColumn -Property 'LastPackage' -Title 'Last package'
            )
        }
    }
}
