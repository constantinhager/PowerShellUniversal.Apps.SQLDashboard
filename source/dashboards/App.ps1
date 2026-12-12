$pagesPath = Join-Path -Path $PSScriptRoot -ChildPath 'pages'

$pages = foreach ($pageFile in Get-ChildItem -Path $pagesPath -Filter '*.ps1' | Sort-Object -Property Name) {
    & $pageFile.FullName
}

New-UDApp -Title 'SQL Server Install Wizard' -Pages $pages
