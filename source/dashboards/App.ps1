$pagesPath = Join-Path -Path $PSScriptRoot -ChildPath 'pages'

$pages = foreach ($pageFile in Get-ChildItem -Path $pagesPath -Filter '*.ps1' | Sort-Object -Property Name) {
    & $pageFile.FullName
}

# The wizard page takes a definition ID in its URL, so the navigation lists only the pages a user opens directly.
$navigation = {
    New-UDListItem -Label 'Start' -Href '/'
    if ('Administrator' -in $Roles) {
        New-UDListItem -Label 'Customers' -Href '/customers'
    }
}
# Header colors follow the spec mockups (docs/spec/images).
New-UDApp -Title 'SQL Server Install Wizard' -Pages $pages -HeaderBackgroundColor '#1f3a5f' -HeaderColor '#ffffff' -LoadNavigation $navigation
