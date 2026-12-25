function Show-SqlWizardAppRequestPreview {
    <#
    .SYNOPSIS
        Draws requests.md in a Preview tab and a read-only Markdown editor tab.

    .DESCRIPTION
        Draws the prerequisites/requests.md that the next package carries for
        the modal of step 10 (plan P46): the tab Preview renders it as
        formatted Markdown, made safe with ConvertTo-SqlWizardSafeMarkdown
        because it holds the request templates of custom steps, and the tab
        Markdown shows the source in the code editor with Markdown
        highlighting. The editor is read-only: the file is part of the
        package's hashed content, so a change belongs in the definition or the
        step, not in the file. The function exists so that click handlers,
        which PowerShell Universal runs in another runspace, can reach it as a
        module command.

    .PARAMETER Markdown
        Text of requests.md from the RequestsMarkdown of Get-SqlWizardAppReview.

    .EXAMPLE
        Show-SqlWizardAppRequestPreview -Markdown (Get-SqlWizardAppReview -DefinitionId $DefinitionId).RequestsMarkdown

        Draws the two tabs with the requests of the draft.

    .OUTPUTS
        System.Object
    #>
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Markdown
    )

    $safeMarkdown = ConvertTo-SqlWizardSafeMarkdown -Markdown $Markdown
    New-UDTabs -Tabs {
        New-UDTab -Text 'Preview' -Content {
            New-UDElement -Tag 'div' -Attributes @{ style = @{ border = '1px solid #e3e6eb'; borderRadius = '6px'; padding = '4px 16px'; background = '#fafbfc'; maxHeight = '60vh'; overflowY = 'auto' } } -Content {
                New-UDMarkdown -Children $safeMarkdown
            }
        }
        New-UDTab -Text 'Markdown' -Content {
            New-UDCodeEditor -Language 'markdown' -Code $Markdown -ReadOnly -Height '60vh' -HideMiniMap
        }
    }
}
