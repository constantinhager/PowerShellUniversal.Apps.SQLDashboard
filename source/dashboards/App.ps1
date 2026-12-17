$pagesPath = Join-Path -Path $PSScriptRoot -ChildPath 'pages'

$pages = foreach ($pageFile in Get-ChildItem -Path $pagesPath -Filter '*.ps1' | Sort-Object -Property Name) {
    & $pageFile.FullName
}

# The wizard page takes a definition ID in its URL, so the navigation lists only the pages a user opens directly.
# Icons are FontAwesome 6 names (New-UDIcon).
$navigation = {
    New-UDListItem -Label 'Install definitions' -Href '/' -Icon (New-UDIcon -Icon 'Database' -FixedWidth)
    if ('Administrator' -in $Roles) {
        # The admin pages sit in one group that starts open.
        New-UDListItem -Label 'Administration' -Icon (New-UDIcon -Icon 'UserShield' -FixedWidth) -Open -Children {
            New-UDListItem -Label 'Customers' -Href '/customers' -Icon (New-UDIcon -Icon 'Building' -FixedWidth) -Nested
            New-UDListItem -Label 'SQL Server versions' -Href '/sql-versions' -Icon (New-UDIcon -Icon 'CalendarDays' -FixedWidth) -Nested
            New-UDListItem -Label 'Tool archives' -Href '/tool-archives' -Icon (New-UDIcon -Icon 'Toolbox' -FixedWidth) -Nested
        }
    }
}
# Header colors follow the spec mockups (docs/spec/images); the menu stays open on the left.
New-UDApp -Title 'SQL Server Install Wizard' -Pages $pages -HeaderBackgroundColor '#1f3a5f' -HeaderColor '#ffffff' -LoadNavigation $navigation -NavigationLayout 'Permanent'
