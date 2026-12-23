# Administration > Step library (phase 2 plan WP12, P18, P19, P36; mockups 1 and 3 chosen 2026-12-23).
# Click handlers run in another runspace, so they call module commands only.
New-UDPage -Name 'Step library' -Url '/step-library' -Role 'Administrator' -Content {
    New-UDCard -Content {
        New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'center' -Children {
            New-UDTypography -Text 'Step library' -Variant 'h5'
            New-UDButton -Text 'Add source' -Variant 'outlined' -OnClick {
                Show-UDModal -Header { New-UDTypography -Text 'Add a step source' -Variant 'h6' } -Content {
                    New-UDStack -Direction 'column' -Spacing 3 -FullWidth -Children {
                        New-UDElement -Tag 'div' -Attributes @{ style = @{ height = '4px' } }
                        New-UDTextbox -Id 'stepSourceName' -Label 'Name' -Variant 'outlined' -HelperText 'Shown on this page, for example Lab feed' -FullWidth
                        New-UDSelect -Id 'stepSourceKind' -Sx @{ '& .MuiSelect-select' = @{ paddingLeft = '14px'; paddingTop = '10px'; paddingBottom = '10px' } } -Label 'Kind' -Variant 'outlined' -FullWidth -DefaultValue 'Repository' -Option {
                            New-UDSelectOption -Name 'Repository (PSResourceGet)' -Value 'Repository'
                            New-UDSelectOption -Name 'Folder' -Value 'Folder'
                        }
                        New-UDTextbox -Id 'stepSourceLocation' -Label 'Repository name or folder' -Variant 'outlined' -HelperText 'A repository as Manage > Modules > Sources names it for the PSU service account, for example SqlWizardFeed; or the full path of a folder that holds <Module>\<Version>, for example \\fs01\steps' -FullWidth
                    }
                } -Footer {
                    New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                    New-UDButton -Text 'Add' -Variant 'contained' -OnClick {
                        try {
                            $kind = [string](Get-UDElement -Id 'stepSourceKind').value
                            if (-not $kind) { $kind = 'Repository' }
                            $source = Add-SqlWizardAppStepSource -Name ([string](Get-UDElement -Id 'stepSourceName').value) -Kind $kind -Location ([string](Get-UDElement -Id 'stepSourceLocation').value) -Confirm:$false
                            Show-UDToast -Message "Added the step source $($source.Name)."
                            Hide-UDModal
                            Sync-UDElement -Id 'stepSources'
                        }
                        catch {
                            Show-UDToast -Message "The source was not added: $($_.Exception.Message)" -Duration 10000
                        }
                    }
                }
            }
        }
        New-UDTypography -Text 'Step modules imported here are available to every customer and enabled for none; each customer''s step maintainers enable them under Customer > Steps. Importing a version copies it into the step cache after checking every step: the manifest is read as data and the scripts are parsed and analyzed, never run. A refused version lists every reason and leaves nothing behind.' -Variant 'body2' -Sx @{ color = 'text.secondary' }
    }

    New-UDCard -Content {
        New-UDTypography -Text 'Sources' -Variant 'h6'
        New-UDDynamic -Id 'stepSources' -Content {
            $sources = @(Get-SqlWizardAppStepSource | ForEach-Object -Process {
                    [pscustomobject]@{
                        Id               = $_.Id
                        Name             = $_.Name
                        Kind             = if ($_.Kind -eq 'BuiltIn') { 'Built in' } else { $_.Kind }
                        Location         = if ($_.Kind -eq 'BuiltIn') { 'ships with the app' } else { $_.Location }
                        ImportedVersions = $_.ImportedVersions
                        IsBuiltIn        = $_.Kind -eq 'BuiltIn'
                    }
                })
            New-UDTable -Data $sources -Dense -RemoveCard -Columns @(
                New-UDTableColumn -Property 'Name' -Title 'Name'
                New-UDTableColumn -Property 'Kind' -Title 'Kind'
                New-UDTableColumn -Property 'Location' -Title 'Location'
                New-UDTableColumn -Property 'ImportedVersions' -Title 'Imported versions'
                New-UDTableColumn -Property 'Id' -Title ' ' -OnRender {
                    $sourceId = $EventData.Id
                    $sourceName = $EventData.Name
                    New-UDStack -Direction 'row' -Spacing 1 -Content {
                        New-UDButton -Text 'Find versions' -Variant 'contained' -Size 'small' -ShowLoading -OnClick {
                            try {
                                $offers = @(Find-SqlWizardAppStepModule -SourceId $sourceId)
                            }
                            catch {
                                Show-UDToast -Message "$sourceName could not be searched: $($_.Exception.Message)" -Duration 12000
                                return
                            }
                            Show-UDModal -FullWidth -MaxWidth 'md' -Header { New-UDTypography -Text "Step modules in $sourceName" -Variant 'h6' } -Content {
                                if ($offers.Count -eq 0) {
                                    New-UDTypography -Text "$sourceName holds no stable version of a module named SqlInstallSteps.*." -Variant 'body2'
                                    return
                                }
                                New-UDTable -Data @($offers | ForEach-Object -Process { [pscustomobject]@{ ModuleName = $_.ModuleName; Version = $_.Version; Status = $_.Status; IsImported = $_.IsImported; Key = "$($_.ModuleName)|$($_.Version)"; SourceId = $sourceId } }) -Dense -RemoveCard -Columns @(
                                    New-UDTableColumn -Property 'ModuleName' -Title 'Module'
                                    New-UDTableColumn -Property 'Version' -Title 'Version'
                                    New-UDTableColumn -Property 'Status' -Title 'In the library' -OnRender {
                                        if ($EventData.IsImported) {
                                            New-UDChip -Label $EventData.Status -Size 'small' -Color $(if ($EventData.Status -eq 'Imported') { 'success' } elseif ($EventData.Status -eq 'Deprecated') { 'warning' } else { 'default' })
                                        }
                                        else {
                                            New-UDChip -Label 'New' -Size 'small' -Color 'info' -Variant 'outlined'
                                        }
                                    }
                                    New-UDTableColumn -Property 'Key' -Title ' ' -OnRender {
                                        $moduleName = $EventData.ModuleName
                                        $version = $EventData.Version
                                        $offerSourceId = $EventData.SourceId
                                        if (-not $EventData.IsImported) {
                                            New-UDButton -Text 'Check and import' -Variant 'contained' -Size 'small' -ShowLoading -OnClick {
                                                try {
                                                    $result = Import-SqlWizardAppStepModule -SourceId $offerSourceId -ModuleName $moduleName -Version $version -Confirm:$false
                                                }
                                                catch {
                                                    Show-UDToast -Message "$moduleName $version was not imported: $($_.Exception.Message)" -Duration 12000
                                                    return
                                                }
                                                Sync-UDElement -Id 'stepSources'
                                                Sync-UDElement -Id 'stepModules'
                                                $refusedText = "$moduleName $version was not imported:`n$(@($result.Reasons) -join "`n")"
                                                Show-UDModal -FullWidth -MaxWidth 'md' -Header {
                                                    New-UDStack -Direction 'row' -Spacing 2 -AlignItems 'center' -Children {
                                                        New-UDTypography -Text $(if ($result.Status -eq 'Imported') { "$moduleName $version was imported" } else { "$moduleName $version was not imported" }) -Variant 'h6'
                                                        New-UDChip -Label $result.Status -Size 'small' -Color $(if ($result.Status -eq 'Imported') { 'success' } else { 'error' })
                                                    }
                                                } -Content {
                                                    Show-SqlWizardAppStepImportResult -Result $result
                                                } -Footer {
                                                    if ($result.Status -eq 'Refused') {
                                                        New-UDButton -Text 'Copy as text' -OnClick { Set-UDClipboard -Data $refusedText -ToastOnSuccess }
                                                    }
                                                    New-UDButton -Text 'Close' -Variant 'contained' -OnClick { Hide-UDModal }
                                                }
                                            }
                                        }
                                    }
                                )
                                New-UDTypography -Text 'Only stable versions are listed. Checking reads and parses the files; it never runs them.' -Variant 'caption' -Sx @{ color = 'text.secondary' }
                            } -Footer {
                                New-UDButton -Text 'Close' -OnClick { Hide-UDModal }
                            }
                        }
                        if (-not $EventData.IsBuiltIn) {
                            New-UDButton -Text 'Remove' -Variant 'text' -Size 'small' -Color 'error' -OnClick {
                                try {
                                    Remove-SqlWizardAppStepSource -Id $sourceId -Confirm:$false
                                    Show-UDToast -Message "Removed the step source $sourceName."
                                    Sync-UDElement -Id 'stepSources'
                                }
                                catch {
                                    Show-UDToast -Message "$sourceName was not removed: $($_.Exception.Message)" -Duration 10000
                                }
                            }
                        }
                    }
                }
            )
        }
    }

    New-UDCard -Content {
        New-UDStack -Direction 'row' -JustifyContent 'space-between' -AlignItems 'center' -Children {
            New-UDTypography -Text 'Imported step modules' -Variant 'h6'
            New-UDSwitch -Id 'stepShowRetired' -Label 'Show retired' -Checked ([bool]$Session:SqlWizardStepShowRetired) -OnChange {
                $Session:SqlWizardStepShowRetired = [bool]$EventData
                Sync-UDElement -Id 'stepModules'
            }
        }
        New-UDDynamic -Id 'stepModules' -Content {
            $modules = @(Get-SqlWizardAppStepLibrary | Where-Object -FilterScript { $Session:SqlWizardStepShowRetired -or $_.Status -ne 'Retired' })
            if ($modules.Count -eq 0) {
                New-UDTypography -Text 'No step module is imported yet. Find versions in a source above.' -Variant 'body2' -Sx @{ color = 'text.secondary' }
                return
            }
            foreach ($module in $modules) {
                $moduleVersionId = $module.Id
                $moduleLabel = "$($module.ModuleName) $($module.Version)"
                New-UDElement -Tag 'div' -Attributes @{ style = @{ borderTop = '1px solid #eceef1'; padding = '10px 0' } } -Content {
                    New-UDStack -Direction 'row' -Spacing 2 -AlignItems 'center' -Children {
                        New-UDTypography -Text $moduleLabel -Variant 'subtitle1' -Sx @{ fontWeight = 600 }
                        New-UDChip -Label $module.Status -Size 'small' -Color $(switch ($module.Status) { 'Imported' { 'success' } 'Deprecated' { 'warning' } default { 'default' } })
                        $origin = if ($module.SourceKind -eq 'BuiltIn') { 'built in' } else { "from $($module.SourceName)" }
                        New-UDTypography -Text "$origin, $(([datetime]$module.ImportedAt).ToUniversalTime().ToString('yyyy-MM-dd')) by $($module.ImportedBy), hash $($module.Hash.Substring(0, 8))" -Variant 'body2' -Sx @{ color = 'text.secondary' }
                        if ($module.Status -ne 'Retired') {
                            New-UDButton -Text 'Retire' -Variant 'text' -Size 'small' -Color 'error' -OnClick {
                                Show-UDModal -Header { New-UDTypography -Text "Retire $moduleLabel?" -Variant 'h6' } -Content {
                                    New-UDTypography -Text 'Its steps leave the choices of every customer and cannot be enabled again. Packages generated earlier keep them, and the step cache keeps the files. Refused while the latest version of a definition uses one of its steps.' -Variant 'body2'
                                } -Footer {
                                    New-UDButton -Text 'Cancel' -OnClick { Hide-UDModal }
                                    New-UDButton -Text 'Retire' -Variant 'contained' -Color 'error' -OnClick {
                                        try {
                                            $null = Set-SqlWizardAppStepModuleStatus -ModuleVersionId $moduleVersionId -Status Retired -Confirm:$false
                                            Show-UDToast -Message "Retired $moduleLabel."
                                            Hide-UDModal
                                            Sync-UDElement -Id 'stepModules'
                                        }
                                        catch {
                                            Show-UDToast -Message "$moduleLabel was not retired: $($_.Exception.Message)" -Duration 12000
                                        }
                                    }
                                }
                            }
                        }
                        else {
                            New-UDButton -Text 'Take back' -Variant 'text' -Size 'small' -OnClick {
                                try {
                                    $null = Set-SqlWizardAppStepModuleStatus -ModuleVersionId $moduleVersionId -Status Deprecated -Confirm:$false
                                    Show-UDToast -Message "$moduleLabel is Deprecated again."
                                    Sync-UDElement -Id 'stepModules'
                                }
                                catch {
                                    Show-UDToast -Message "$moduleLabel was not taken back: $($_.Exception.Message)" -Duration 10000
                                }
                            }
                        }
                    }
                    New-UDTable -Data @($module.Steps | ForEach-Object -Process {
                            [pscustomobject]@{
                                Id         = $_.Id
                                Name       = $_.Name
                                Version    = $_.Version
                                Phase      = "$($_.Phase) $($_.Order)"
                                Scope      = $_.Scope
                                OwnerTeam  = $_.OwnerTeam
                                Modes      = @($_.ExecutionModes) -join ', '
                                EnabledFor = if (@($_.EnabledFor).Count -gt 0) { @($_.EnabledFor) -join ', ' } else { 'no customer' }
                                Step       = $_
                            }
                        }) -Dense -RemoveCard -Columns @(
                        New-UDTableColumn -Property 'Name' -Title 'Step' -OnRender {
                            $step = $EventData.Step
                            New-UDButton -Text $step.Name -Variant 'text' -Size 'small' -OnClick {
                                $readme = try { Get-SqlWizardAppStepReadme -StepVersionId $step.Id } catch { '' }
                                Show-UDModal -FullWidth -MaxWidth 'md' -Header { New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children { New-UDTypography -Text $step.Name -Variant 'h6'; New-UDChip -Label $step.Version -Size 'small' -Color 'primary' -Variant 'outlined' } } -Content {
                                    Show-SqlWizardAppStepDetail -Step $step -Readme $readme
                                } -Footer {
                                    New-UDButton -Text 'Close' -OnClick { Hide-UDModal }
                                }
                            }
                        }
                        New-UDTableColumn -Property 'Version' -Title 'Version'
                        New-UDTableColumn -Property 'Phase' -Title 'Phase and order'
                        New-UDTableColumn -Property 'Scope' -Title 'Scope'
                        New-UDTableColumn -Property 'OwnerTeam' -Title 'Owner team'
                        New-UDTableColumn -Property 'Modes' -Title 'Modes'
                        New-UDTableColumn -Property 'EnabledFor' -Title 'Enabled for'
                    )
                }
            }
        }
    }
}
