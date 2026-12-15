New-UDPage -Name 'Customers' -Url '/customers' -Role 'Administrator' -Content {
    New-UDTypography -Text 'Customers' -Variant 'h4'
    New-UDTypography -Text 'Adding a customer creates its PSU roles <Customer>-Reader and <Customer>-Author, each mapped to an identity group. Members of these groups also need the PSU role SqlWizard-User to open the app.'

    New-UDDynamic -Id 'customerTable' -Content {
        $customers = @(Get-SqlWizardAppCustomer | ForEach-Object -Process {
                [pscustomobject]@{
                    Name      = $_.Name
                    Roles     = (@($_.Roles | ForEach-Object -Process { "$($_.RoleName) ($($_.IdentityGroup))" }) -join ', ')
                    CreatedBy = $_.CreatedBy
                    CreatedAt = $_.CreatedAt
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
        New-UDTextbox -Id 'customerName' -Label 'Customer name (letters, digits, hyphens; prefixes the role names)'
        New-UDTextbox -Id 'readerGroup' -Label 'Reader group (DOMAIN\Group or SID)'
        New-UDTextbox -Id 'authorGroup' -Label 'Author group (DOMAIN\Group or SID)'
    } -OnValidate {
        if ([string]::IsNullOrWhiteSpace($EventData.customerName) -or [string]::IsNullOrWhiteSpace($EventData.readerGroup) -or [string]::IsNullOrWhiteSpace($EventData.authorGroup)) {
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
