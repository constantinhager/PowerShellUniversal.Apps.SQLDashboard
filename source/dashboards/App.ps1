$pagesPath = Join-Path -Path $PSScriptRoot -ChildPath 'pages'

$pages = foreach ($pageFile in Get-ChildItem -Path $pagesPath -Filter '*.ps1' | Sort-Object -Property Name) {
    & $pageFile.FullName
}

# The wizard page takes a definition ID in its URL, so the navigation lists only the pages a user opens directly.
# Icons are FontAwesome 6 names (New-UDIcon).
$navigation = {
    # The pages of one customer (plan P29): shown to everyone with a role for a customer, and to Administrators.
    $navCustomers = try { @(Get-SqlWizardAppCustomer) } catch { @() }
    # Requests: also for members of an owner team role, who have no customer role (plan P22).
    $navRequestCustomers = try { @(Get-SqlWizardAppRequestCustomer) } catch { @() }
    # A member of only an owner team role sees no definitions; Start shows the team's requests (WP15).
    if ($navCustomers.Count -gt 0 -or $navRequestCustomers.Count -eq 0) {
        New-UDListItem -Label 'Install definitions' -Href '/' -Icon (New-UDIcon -Icon 'Database' -FixedWidth)
    }
    else {
        New-UDListItem -Label 'Start' -Href '/' -Icon (New-UDIcon -Icon 'House' -FixedWidth)
    }
    if ($navCustomers.Count -gt 0 -or $navRequestCustomers.Count -gt 0) {
        New-UDListItem -Label 'Customer' -Icon (New-UDIcon -Icon 'Building' -FixedWidth) -Open -Children {
            if ($navCustomers.Count -gt 0) {
                New-UDListItem -Label 'Profiles' -Href '/profiles' -Icon (New-UDIcon -Icon 'Sliders' -FixedWidth) -Nested
            }
            if ($navRequestCustomers.Count -gt 0) {
                $openRequests = ($navRequestCustomers | Measure-Object -Property OpenRequests -Sum).Sum
                New-UDListItem -Label $(if ($openRequests -gt 0) { "Requests ($openRequests open)" } else { 'Requests' }) -Href '/requests' -Icon (New-UDIcon -Icon 'ClipboardList' -FixedWidth) -Nested
            }
            # Inventory: for every customer role and Administrators; the count is the nodes that need attention (plan P56).
            if ($navCustomers.Count -gt 0) {
                $attentionCount = @(@(try { Get-SqlWizardAppNodeInventory } catch { }) | Where-Object -Property NeedsAttention).Count
                New-UDListItem -Label $(if ($attentionCount -gt 0) { "Inventory ($attentionCount)" } else { 'Inventory' }) -Href '/inventory' -Icon (New-UDIcon -Icon 'Server' -FixedWidth) -Nested
            }
            # Software: for the Admin role of a customer that manages its software (plan P57).
            $softwareCustomers = @(@(try { Get-SqlWizardAppCustomerSoftware -SkipArchives } catch { }) | Where-Object -FilterScript { $_.ManagedBy -eq 'Customer' -and $_.CanEdit -and $_.Status -eq 'Active' })
            if ($softwareCustomers.Count -gt 0) {
                New-UDListItem -Label 'Software' -Href '/customer-software' -Icon (New-UDIcon -Icon 'Toolbox' -FixedWidth) -Nested
            }
            # Steps: for the customer's step maintainers and Administrators (plan P35).
            if (@($navCustomers | Where-Object -Property CanMaintainSteps).Count -gt 0) {
                New-UDListItem -Label 'Steps' -Href '/steps' -Icon (New-UDIcon -Icon 'ListCheck' -FixedWidth) -Nested
            }
        }
    }
    if ('Administrator' -in $Roles) {
        # Administration holds what applies to every customer and is the MSP's area; its group starts open.
        New-UDListItem -Label 'Administration' -Icon (New-UDIcon -Icon 'UserShield' -FixedWidth) -Open -Children {
            New-UDListItem -Label 'Customers' -Href '/customers' -Icon (New-UDIcon -Icon 'Building' -FixedWidth) -Nested
            New-UDListItem -Label 'SQL Server versions' -Href '/sql-versions' -Icon (New-UDIcon -Icon 'CalendarDays' -FixedWidth) -Nested
            New-UDListItem -Label 'Baseline profile' -Href '/baseline-profile' -Icon (New-UDIcon -Icon 'LayerGroup' -FixedWidth) -Nested
            New-UDListItem -Label 'Software' -Href '/software' -Icon (New-UDIcon -Icon 'Toolbox' -FixedWidth) -Nested
            New-UDListItem -Label 'Step library' -Href '/step-library' -Icon (New-UDIcon -Icon 'BoxArchive' -FixedWidth) -Nested
        }
    }
}
# Header colors follow the spec mockups (docs/spec/images); the menu stays open on the left.
New-UDApp -Title 'SQL Server Install Wizard' -Pages $pages -HeaderBackgroundColor '#1f3a5f' -HeaderColor '#ffffff' -LoadNavigation $navigation -NavigationLayout 'Permanent'
