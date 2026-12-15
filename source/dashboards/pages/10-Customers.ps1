New-UDPage -Name 'Customers' -Url '/customers' -Role 'Administrator' -Content {
    New-UDCard -Content {
        New-UDTypography -Text 'Customers' -Variant 'h5'
        New-UDTypography -Text 'Adding a customer creates its PSU roles <Customer>-Reader and <Customer>-Author, each mapped to an identity group. Members of these groups also need the PSU role SqlWizard-User to open the app.' -Variant 'body2' -GutterBottom -Sx @{ color = 'text.secondary' }

        New-UDDynamic -Id 'customerTable' -Content {
            $customers = @(Get-SqlWizardAppCustomer | ForEach-Object -Process {
                    [pscustomobject]@{
                        Name      = $_.Name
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
                    New-UDTableColumn -Property 'Roles' -Title 'PSU roles (identity group)'
                    New-UDTableColumn -Property 'CreatedBy' -Title 'Created by'
                    New-UDTableColumn -Property 'CreatedAt' -Title 'Created at (UTC)'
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