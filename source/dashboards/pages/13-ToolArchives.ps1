New-UDPage -Name 'Tool archives' -Url '/tool-archives' -Role 'Administrator' -Content {
    New-UDCard -Content {
        New-UDTypography -Text 'Tool archives' -Variant 'h5'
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
