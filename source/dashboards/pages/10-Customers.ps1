New-UDPage -Name 'Customers' -Url '/customers' -Role 'Administrator' -Content {
    New-UDTypography -Text 'Customers' -Variant 'h4'
    New-UDTypography -Text 'Adding a customer creates its PSU roles <Customer>-Reader and <Customer>-Author, each mapped to an identity group. Members of these groups also need the PSU role SqlWizard-User to open the app.' -Variant 'body1' -GutterBottom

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
            New-UDTypography -Text 'No customers yet.'
        }
        else {
            New-UDTable -Data $customers -Columns @(
                New-UDTableColumn -Property 'Name' -Title 'Customer'
                New-UDTableColumn -Property 'Roles' -Title 'PSU roles (identity group)'
                New-UDTableColumn -Property 'CreatedBy' -Title 'Created by'
                New-UDTableColumn -Property 'CreatedAt' -Title 'Created at (UTC)'
            )
        }
    }

    New-UDTypography -Text 'Add a customer' -Variant 'h5'
    New-UDForm -Content {
        New-UDTextbox -Id 'customerName' -Label 'Customer name' -HelperText 'Letters, digits, and hyphens; prefixes the role names.' -FullWidth
        New-UDTextbox -Id 'readerGroup' -Label 'Reader group' -HelperText 'DOMAIN\Group or SID' -FullWidth
        New-UDTextbox -Id 'authorGroup' -Label 'Author group' -HelperText 'DOMAIN\Group or SID' -FullWidth
    } -OnValidate {
        $values = @($EventData.customerName, $EventData.readerGroup, $EventData.authorGroup)
        if (@($values | Where-Object -FilterScript { -not [string]::IsNullOrWhiteSpace($_) }).Count -eq 0) {
            # An empty form only keeps Submit disabled; the hint appears once the user starts typing.
            New-UDFormValidationResult
        }
        elseif (@($values | Where-Object -FilterScript { [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) {
            New-UDFormValidationResult -ValidationError 'Enter the customer name and both groups.'
        }
        else {
            New-UDFormValidationResult -Valid
        }
    } -OnSubmit {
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
