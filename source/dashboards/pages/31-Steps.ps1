# Customer > Steps (phase 2 plan WP12, P35, P36; mockup 5 chosen 2026-12-23): one card per step in run order.
# Shown to the customer's step maintainers and to Administrators. Click handlers call module commands only.
New-UDPage -Name 'Steps' -Url '/steps' -Content {
    $customers = @(Get-SqlWizardAppCustomer | Where-Object -Property CanMaintainSteps)
    if ($customers.Count -eq 0) {
        New-UDAlert -Severity 'info' -Text 'You maintain the steps of no customer. The role <Customer>-StepMaintainer grants it.'
        return
    }
    # A maintainer of one customer sees that customer only; a selector appears for someone with several (plan P29).
    if (-not $Session:SqlWizardStepCustomerId -or $Session:SqlWizardStepCustomerId -notin $customers.Id) {
        $Session:SqlWizardStepCustomerId = $customers[0].Id
    }

    New-UDCard -Content {
        New-UDTypography -Text 'Steps' -Variant 'h5'
        New-UDTypography -Text 'Custom install steps from the step library, one card per step in the order the package runs them. A version is off until you enable it; then the customer''s definitions can choose it in wizard step 9. Deprecated keeps it for the definitions that use it, but new choices are not offered. Off and Retired remove it from the choices; both are refused while the latest version of a definition uses it.' -Variant 'body2' -GutterBottom -Sx @{ color = 'text.secondary' }
        if ($customers.Count -gt 1) {
            New-UDElement -Tag 'div' -Attributes @{ style = @{ marginTop = '20px'; maxWidth = '320px' } } -Content {
                New-UDSelect -Id 'stepCustomer' -Sx @{ '& .MuiSelect-select' = @{ paddingLeft = '14px'; paddingTop = '10px'; paddingBottom = '10px' } } -Label 'Customer' -Variant 'outlined' -FullWidth -DefaultValue $Session:SqlWizardStepCustomerId -Option {
                    foreach ($customer in $customers) {
                        New-UDSelectOption -Name $customer.Name -Value $customer.Id
                    }
                } -OnChange {
                    $Session:SqlWizardStepCustomerId = $EventData
                    Sync-UDElement -Id 'customerSteps'
                }
            }
        }
    }

    New-UDDynamic -Id 'customerSteps' -Content {
        $customer = Get-SqlWizardAppCustomer | Where-Object -FilterScript { $_.Id -eq $Session:SqlWizardStepCustomerId -and $_.CanMaintainSteps } | Select-Object -First 1
        if (-not $customer) {
            New-UDAlert -Severity 'error' -Text 'This customer does not exist, is deactivated, or you do not maintain its steps.'
            return
        }
        $stepCustomerId = $customer.Id
        $stepCustomerName = $customer.Name

        # One entry per step version, without retired library versions the customer never used.
        $versions = @(Get-SqlWizardAppStepLibrary -CustomerId $stepCustomerId | ForEach-Object -Process {
                $module = $_
                foreach ($step in $module.Steps) {
                    if ($module.Status -ne 'Retired' -or $step.State -ne 'Off') {
                        [pscustomobject]@{ Module = $module; Step = $step; Key = "$($module.ModuleName)|$($step.Name)" }
                    }
                }
            })
        if ($versions.Count -eq 0) {
            New-UDAlert -Severity 'info' -Text 'The step library holds no step yet. An administrator imports step modules under Administration > Step library.'
            return
        }

        $phases = @('PreInstall', 'Cluster', 'Install', 'HighAvailability', 'PostInstall', 'Validate')
        $groups = @($versions | Group-Object -Property Key | ForEach-Object -Process {
                $sorted = @($_.Group | Sort-Object -Property @{ Expression = { [version]$_.Module.Version }; Descending = $true })
                [pscustomobject]@{ Newest = $sorted[0]; Versions = $sorted }
            } | Sort-Object -Property @{ Expression = { [array]::IndexOf($phases, $_.Newest.Step.Phase) } }, @{ Expression = { $_.Newest.Step.Order } }, @{ Expression = { $_.Newest.Step.Name } })



        foreach ($phase in $phases) {
            $phaseGroups = @($groups | Where-Object -FilterScript { $_.Newest.Step.Phase -eq $phase })
            if ($phaseGroups.Count -eq 0) {
                continue
            }
            New-UDTypography -Text $phase.ToUpperInvariant() -Variant 'subtitle2' -Sx @{ color = '#1f3a5f'; mt = 2; mb = 1; letterSpacing = '0.04em' }
            foreach ($group in $phaseGroups) {
                $newest = $group.Newest
                $newestStep = $newest.Step
                $stepLabel = $newestStep.Name
                New-UDCard -Content {
                    New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children {
                        New-UDTypography -Text $stepLabel -Variant 'subtitle1' -Sx @{ fontWeight = 600 }
                        New-UDChip -Label $newest.Module.ModuleName -Size 'small' -Variant 'outlined'
                        New-UDChip -Label $newestStep.OwnerTeam -Size 'small' -Variant 'outlined'
                        New-UDChip -Label "order $($newestStep.Order)" -Size 'small' -Variant 'outlined'
                        New-UDChip -Label $newestStep.Scope -Size 'small' -Variant 'outlined'
                        New-UDButton -Text 'Details' -Variant 'text' -Size 'small' -OnClick {
                            $readme = try { Get-SqlWizardAppStepReadme -StepVersionId $newestStep.Id } catch { '' }
                            Show-UDModal -FullWidth -MaxWidth 'md' -Header { New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Children { New-UDTypography -Text $newestStep.Name -Variant 'h6'; New-UDChip -Label $newestStep.Version -Size 'small' -Color 'primary' -Variant 'outlined' } } -Content {
                                Show-SqlWizardAppStepDetail -Step $newestStep -Readme $readme
                            } -Footer {
                                New-UDButton -Text 'Close' -OnClick { Hide-UDModal }
                            }
                        }
                    }
                    New-UDTypography -Text $newestStep.Description -Variant 'body2' -Sx @{ color = 'text.secondary' }

                    # The usual move to a new version in one click (mockup 5).
                    $inUse = @($group.Versions | Select-Object -Skip 1 | Where-Object -FilterScript { $_.Step.State -eq 'Enabled' })
                    if ($newestStep.State -eq 'Off' -and $newest.Module.Status -ne 'Retired' -and $inUse.Count -gt 0) {
                        $newId = $newestStep.Id
                        $newVersion = $newestStep.Version
                        $oldIds = @($inUse | ForEach-Object -Process { $_.Step.Id })
                        $oldVersions = @($inUse | ForEach-Object -Process { $_.Step.Version }) -join ', '
                        New-UDAlert -Severity 'info' -Dense -Children {
                            New-UDStack -Direction 'row' -Spacing 2 -AlignItems 'center' -Children {
                                New-UDTypography -Text "Version $newVersion is new." -Variant 'body2'
                                New-UDButton -Text "Enable $newVersion, deprecate $oldVersions" -Variant 'contained' -Size 'small' -ShowLoading -OnClick {
                                    try {
                                        $null = Set-SqlWizardAppCustomerStep -CustomerId $stepCustomerId -StepVersionId $newId -State Enabled -Confirm:$false
                                        foreach ($oldId in $oldIds) {
                                            $null = Set-SqlWizardAppCustomerStep -CustomerId $stepCustomerId -StepVersionId $oldId -State Deprecated -Confirm:$false
                                        }
                                        Show-UDToast -Message "$stepLabel $newVersion is enabled and $oldVersions deprecated for $stepCustomerName."
                                    }
                                    catch {
                                        Show-UDToast -Message "$stepLabel was not changed completely: $($_.Exception.Message)" -Duration 12000
                                    }
                                    Sync-UDElement -Id 'customerSteps'
                                }
                                New-UDButton -Text "Enable $newVersion only" -Variant 'outlined' -Size 'small' -ShowLoading -OnClick {
                                    try {
                                        $null = Set-SqlWizardAppCustomerStep -CustomerId $stepCustomerId -StepVersionId $newId -State Enabled -Confirm:$false
                                        Show-UDToast -Message "$stepLabel $newVersion is enabled for $stepCustomerName."
                                    }
                                    catch {
                                        Show-UDToast -Message "$stepLabel $newVersion was not enabled: $($_.Exception.Message)" -Duration 12000
                                    }
                                    Sync-UDElement -Id 'customerSteps'
                                }
                            }
                        }
                    }

                    New-UDTable -Data @($group.Versions | ForEach-Object -Process {
                            [pscustomobject]@{
                                Id            = $_.Step.Id
                                Version       = $_.Step.Version
                                State         = $_.Step.State
                                LibraryStatus = $_.Module.Status
                                UsedBy        = @($_.Step.UsedBy)
                                # Column renders cannot see the variables of the page, so the row carries what its buttons need.
                                CustomerId    = $stepCustomerId
                                CustomerName  = $stepCustomerName
                                StepName      = $stepLabel
                            }
                        }) -Dense -RemoveCard -Columns @(
                        New-UDTableColumn -Property 'Version' -Title 'Version'
                        New-UDTableColumn -Property 'State' -Title 'State' -OnRender {
                            New-UDStack -Direction 'row' -Spacing 1 -Children {
                                New-UDChip -Label $EventData.State -Size 'small' -Color $(switch ($EventData.State) { 'Enabled' { 'primary' } 'Deprecated' { 'warning' } default { 'default' } }) -Variant $(if ($EventData.State -eq 'Off') { 'outlined' } else { 'default' })
                                if ($EventData.LibraryStatus -eq 'Retired') {
                                    New-UDChip -Label 'Retired in the library' -Size 'small' -Variant 'outlined'
                                }
                            }
                        }
                        New-UDTableColumn -Property 'UsedBy' -Title 'Used by' -OnRender {
                            New-UDTypography -Text $(if (@($EventData.UsedBy).Count -gt 0) { @($EventData.UsedBy) -join ', ' } else { '-' }) -Variant 'body2'
                        }
                        New-UDTableColumn -Property 'Id' -Title ' ' -OnRender {
                            $versionId = $EventData.Id
                            $rowCustomerId = $EventData.CustomerId
                            $rowCustomerName = $EventData.CustomerName
                            $versionLabel = "$($EventData.StepName) $($EventData.Version)"
                            $usedBy = @($EventData.UsedBy)
                            $blocked = $usedBy.Count -gt 0
                            $canEnable = $EventData.LibraryStatus -ne 'Retired'
                            New-UDStack -Direction 'row' -Spacing 1 -Children {
                                foreach ($action in @(
                                        @{ State = 'Enabled'; Text = 'Enable'; Show = $EventData.State -ne 'Enabled' -and $canEnable; Blocked = $false }
                                        @{ State = 'Deprecated'; Text = 'Deprecate'; Show = $EventData.State -eq 'Enabled'; Blocked = $false }
                                        @{ State = 'Retired'; Text = 'Retire'; Show = $EventData.State -in 'Enabled', 'Deprecated'; Blocked = $blocked }
                                        @{ State = 'Off'; Text = 'Turn off'; Show = $EventData.State -ne 'Off'; Blocked = $blocked }
                                    )) {
                                    if (-not $action.Show) {
                                        continue
                                    }
                                    $targetState = $action.State
                                    if ($action.Blocked) {
                                        New-UDTooltip -Text "Used by $($usedBy -join ', '). Deprecate it, or save those definitions without it first." -Content {
                                            New-UDButton -Text $action.Text -Variant 'text' -Size 'small' -Disabled
                                        }
                                    }
                                    else {
                                        New-UDButton -Text $action.Text -Variant 'text' -Size 'small' -Color $(if ($targetState -in 'Retired', 'Off') { 'error' } else { 'primary' }) -OnClick {
                                            try {
                                                $null = Set-SqlWizardAppCustomerStep -CustomerId $rowCustomerId -StepVersionId $versionId -State $targetState -Confirm:$false
                                                Show-UDToast -Message "$versionLabel is $targetState for $rowCustomerName."
                                            }
                                            catch {
                                                Show-UDToast -Message "$versionLabel was not changed: $($_.Exception.Message)" -Duration 12000
                                            }
                                            Sync-UDElement -Id 'customerSteps'
                                        }
                                    }
                                }
                            }
                        }
                    )
                }
            }
        }
    }
}
