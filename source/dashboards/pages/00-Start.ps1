New-UDPage -Name 'Start' -Url '/' -Content {
    $authorCustomers = @(Get-SqlWizardAppCustomer | Where-Object -FilterScript { $_.Permission -eq 'Author' })

    New-UDCard -Content {
        New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'flex-start' -Children {
            New-UDStack -Direction 'column' -Spacing 0 -Children {
                New-UDTypography -Text 'Install definitions' -Variant 'h5'
                New-UDTypography -Text 'Saved wizard runs. Every save creates a new version; nothing is overwritten.' -Variant 'body2' -Sx @{ color = 'text.secondary' }
            }
            New-UDStack -Direction 'row' -Spacing 2 -Children {
                # Cloning arrives with a later WP6 slice; the button shows where it will be.
                New-UDButton -Text 'Clone selected' -Variant 'outlined' -Disabled
                New-UDButton -Text '+ New definition' -Variant 'contained' -Disabled:($authorCustomers.Count -eq 0) -OnClick {
                    Show-UDModal -Header { New-UDTypography -Text 'New install definition' -Variant 'h6' } -Content {
                        New-UDSelect -Id 'newDefinitionCustomer' -Label 'Customer' -FullWidth -DefaultValue $(if ($authorCustomers.Count -eq 1) { $authorCustomers[0].Id }) -Option {
                            foreach ($customer in $authorCustomers) {
                                New-UDSelectOption -Name $customer.Name -Value $customer.Id
                            }
                        }
                        New-UDTextbox -Id 'newDefinitionName' -Label 'Definition name' -HelperText 'Letters, digits, and hyphens, for example SQL-DEV-01' -FullWidth
                        New-UDTextbox -Id 'newDefinitionOwner' -Label 'Owner (optional)' -HelperText 'Person or team responsible; defaults to you' -FullWidth
                    } -Footer {
                        New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                        New-UDButton -Text 'Create and open the wizard' -Variant 'contained' -OnClick {
                            $customerId = (Get-UDElement -Id 'newDefinitionCustomer').value
                            if ([string]::IsNullOrWhiteSpace($customerId)) {
                                Show-UDToast -Message 'Choose a customer.'
                                return
                            }
                            try {
                                $definition = New-SqlWizardAppDefinition -CustomerId $customerId -Name ([string](Get-UDElement -Id 'newDefinitionName').value).Trim() -Owner (Get-UDElement -Id 'newDefinitionOwner').value -Confirm:$false
                                Hide-UDModal
                                Invoke-UDRedirect -Url "/wizard/$($definition.Id)"
                            }
                            catch {
                                Show-UDToast -Message "The definition was not created: $($_.Exception.Message)" -Duration 10000
                            }
                        }
                    }
                }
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
                        Id          = $_.Id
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
                $hint = if ($authorCustomers.Count -gt 0) { ' Use + New definition to start the wizard.' } else { '' }
                New-UDAlert -Severity 'info' -Text "No install definitions yet for $(@($customers.Name) -join ', ').$hint"
                return
            }

            New-UDTable -Data $definitions -ShowSearch -ShowSort -ShowFilter -Dense -RemoveCard -Columns @(
                New-UDTableColumn -Property 'Name' -Title 'Name' -ShowSort -IncludeInSearch -DefaultSortColumn -OnRender {
                    $definitionId = $EventData.Id
                    New-UDLink -Text $EventData.Name -OnClick { Invoke-UDRedirect -Url "/wizard/$definitionId" }
                }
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