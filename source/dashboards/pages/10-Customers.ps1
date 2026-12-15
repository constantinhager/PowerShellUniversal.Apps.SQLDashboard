New-UDPage -Name 'Customers' -Url '/customers' -Role 'Administrator' -Content {
    New-UDCard -Content {
        New-UDTypography -Text 'Customers' -Variant 'h5'
        New-UDTypography -Text 'Adding a customer creates its PSU roles <Customer>-Reader and <Customer>-Author, each mapped to an identity group. Members of these groups also need the PSU role SqlWizard-User to open the app. Deactivating a customer removes its PSU roles and keeps its data; reactivating creates the roles again.' -Variant 'body2' -GutterBottom -Sx @{ color = 'text.secondary' }

        New-UDDynamic -Id 'customerTable' -Content {
            $customers = @(Get-SqlWizardAppCustomer -IncludeDeactivated | ForEach-Object -Process {
                    [pscustomobject]@{
                        Id        = $_.Id
                        Name      = $_.Name
                        Status    = $_.Status
                        Roles     = (@($_.Roles | ForEach-Object -Process { "$($_.RoleName) ($($_.IdentityGroup))" }) -join ', ')
                        CreatedBy = $_.CreatedBy
                        CreatedAt = ([datetime]::Parse($_.CreatedAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind)).ToUniversalTime().ToString('yyyy-MM-dd HH:mm')
                    }
                })

            if ($customers.Count -eq 0) {
                New-UDAlert -Severity 'info' -Text 'No customers yet.'
            }
            else {
                New-UDTable -Data $customers -Dense -RemoveCard -Columns @(
                    New-UDTableColumn -Property 'Name' -Title 'Customer'
                    New-UDTableColumn -Property 'Status' -Title 'Status' -OnRender {
                        New-UDChip -Label $EventData.Status -Size 'small' -Color (@{ Active = 'success'; Deactivated = 'default' })[$EventData.Status]
                    }
                    New-UDTableColumn -Property 'Roles' -Title 'PSU roles (identity group)'
                    New-UDTableColumn -Property 'CreatedBy' -Title 'Created by'
                    New-UDTableColumn -Property 'CreatedAt' -Title 'Created at (UTC)'
                    New-UDTableColumn -Property 'Id' -Title ' ' -OnRender {
                        $customerId = $EventData.Id
                        $customerName = $EventData.Name
                        if ($EventData.Status -eq 'Active') {
                            New-UDButton -Text 'Deactivate' -Variant 'outlined' -Size 'small' -Color 'error' -OnClick {
                                Show-UDModal -Header { New-UDTypography -Text "Deactivate $customerName?" -Variant 'h6' } -Content {
                                    New-UDTypography -Text "The PSU roles of $customerName are removed, so its members lose access. Its definitions, versions, and packages stay, and you can reactivate the customer later." -Variant 'body2'
                                } -Footer {
                                    New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                                    New-UDButton -Text 'Deactivate' -Variant 'contained' -Color 'error' -OnClick {
                                        try {
                                            $null = Disable-SqlWizardAppCustomer -Id $customerId -Confirm:$false
                                            Show-UDToast -Message "Deactivated customer $customerName and removed its PSU roles."
                                        }
                                        catch {
                                            Show-UDToast -Message "Deactivating $customerName did not complete: $($_.Exception.Message)" -Duration 10000
                                        }
                                        Hide-UDModal
                                        Sync-UDElement -Id 'customerTable'
                                    }
                                }
                            }
                        }
                        else {
                            New-UDButton -Text 'Reactivate' -Variant 'outlined' -Size 'small' -OnClick {
                                Show-UDModal -Header { New-UDTypography -Text "Reactivate $customerName?" -Variant 'h6' } -Content {
                                    New-UDTypography -Text "The PSU roles of $customerName are created again for the identity groups recorded for it, so its members get their access back." -Variant 'body2'
                                } -Footer {
                                    New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                                    New-UDButton -Text 'Reactivate' -Variant 'contained' -OnClick {
                                        try {
                                            $null = Enable-SqlWizardAppCustomer -Id $customerId -Confirm:$false
                                            Show-UDToast -Message "Reactivated customer $customerName and created its PSU roles again."
                                        }
                                        catch {
                                            Show-UDToast -Message "$customerName was not reactivated: $($_.Exception.Message)" -Duration 10000
                                        }
                                        Hide-UDModal
                                        Sync-UDElement -Id 'customerTable'
                                    }
                                }
                            }
                        }
                    }
                )
            }
        }
    }

    New-UDCard -Content {
        New-UDTypography -Text 'Add a customer' -Variant 'h5' -GutterBottom
        New-UDForm -Content {
            New-UDTextbox -Id 'customerName' -Label 'Customer name' -HelperText 'Letters, digits, and hyphens; prefixes the role names.' -FullWidth
            New-UDTextbox -Id 'readerGroup' -Label 'Reader group' -HelperText 'DOMAIN\Group or SID' -FullWidth
            New-UDTextbox -Id 'authorGroup' -Label 'Author group' -HelperText 'DOMAIN\Group or SID' -FullWidth
        } -OnValidate {
            $values = @($EventData.customerName, $EventData.readerGroup, $EventData.authorGroup)
            $filled = @($values | Where-Object -FilterScript { -not [string]::IsNullOrWhiteSpace($_) }).Count
            # An untouched form counts as valid, so no error shows before input; OnSubmit rejects it.
            if ($filled -eq 0 -or $filled -eq $values.Count) {
                New-UDFormValidationResult -Valid
            }
            else {
                New-UDFormValidationResult -ValidationError 'Enter the customer name and both groups.'
            }
        } -OnSubmit {
            if ([string]::IsNullOrWhiteSpace($EventData.customerName) -or [string]::IsNullOrWhiteSpace($EventData.readerGroup) -or [string]::IsNullOrWhiteSpace($EventData.authorGroup)) {
                Show-UDToast -Message 'Enter the customer name and both groups.'
                return
            }

            try {
                $customer = New-SqlWizardAppCustomer -Name $EventData.customerName.Trim() -ReaderGroup $EventData.readerGroup -AuthorGroup $EventData.authorGroup -Confirm:$false
                Show-UDToast -Message "Added customer $($customer.Name) with the roles $(@($customer.Roles.RoleName) -join ' and ')."
                Sync-UDElement -Id 'customerTable'
            }
            catch {
                Show-UDToast -Message "The customer was not added: $($_.Exception.Message)" -Duration 10000
            }
        }
    }
}