New-UDPage -Name 'Software' -Url '/software' -Role 'Administrator' -Content {
    New-UDCard -Content {
        New-UDTypography -Text 'SQL Server Management Studio' -Variant 'h5'
        New-UDTypography -Text 'Step 8 of the wizard can install SSMS 22 on the nodes. The nodes have no internet, so they install from an offline layout on the customer''s media share, and every package records the version required here: the ManagementStudio step installs or updates to it, and every run reports the SSMS version of each node and whether it is older. Packages generated earlier keep their version. The current version of Microsoft''s release channel is asked from the PSU host at most once an hour.' -Variant 'body2' -GutterBottom -Sx @{ color = 'text.secondary' }

        New-UDDynamic -Id 'ssmsRequirement' -Content {
            $ssms = Get-SqlWizardAppSsmsVersion -CheckMicrosoft
            New-UDStack -Direction 'row' -Spacing 2 -AlignItems 'center' -Content {
                New-UDTypography -Text "Required: $(if ($ssms.RequiredVersion) { "SSMS $($ssms.RequiredVersion), set by $($ssms.ChangedBy) on $($ssms.ChangedAt.ToLocalTime().ToString('yyyy-MM-dd'))" } else { 'not set' })" -Variant 'body1'
                switch ($ssms.Status) {
                    'Current' { New-UDChip -Label "Current: Microsoft has $($ssms.LatestVersion)" -Size 'small' -Color 'success' }
                    'Newer' { New-UDChip -Label "Newer: Microsoft has $($ssms.LatestVersion)" -Size 'small' -Color 'info' }
                    'NotSet' { New-UDChip -Label "Microsoft has $($ssms.LatestVersion)" -Size 'small' -Color 'warning' }
                    default {
                        New-UDTooltip -Text ([string]$ssms.LatestError) -Content {
                            New-UDChip -Label 'Not checked' -Size 'small' -Variant 'outlined'
                        }
                    }
                }
            }
            New-UDElement -Tag 'div' -Attributes @{ style = @{ marginTop = '16px' } } -Content {
                New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Content {
                    if ($ssms.LatestVersion -and $ssms.Status -ne 'Current') {
                        $latestVersion = $ssms.LatestVersion
                        New-UDButton -Text "Require $latestVersion" -Variant 'contained' -Size 'small' -ShowLoading -OnClick {
                            try {
                                $saved = Set-SqlWizardAppSsmsVersion -Version $latestVersion -Confirm:$false
                                Show-UDToast -Message "Packages generated from now on require SSMS $($saved.Version); refresh the layouts on the media shares."
                                Sync-UDElement -Id 'ssmsRequirement'
                            }
                            catch {
                                Show-UDToast -Message "The required SSMS version was not changed: $($_.Exception.Message)" -Duration 12000
                            }
                        }
                    }
                    New-UDTextbox -Id 'ssmsRequiredVersion' -Label 'Version' -Placeholder '22.13.2' -Value $ssms.RequiredVersion
                    New-UDButton -Text 'Set' -Variant 'outlined' -Size 'small' -ShowLoading -OnClick {
                        try {
                            $saved = Set-SqlWizardAppSsmsVersion -Version ([string](Get-UDElement -Id 'ssmsRequiredVersion').value) -Confirm:$false
                            Show-UDToast -Message "Packages generated from now on require SSMS $($saved.Version)."
                            Sync-UDElement -Id 'ssmsRequirement'
                        }
                        catch {
                            Show-UDToast -Message "The required SSMS version was not changed: $($_.Exception.Message)" -Duration 12000
                        }
                    }
                }
            }
        }

        New-UDTypography -Text 'Offline layout' -Variant 'subtitle2' -Sx @{ mt = 3 }
        New-UDTypography -Text 'On a machine with internet, download the bootstrapper of the required version (https://aka.ms/ssms/22/release/vs_SSMS.exe is always the current one), then create or refresh the layout in the folder the definition names as SSMS layout: vs_SSMS.exe --layout \\fileserver\media\SSMS --lang en-US. A refreshed layout keeps its path. The nodes read it as their computer account, so Domain Computers need read access. A layout older than the required version stops the run before setup.' -Variant 'body2' -Sx @{ color = 'text.secondary' }
    }

    New-UDCard -Sx @{ mt = 2 } -Content {
        New-UDTypography -Text 'Community tools' -Variant 'h5'
        New-UDTypography -Text 'Step 8 of the wizard offers three community tools. Every package carries the archive of each tool its definition chooses, so the run host installs them without internet; a chosen tool without an archive stops Generate. Download an archive from GitHub on the PSU host, or upload the GitHub download (Code > Download ZIP, or a release zip) when the PSU host has no internet. Packages generated earlier keep the archive they carry. The GitHub column compares each archive with the newest version of the tool on GitHub, asked from the PSU host at most once an hour; Download from GitHub takes the newest version.' -Variant 'body2' -GutterBottom -Sx @{ color = 'text.secondary' }

        New-UDDynamic -Id 'toolArchiveTable' -Content {
            $archives = @(Get-SqlWizardAppToolArchive -CheckGitHub | ForEach-Object -Process {
                    [pscustomobject]@{
                        Name      = $_.Name
                        Label     = $_.Label
                        State     = if ($_.Present) { 'Present' } else { 'Missing' }
                        Updated   = if ($_.Present) { $_.Updated.ToString('yyyy-MM-dd HH:mm') } else { '' }
                        Size      = if ($_.Present) { "$($_.SizeKB) KB" } else { '' }
                        Sha256    = if ($_.Present) { $_.Sha256.Substring(0, 12) } else { '' }
                        SourceUrl = $_.SourceUrl
                        GitHub    = $_.GitHubStatus
                        Latest    = if ($_.LatestDate) { $_.LatestDate.ToLocalTime().ToString('yyyy-MM-dd') } else { '' }
                        Commit    = if ($_.Commit) { $_.Commit.Substring(0, 7) } else { '' }
                        Compare   = $_.CompareUrl
                        Problem   = $_.GitHubError
                        # The action column needs a property of its own: PSU keys table columns by property.
                        Action    = $_.Name
                    }
                })

            New-UDTable -Data $archives -Dense -RemoveCard -Columns @(
                New-UDTableColumn -Property 'Label' -Title 'Tool' -OnRender {
                    New-UDLink -Text $EventData.Label -Url $EventData.SourceUrl -OpenInNewWindow
                }
                New-UDTableColumn -Property 'State' -Title 'Archive' -OnRender {
                    New-UDChip -Label $EventData.State -Size 'small' -Color $(if ($EventData.State -eq 'Present') { 'success' } else { 'warning' })
                }
                New-UDTableColumn -Property 'Updated' -Title 'Stored'
                New-UDTableColumn -Property 'Size' -Title 'Size'
                New-UDTableColumn -Property 'Sha256' -Title 'SHA-256'
                New-UDTableColumn -Property 'GitHub' -Title 'GitHub' -OnRender {
                    switch ($EventData.GitHub) {
                        'Current' {
                            New-UDTooltip -Text "The archive holds commit $($EventData.Commit), the newest of the branch ($($EventData.Latest))." -Content {
                                New-UDChip -Label 'Current' -Size 'small' -Color 'success'
                            }
                        }
                        'Newer' {
                            New-UDStack -Direction 'row' -Spacing 1 -AlignItems 'center' -Content {
                                New-UDChip -Label "Newer from $($EventData.Latest)" -Size 'small' -Color 'info'
                                New-UDLink -Text 'What changed' -Url $EventData.Compare -OpenInNewWindow
                            }
                        }
                        'Unknown' {
                            New-UDTooltip -Text "The archive does not name its commit, as an archive packed again; the newest version on GitHub is from $($EventData.Latest). Download from GitHub to know where you stand." -Content {
                                New-UDChip -Label 'Unknown' -Size 'small'
                            }
                        }
                        'Missing' {
                            New-UDTypography -Text "Newest from $($EventData.Latest)" -Variant 'body2'
                        }
                        default {
                            New-UDTooltip -Text ([string]$EventData.Problem) -Content {
                                New-UDChip -Label 'Not checked' -Size 'small' -Variant 'outlined'
                            }
                        }
                    }
                }
                New-UDTableColumn -Property 'Action' -Title ' ' -OnRender {
                    $toolName = $EventData.Name
                    $toolLabel = $EventData.Label
                    New-UDStack -Direction 'row' -Spacing 1 -Content {
                        New-UDButton -Text 'Download from GitHub' -Variant 'outlined' -Size 'small' -ShowLoading -OnClick {
                            try {
                                $stored = Save-SqlWizardAppToolArchive -Name $toolName -FromGitHub -Confirm:$false
                                Show-UDToast -Message "Stored the $toolLabel archive ($($stored.SizeKB) KB)."
                                Sync-UDElement -Id 'toolArchiveTable'
                            }
                            catch {
                                Show-UDToast -Message "The $toolLabel archive was not stored: $($_.Exception.Message)" -Duration 12000
                            }
                        }
                        New-UDUpload -Id "toolArchiveUpload-$toolName" -Text 'Upload zip' -Accept '.zip' -HideUploadedFileName -OnUpload {
                            # PSU saves the upload to a temporary file; the base64 body is the fallback when it does not.
                            $uploadPath = [string]$EventData.FileName
                            $decoded = $null
                            try {
                                if (-not $uploadPath -or -not (Test-Path -LiteralPath $uploadPath -PathType Leaf)) {
                                    $decoded = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "SqlWizardUpload-$([guid]::NewGuid().ToString('N')).zip"
                                    [System.IO.File]::WriteAllBytes($decoded, [System.Convert]::FromBase64String(($Body | ConvertFrom-Json).data))
                                    $uploadPath = $decoded
                                }
                                $stored = Save-SqlWizardAppToolArchive -Name $toolName -Path $uploadPath -Confirm:$false
                                Show-UDToast -Message "Stored the uploaded $toolLabel archive ($($stored.SizeKB) KB)."
                                Sync-UDElement -Id 'toolArchiveTable'
                            }
                            catch {
                                Show-UDToast -Message "The $toolLabel archive was not stored: $($_.Exception.Message)" -Duration 12000
                            }
                            finally {
                                if ($decoded) {
                                    Remove-Item -LiteralPath $decoded -Force -ErrorAction SilentlyContinue
                                }
                            }
                        }
                    }
                }
            )
        }
    }
}
