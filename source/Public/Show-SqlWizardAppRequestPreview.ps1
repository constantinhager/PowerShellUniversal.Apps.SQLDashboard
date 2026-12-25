function Show-SqlWizardAppRequestPreview {
    <#
    .SYNOPSIS
        Draws requests.md as formatted Markdown for the preview of step 10.

    .DESCRIPTION
        Draws the prerequisites/requests.md that the next package carries for
        the modal of step 10 (plan P46) as formatted Markdown, made safe with
        ConvertTo-SqlWizardSafeMarkdown because it holds the request templates
        of custom steps. The preview is read-only: the file is part of the
        package's hashed content, so a change belongs in the definition or the
        step. The function exists so that click handlers, which PowerShell
        Universal runs in another runspace, can reach it as a module command.

    .PARAMETER Markdown
        Text of requests.md from the RequestsMarkdown of Get-SqlWizardAppReview.

    .EXAMPLE
        Show-SqlWizardAppRequestPreview -Markdown (Get-SqlWizardAppReview -DefinitionId $DefinitionId).RequestsMarkdown

        Draws the requests of the draft as formatted Markdown.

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

    # The owner wants only the rendered view (2026-12-25).
    $safeMarkdown = ConvertTo-SqlWizardSafeMarkdown -Markdown $Markdown
    New-UDElement -Tag 'div' -Attributes @{ style = @{ border = '1px solid #e3e6eb'; borderRadius = '6px'; padding = '4px 16px'; background = '#fafbfc'; maxHeight = '65vh'; overflowY = 'auto' } } -Content {
        New-UDMarkdown -Children $safeMarkdown
    }
}
