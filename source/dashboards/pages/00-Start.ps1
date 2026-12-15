New-UDPage -Name 'Start' -Url '/' -Content {
    New-UDTypography -Text 'SQL Server Install Wizard' -Variant 'h4'
    New-UDTypography -Text 'Define SQL Server installations and download install packages.' -Variant 'body1' -GutterBottom

    New-UDDynamic -Id 'definitionTable' -Content {
        $customers = @(Get-SqlWizardAppCustomer)
        if ($customers.Count -eq 0) {
            New-UDTypography -Text "You have no customer role yet, so there is nothing to show. Ask an administrator to add you to the Reader or Author group of your customer." -Variant 'body1'
            return
        }

        $definitions = @(Get-SqlWizardAppDefinition | ForEach-Object -Process {
                [pscustomobject]@{
                    Customer      = $_.CustomerName
                    Name          = $_.Name
                    Owner         = $_.Owner
                    LatestVersion = if ($_.LatestVersion -gt 0) { [string]$_.LatestVersion } else { 'draft only' }
                    Permission    = $_.Permission
                }
            })

        if ($definitions.Count -eq 0) {
            New-UDTypography -Text "No install definitions yet for $(@($customers.Name) -join ', ')." -Variant 'body1'
        }
        else {
            New-UDTable -Title 'Install definitions' -Data $definitions -Columns @(
                New-UDTableColumn -Property 'Customer' -Title 'Customer'
                New-UDTableColumn -Property 'Name' -Title 'Definition'
                New-UDTableColumn -Property 'Owner' -Title 'Owner'
                New-UDTableColumn -Property 'LatestVersion' -Title 'Latest version'
                New-UDTableColumn -Property 'Permission' -Title 'Your permission'
            )
        }
    }
}
