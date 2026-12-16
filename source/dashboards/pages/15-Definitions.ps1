New-UDPage -Name 'Definitions' -Url '/definitions/:customerId' -Content {
    # The customer comes from the URL; Get-SqlWizardAppCustomer returns only the customers the user may see.
    $customer = Get-SqlWizardAppCustomer | Where-Object -FilterScript { $_.Id -eq $CustomerId } | Select-Object -First 1
    if (-not $customer) {
        New-UDAlert -Severity 'error' -Text 'This customer does not exist, is deactivated, or you have no role for it.'
        New-UDButton -Text 'Back to the customers' -Variant 'text' -OnClick { Invoke-UDRedirect -Url '/' }
        return
    }
    $isAuthor = $customer.Permission -eq 'Author'

    New-UDCard -Content {
        New-UDButton -Text 'All customers' -Variant 'text' -Size 'small' -Icon (New-UDIcon -Icon 'ArrowLeft') -OnClick { Invoke-UDRedirect -Url '/' }
        New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'flex-start' -Children {
            New-UDStack -Direction 'column' -Spacing 0 -Children {
                New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                    New-UDIcon -Icon 'Building' -Style @{ color = '#1f3a5f' }
                    New-UDTypography -Text "Install definitions of $($customer.Name)" -Variant 'h5'
                    New-UDChip -Label $customer.Permission -Size 'small' -Variant 'outlined'
                }
                New-UDTypography -Text 'Saved wizard runs. Every save creates a new version; nothing is overwritten.' -Variant 'body2' -Sx @{ color = 'text.secondary' }
            }
            New-UDStack -Direction 'row' -Spacing 2 -Children {
                if ($isAuthor) {
                    $newCustomerId = $customer.Id
                    New-UDButton -Text '+ New definition' -Variant 'contained' -OnClick {
                        Show-UDModal -Header { New-UDTypography -Text "New install definition for $($customer.Name)" -Variant 'h6' } -Content {
                            New-UDTextbox -Id 'newDefinitionName' -Label 'Definition name' -HelperText 'Letters, digits, and hyphens, for example SQL-DEV-01' -FullWidth
                            New-UDTextbox -Id 'newDefinitionOwner' -Label 'Owner (optional)' -HelperText 'Person or team responsible; defaults to you' -FullWidth
                        } -Footer {
                            New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                            New-UDButton -Text 'Create and open the wizard' -Variant 'contained' -OnClick {
                                try {
                                    $definition = New-SqlWizardAppDefinition -CustomerId $newCustomerId -Name ([string](Get-UDElement -Id 'newDefinitionName').value).Trim() -Owner (Get-UDElement -Id 'newDefinitionOwner').value -Confirm:$false
                                    Hide-UDModal
                                    Invoke-UDRedirect -Url "/wizard/$($definition.Id)"
                                }
                                catch {
                                    Show-UDToast -Message "The definition was not created: $($_.Exception.Message)" -Duration 10000
                                }
                            }
                        }
                    }
                }
            }
        }

        New-UDDynamic -Id 'definitionTable' -Content {
            $definitions = @(Get-SqlWizardAppDefinition -CustomerId $CustomerId | ForEach-Object -Process {
                    [pscustomobject]@{
                        Id          = $_.Id
                        Name        = $_.Name
                        LatestVersion = $_.LatestVersion
                        Owner       = $_.Owner
                        Topology    = if ($_.Topology) { $_.Topology } else { '-' }
                        Environment = if ($_.EnvironmentName) { $_.EnvironmentName } else { '-' }
                        Version     = if ($_.LatestVersion -gt 0) { "v$($_.LatestVersion)" } else { '-' }
                        Status      = $_.Status
                        LastPackage = if ($_.LastPackageAt) { '{0}  v{1}' -f ([datetime]::Parse($_.LastPackageAt, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind)).ToUniversalTime().ToString('yyyy-MM-dd'), $_.LastPackageVersion } else { '-' }
                    }
                })

            if ($definitions.Count -eq 0) {
                $hint = if ($isAuthor) { ' Use + New definition to start the wizard.' } else { '' }
                New-UDAlert -Severity 'info' -Text "No install definitions yet for $($customer.Name).$hint"
                return
            }

            New-UDTable -Data $definitions -ShowSearch -ShowSort -ShowFilter -Dense -RemoveCard -Columns @(
                New-UDTableColumn -Property 'Name' -Title 'Name' -ShowSort -IncludeInSearch -DefaultSortColumn -OnRender {
                    $definitionId = $EventData.Id
                    New-UDLink -Text $EventData.Name -OnClick { Invoke-UDRedirect -Url "/wizard/$definitionId" }
                }
                New-UDTableColumn -Property 'Topology' -Title 'Topology' -ShowFilter -FilterType 'select'
                New-UDTableColumn -Property 'Environment' -Title 'Environment' -ShowFilter -FilterType 'select'
                New-UDTableColumn -Property 'Version' -Title 'Version'
                New-UDTableColumn -Property 'Status' -Title 'Status' -OnRender {
                    New-UDChip -Label $EventData.Status -Size 'small' -Color (@{ Draft = 'info'; Saved = 'default'; Generated = 'success' })[$EventData.Status]
                }
                New-UDTableColumn -Property 'LastPackage' -Title 'Last package'
                if ($isAuthor) {
                    New-UDTableColumn -Property 'Id' -Title ' ' -OnRender {
                        $sourceId = $EventData.Id
                        $sourceName = $EventData.Name
                        $sourceVersion = $EventData.LatestVersion
                        $sourceOwner = $EventData.Owner
                        if ($sourceVersion -lt 1) {
                            New-UDTooltip -Text 'Save the definition in the wizard before cloning it.' -Content {
                                New-UDButton -Text 'Clone' -Variant 'outlined' -Size 'small' -Icon (New-UDIcon -Icon 'Copy') -Disabled
                            }
                            return
                        }
                        New-UDButton -Text 'Clone' -Variant 'outlined' -Size 'small' -Icon (New-UDIcon -Icon 'Copy') -OnClick {
                            Show-UDModal -Header { New-UDTypography -Text "Clone $sourceName" -Variant 'h6' } -Content {
                                New-UDTypography -Text "The new definition starts as a draft with the answers of version $sourceVersion. The server names and their memory, cores, and volumes are left empty for the new servers; the wizard opens on step 1." -Variant 'body2' -GutterBottom
                                New-UDTextbox -Id 'cloneDefinitionName' -Label 'Name of the new definition' -HelperText 'Letters, digits, and hyphens, for example SQL-DEV-02' -FullWidth
                                New-UDTextbox -Id 'cloneDefinitionOwner' -Label 'Owner' -Value $sourceOwner -HelperText 'Person or team responsible' -FullWidth
                            } -Footer {
                                New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                                New-UDButton -Text 'Clone and open the wizard' -Variant 'contained' -OnClick {
                                    try {
                                        $clone = Copy-SqlWizardAppDefinition -DefinitionId $sourceId -Name ([string](Get-UDElement -Id 'cloneDefinitionName').value).Trim() -Owner (Get-UDElement -Id 'cloneDefinitionOwner').value -Confirm:$false
                                        Hide-UDModal
                                        Invoke-UDRedirect -Url "/wizard/$($clone.Id)"
                                    }
                                    catch {
                                        Show-UDToast -Message "$sourceName was not cloned: $($_.Exception.Message)" -Duration 10000
                                    }
                                }
                            }
                        }
                    }
                }
            )
        }
    }
}
