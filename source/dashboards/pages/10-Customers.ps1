New-UDPage -Name 'Customers' -Url '/customers' -Role 'Administrator' -Content {
    New-UDCard -Content {
        New-UDTypography -Text 'Customers' -Variant 'h5'
        New-UDTypography -Text 'Adding a customer creates its PSU roles <Customer>-Reader and <Customer>-Author, each mapped to an identity group, and <Customer>-Admin when you name an Admin group: its members also change the customer''s profiles under Customer > Profiles. A customer the MSP runs alone needs no Admin role. A step maintainer group creates <Customer>-StepMaintainer: its members enable, deprecate, and retire custom install steps under Customer > Steps and read the customer''s definitions; without it the MSP maintains the steps. Members of these groups also need the PSU role SqlWizard-User to open the app. Edit groups maps the roles to other groups or adds the optional roles. Deactivating a customer removes its PSU roles and keeps its data; reactivating creates the roles again.' -Variant 'body2' -GutterBottom -Sx @{ color = 'text.secondary' }

        New-UDDynamic -Id 'customerTable' -Content {
            $customers = @(Get-SqlWizardAppCustomer -IncludeDeactivated | ForEach-Object -Process {
                    [pscustomobject]@{
                        Id        = $_.Id
                        Name      = $_.Name
                        Status    = $_.Status
                        ReaderGroup = [string](@($_.Roles | Where-Object -Property Permission -EQ 'Read')[0].IdentityGroup)
                        AuthorGroup = [string](@($_.Roles | Where-Object -Property Permission -EQ 'Author')[0].IdentityGroup)
                        AdminGroup  = [string](@($_.Roles | Where-Object -Property Permission -EQ 'Admin')[0].IdentityGroup)
                        StepMaintainerGroup = [string](@($_.Roles | Where-Object -Property Permission -EQ 'StepMaintainer')[0].IdentityGroup)
                        SoftwareManagedBy = if ($_.SoftwareManagedBy) { [string]$_.SoftwareManagedBy } else { 'MSP' }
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
                    New-UDTableColumn -Property 'ReaderGroup' -Title 'Reader group'
                    New-UDTableColumn -Property 'AuthorGroup' -Title 'Author group'
                    New-UDTableColumn -Property 'AdminGroup' -Title 'Admin group'
                    New-UDTableColumn -Property 'StepMaintainerGroup' -Title 'Step maintainer group' -OnRender {
                        if ($EventData.StepMaintainerGroup) { New-UDTypography -Text $EventData.StepMaintainerGroup -Variant 'body2' } else { New-UDTypography -Text '- (the MSP maintains the steps)' -Variant 'body2' -Sx @{ color = 'text.secondary' } }
                    }
                    # Plan P31, P57: with Customer, its Admin role keeps the software values on Customer > Software; switching keeps them.
                    New-UDTableColumn -Property 'SoftwareManagedBy' -Title 'Software managed by' -OnRender {
                        $customerId = $EventData.Id
                        $customerName = $EventData.Name
                        $current = $EventData.SoftwareManagedBy
                        $hasAdmin = [bool]$EventData.AdminGroup
                        New-UDElement -Tag 'div' -Attributes @{ style = @{ display = 'inline-flex'; border = '1px solid #cbd5e1'; borderRadius = '6px'; overflow = 'hidden' } } -Content {
                            foreach ($choice in 'MSP', 'Customer') {
                                $target = $choice
                                New-UDButton -Text $choice -Size 'small' -Variant $(if ($current -eq $choice) { 'contained' } else { 'text' }) -Style @{ borderRadius = '0'; textTransform = 'none'; padding = '2px 12px' } -Disabled:($choice -eq 'Customer' -and $current -ne 'Customer' -and -not $hasAdmin) -OnClick {
                                    if ($target -eq $current) {
                                        return
                                    }
                                    try {
                                        $null = Set-SqlWizardAppSoftwareManagedBy -CustomerId $customerId -ManagedBy $target -Confirm:$false
                                        Show-UDToast -Message $(if ($target -eq 'Customer') { "$customerName's Admin role manages its software on Customer > Software from now on." } else { "The MSP manages the software of $customerName on Administration > Software from now on." })
                                        Sync-UDElement -Id 'customerTable'
                                    }
                                    catch {
                                        Show-UDToast -Message "Nothing changed: $($_.Exception.Message)" -Duration 10000
                                    }
                                }
                            }
                        }
                    }
                    New-UDTableColumn -Property 'CreatedBy' -Title 'Created by'
                    New-UDTableColumn -Property 'CreatedAt' -Title 'Created at (UTC)'
                    New-UDTableColumn -Property 'Id' -Title ' ' -OnRender {
                        $customerId = $EventData.Id
                        $customerName = $EventData.Name
                        $currentReaderGroup = $EventData.ReaderGroup
                        $currentAuthorGroup = $EventData.AuthorGroup
                        $currentAdminGroup = $EventData.AdminGroup
                        $currentStepMaintainerGroup = $EventData.StepMaintainerGroup
                        $roleNote = if ($EventData.Status -eq 'Active') {
                            "The PSU roles $customerName-Reader and $customerName-Author are created again for the new groups. Members of the old groups lose access; members of the new groups get it at their next sign-in."
                        }
                        else {
                            "$customerName is deactivated, so only the record changes. Reactivating creates the PSU roles for the new groups."
                        }
                        New-UDButton -Text 'Edit groups' -Variant 'outlined' -Size 'small' -Style @{ marginRight = '8px' } -OnClick {
                            Show-UDModal -Header { New-UDTypography -Text "Groups of $customerName" -Variant 'h6' } -Content {
                                New-UDTypography -Text $roleNote -Variant 'body2' -GutterBottom
                                New-UDTextbox -Id 'editReaderGroup' -Label 'Reader group' -Value $currentReaderGroup -HelperText 'DOMAIN\Group or SID' -FullWidth
                                New-UDTextbox -Id 'editAuthorGroup' -Label 'Author group' -Value $currentAuthorGroup -HelperText 'DOMAIN\Group or SID' -FullWidth
                                New-UDTextbox -Id 'editAdminGroup' -Label 'Admin group (optional)' -Value $currentAdminGroup -HelperText $(if ($currentAdminGroup) { 'DOMAIN\Group or SID; changes the customer''s profiles' } else { 'DOMAIN\Group or SID; adds the role, which changes the customer''s profiles. Leave empty for no Admin role.' }) -FullWidth
                                New-UDTextbox -Id 'editStepMaintainerGroup' -Label 'Step maintainer group (optional)' -Value $currentStepMaintainerGroup -HelperText $(if ($currentStepMaintainerGroup) { 'DOMAIN\Group or SID; maintains the customer''s steps' } else { "DOMAIN\Group or SID; adds the role $customerName-StepMaintainer, which enables, deprecates, and retires steps under Customer > Steps. Leave empty if the MSP alone maintains the steps." }) -FullWidth
                            } -Footer {
                                New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                                New-UDButton -Text 'Save' -Variant 'contained' -OnClick {
                                    $newReaderGroup = [string](Get-UDElement -Id 'editReaderGroup').value
                                    $newAuthorGroup = [string](Get-UDElement -Id 'editAuthorGroup').value
                                    $newAdminGroup = [string](Get-UDElement -Id 'editAdminGroup').value
                                    $newStepMaintainerGroup = [string](Get-UDElement -Id 'editStepMaintainerGroup').value
                                    if ([string]::IsNullOrWhiteSpace($newReaderGroup) -or [string]::IsNullOrWhiteSpace($newAuthorGroup)) {
                                        Show-UDToast -Message 'Enter the Reader and the Author group.'
                                        return
                                    }
                                    if ($currentAdminGroup -and [string]::IsNullOrWhiteSpace($newAdminGroup)) {
                                        Show-UDToast -Message 'The Admin role keeps a group. Enter one, or remove the role in PSU.' -Duration 8000
                                        return
                                    }
                                    if ($currentStepMaintainerGroup -and [string]::IsNullOrWhiteSpace($newStepMaintainerGroup)) {
                                        Show-UDToast -Message 'The StepMaintainer role keeps a group. Enter one, or remove the role in PSU.' -Duration 8000
                                        return
                                    }
                                    $groups = @{ ReaderGroup = $newReaderGroup; AuthorGroup = $newAuthorGroup }
                                    if (-not [string]::IsNullOrWhiteSpace($newAdminGroup)) {
                                        $groups['AdminGroup'] = $newAdminGroup
                                    }
                                    if (-not [string]::IsNullOrWhiteSpace($newStepMaintainerGroup)) {
                                        $groups['StepMaintainerGroup'] = $newStepMaintainerGroup
                                    }
                                    try {
                                        $updated = Set-SqlWizardAppCustomer -Id $customerId @groups -Confirm:$false
                                        $mapping = @($updated.Roles | ForEach-Object -Process { "$($_.RoleName) = $($_.IdentityGroup)" }) -join ', '
                                        Show-UDToast -Message "Saved the groups of ${customerName}: $mapping."
                                        Hide-UDModal
                                        Sync-UDElement -Id 'customerTable'
                                    }
                                    catch {
                                        Show-UDToast -Message "The groups of $customerName were not changed: $($_.Exception.Message)" -Duration 10000
                                    }
                                }
                            }
                        }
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
            New-UDTextbox -Id 'adminGroup' -Label 'Admin group (optional)' -HelperText 'DOMAIN\Group or SID; its members change the customer''s profiles. Leave empty if the MSP alone changes them.' -FullWidth
            New-UDTextbox -Id 'stepMaintainerGroup' -Label 'Step maintainer group (optional)' -HelperText 'DOMAIN\Group or SID; its members enable, deprecate, and retire the customer''s custom install steps. Leave empty if the MSP alone maintains them.' -FullWidth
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
                $customer = New-SqlWizardAppCustomer -Name $EventData.customerName.Trim() -ReaderGroup $EventData.readerGroup -AuthorGroup $EventData.authorGroup -AdminGroup ([string]$EventData.adminGroup) -StepMaintainerGroup ([string]$EventData.stepMaintainerGroup) -Confirm:$false
                Show-UDToast -Message "Added customer $($customer.Name) with the roles $(@($customer.Roles.RoleName) -join ', ')."
                Sync-UDElement -Id 'customerTable'
            }
            catch {
                Show-UDToast -Message "The customer was not added: $($_.Exception.Message)" -Duration 10000
            }
        }
    }
}