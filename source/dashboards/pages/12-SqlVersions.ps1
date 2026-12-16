New-UDPage -Name 'SQL Server versions' -Url '/sql-versions' -Role 'Administrator' -Content {
    New-UDCard -Content {
        New-UDTypography -Text 'SQL Server versions' -Variant 'h5'
        New-UDTypography -Text 'Step 2 of the wizard offers a version until its last day of extended support, taken from the Microsoft lifecycle page, if the pinned dbatools version can install it. Within 12 months of that day it shows a warning. Versions are never deleted, so saved definitions keep theirs; turn dbatools support off to hide a version earlier.' -Variant 'body2' -GutterBottom -Sx @{ color = 'text.secondary' }
        New-UDLink -Text 'Microsoft lifecycle pages for SQL Server' -Url 'https://learn.microsoft.com/lifecycle/products/?products=sql-server' -OpenInNewWindow

        New-UDDynamic -Id 'sqlVersionTable' -Content {
            $versions = @(Get-SqlWizardAppSqlVersion -IncludeUnavailable | Sort-Object -Property Version -Descending | ForEach-Object -Process {
                    $status = if ($_.IsAvailable -and $_.EndOfSupportWarning) { 'Offered with warning' }
                    elseif ($_.IsAvailable) { 'Offered' }
                    elseif ($_.DaysLeft -lt 0) { 'Hidden: support ended' }
                    else { 'Hidden: no dbatools support' }
                    [pscustomobject]@{
                        Version     = $_.Version
                        Name        = $_.Name
                        ExtendedEnd = $_.ExtendedEnd.ToString('yyyy-MM-dd')
                        DaysLeft    = if ($_.DaysLeft -ge 0) { [string]$_.DaysLeft } else { 'ended' }
                        Dbatools    = if ($_.DbatoolsSupported) { 'Yes' } else { 'No' }
                        Status      = $status
                        # The edit column needs a property of its own: PSU keys table columns by property.
                        Action      = $_.Version
                    }
                })

            if ($versions.Count -eq 0) {
                New-UDAlert -Severity 'warning' -Text 'No SQL Server versions are recorded, so step 2 offers none. Add a version below.'
                return
            }

            New-UDTable -Data $versions -Dense -RemoveCard -Columns @(
                New-UDTableColumn -Property 'Version' -Title 'Version'
                New-UDTableColumn -Property 'Name' -Title 'Name in step 2'
                New-UDTableColumn -Property 'ExtendedEnd' -Title 'Last day of extended support'
                New-UDTableColumn -Property 'DaysLeft' -Title 'Days left'
                New-UDTableColumn -Property 'Dbatools' -Title 'dbatools support'
                New-UDTableColumn -Property 'Status' -Title 'Step 2' -OnRender {
                    $color = @{ 'Offered' = 'success'; 'Offered with warning' = 'warning' }[$EventData.Status]
                    if (-not $color) { $color = 'default' }
                    New-UDChip -Label $EventData.Status -Size 'small' -Color $color
                }
                New-UDTableColumn -Property 'Action' -Title ' ' -OnRender {
                    $editVersion = $EventData.Version
                    $editName = $EventData.Name
                    $editEnd = $EventData.ExtendedEnd
                    $editDbatools = $EventData.Dbatools -eq 'Yes'
                    New-UDButton -Text 'Edit' -Variant 'outlined' -Size 'small' -OnClick {
                        Show-UDModal -Header { New-UDTypography -Text "Edit SQL Server $editVersion" -Variant 'h6' } -Content {
                            New-UDTextbox -Id 'editSqlVersionName' -Label 'Name in step 2' -Value $editName -FullWidth
                            New-UDTextbox -Id 'editSqlVersionEnd' -Label 'Last day of extended support' -Value $editEnd -HelperText 'yyyy-MM-dd, as the Microsoft lifecycle page shows it' -FullWidth
                            New-UDCheckBox -Id 'editSqlVersionDbatools' -Label 'The pinned dbatools version can install it' -Checked $editDbatools
                        } -Footer {
                            New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                            New-UDButton -Text 'Save' -Variant 'contained' -OnClick {
                                try {
                                    $saved = Set-SqlWizardAppSqlVersion -Version $editVersion -Name ([string](Get-UDElement -Id 'editSqlVersionName').value) -ExtendedEnd ([string](Get-UDElement -Id 'editSqlVersionEnd').value) -DbatoolsSupported ([bool](Get-UDElement -Id 'editSqlVersionDbatools').checked) -Confirm:$false
                                    Show-UDToast -Message "Saved $($saved.Name): extended support until $($saved.ExtendedEnd.ToString('yyyy-MM-dd'))."
                                    Hide-UDModal
                                    Sync-UDElement -Id 'sqlVersionTable'
                                }
                                catch {
                                    Show-UDToast -Message "SQL Server $editVersion was not saved: $($_.Exception.Message)" -Duration 10000
                                }
                            }
                        }
                    }
                }
            )
        }
    }

    New-UDCard -Content {
        New-UDTypography -Text 'Add a version' -Variant 'h5' -GutterBottom
        New-UDTextbox -Id 'newSqlVersion' -Label 'Version' -HelperText 'Four digits, for example 2025' -FullWidth
        New-UDTextbox -Id 'newSqlVersionName' -Label 'Name in step 2 (optional)' -HelperText 'Defaults to SQL Server and the version' -FullWidth
        New-UDTextbox -Id 'newSqlVersionEnd' -Label 'Last day of extended support' -HelperText 'yyyy-MM-dd, as the Microsoft lifecycle page shows it' -FullWidth
        New-UDCheckBox -Id 'newSqlVersionDbatools' -Label 'The pinned dbatools version can install it' -Checked $true
        New-UDButton -Text 'Add version' -Variant 'contained' -Style @{ marginTop = '8px' } -OnClick {
            $newVersion = ([string](Get-UDElement -Id 'newSqlVersion').value).Trim()
            if ($newVersion -in @(Get-SqlWizardAppSqlVersion -IncludeUnavailable).Version) {
                Show-UDToast -Message "SQL Server $newVersion is recorded already. Use Edit in its row." -Duration 8000
                return
            }
            try {
                $saved = Set-SqlWizardAppSqlVersion -Version $newVersion -Name ([string](Get-UDElement -Id 'newSqlVersionName').value) -ExtendedEnd ([string](Get-UDElement -Id 'newSqlVersionEnd').value) -DbatoolsSupported ([bool](Get-UDElement -Id 'newSqlVersionDbatools').checked) -Confirm:$false
                Show-UDToast -Message "Added $($saved.Name)."
                foreach ($fieldId in 'newSqlVersion', 'newSqlVersionName', 'newSqlVersionEnd') {
                    Set-UDElement -Id $fieldId -Properties @{ value = '' }
                }
                Sync-UDElement -Id 'sqlVersionTable'
            }
            catch {
                Show-UDToast -Message "The version was not added: $($_.Exception.Message)" -Duration 10000
            }
        }
    }
}
