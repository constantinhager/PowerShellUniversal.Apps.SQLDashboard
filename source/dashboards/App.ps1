$pagesPath = Join-Path -Path $PSScriptRoot -ChildPath 'pages'

$pages = foreach ($pageFile in Get-ChildItem -Path $pagesPath -Filter '*.ps1' | Sort-Object -Property Name) {
    & $pageFile.FullName
}

# Header colors follow the spec mockups (docs/spec/images).
New-UDApp -Title 'SQL Server Install Wizard' -Pages $pages -HeaderBackgroundColor '#1f3a5f' -HeaderColor '#ffffff'
