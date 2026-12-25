New-UDPage -Name 'Start' -Url '/' -Content {
    $authorCustomers = @(Get-SqlWizardAppCustomer | Where-Object -FilterScript { $_.Permission -eq 'Author' })

    New-UDCard -Content {
        New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'flex-start' -Children {
            New-UDStack -Direction 'column' -Spacing 0 -Children {
                New-UDTypography -Text 'Install definitions' -Variant 'h5'
                New-UDTypography -Text 'Saved wizard runs per customer. Choose a customer to see its definitions.' -Variant 'body2' -Sx @{ color = 'text.secondary' }
            }
            New-UDButton -Text '+ New definition' -Variant 'contained' -Disabled:($authorCustomers.Count -eq 0) -OnClick {
                Show-UDModal -Header { New-UDTypography -Text 'New install definition' -Variant 'h6' } -Content {
                    New-UDSelect -Id 'newDefinitionCustomer' -Sx @{ '& .MuiSelect-select' = @{ paddingLeft = '14px'; paddingTop = '10px'; paddingBottom = '10px' } } -Label 'Customer' -Variant 'outlined' -FullWidth -DefaultValue $(if ($authorCustomers.Count -eq 1) { $authorCustomers[0].Id }) -Option {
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

        $customers = @(Get-SqlWizardAppCustomer)
        if ($customers.Count -eq 0) {
            # Windows group SIDs arrive as roles too; only the named PSU roles help the reader.
            $roleList = @($Roles | Where-Object -FilterScript { -not [string]::IsNullOrWhiteSpace($_) -and $_ -notmatch '^S-1-\d+(-\d+)+$' }) -join ', '
            if (-not $roleList) { $roleList = 'none' }
            New-UDAlert -Severity 'info' -Text "You have no customer role yet, so there is nothing to show. Ask an administrator to add you to the Reader or Author group of your customer. Your PSU roles: $roleList."
            return
        }
        $allDefinitions = @(Get-SqlWizardAppDefinition)

        # One card per customer with its definition count; a click opens the customer's definition page.
        New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'grid'; gridTemplateColumns = 'repeat(auto-fill, minmax(260px, 1fr))'; gap = '16px'; marginTop = '16px' } } -Content {
            foreach ($customer in $customers) {
                $cardCustomerId = $customer.Id
                $customerDefinitions = @($allDefinitions | Where-Object -FilterScript { $_.CustomerId -eq $cardCustomerId })
                $statusCounts = @($customerDefinitions | Group-Object -Property Status | Sort-Object -Property Name | ForEach-Object -Process { "$($_.Count) $($_.Name.ToLowerInvariant())" })
                New-UDCard -Id "customerCard-$cardCustomerId" -Style @{ cursor = 'pointer'; height = '100%'; border = '1px solid #e5e7eb' } -OnClick {
                    Invoke-UDRedirect -Url "/definitions/$cardCustomerId"
                } -Content {
                    New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'center' -Children {
                        New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                            New-UDIcon -Icon 'Building' -Style @{ color = '#1f3a5f' }
                            New-UDTypography -Text $customer.Name -Variant 'subtitle1' -Style @{ fontWeight = '600' }
                        }
                        New-UDChip -Label $customer.Permission -Size 'small' -Variant 'outlined'
                    }
                    New-UDTypography -Text ([string]$customerDefinitions.Count) -Variant 'h4' -Style @{ fontWeight = '600'; color = '#1f3a5f'; marginTop = '8px' }
                    New-UDTypography -Text $(if ($customerDefinitions.Count -eq 1) { 'install definition' } else { 'install definitions' }) -Variant 'body2' -Sx @{ color = 'text.secondary' }
                    New-UDTypography -Text $(if ($statusCounts.Count) { $statusCounts -join ', ' } else { 'none yet' }) -Variant 'caption' -Sx @{ color = 'text.secondary' }
                }
            }
        }
    }
}
