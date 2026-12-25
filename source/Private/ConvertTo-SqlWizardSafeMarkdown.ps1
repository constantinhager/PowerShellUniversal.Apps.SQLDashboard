function ConvertTo-SqlWizardSafeMarkdown {
    <#
    .SYNOPSIS
        Makes Markdown from a third party safe to render.

    .DESCRIPTION
        Escapes HTML outside code, turns images into their text, and drops
        links with a script scheme (javascript, vbscript, data), so the text
        cannot add markup or load anything when New-UDMarkdown renders it.
        Code spans and fenced code blocks stay as written. Used for step
        READMEs and for requests.md, which holds the request templates of
        custom steps.

    .PARAMETER Markdown
        Markdown text to render; empty text gives an empty string.

    .EXAMPLE
        New-UDMarkdown -Children (ConvertTo-SqlWizardSafeMarkdown -Markdown $readme)

        Renders a step README without its HTML, images, or script links.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]
        $Markdown
    )

    $parts = [regex]::Split($Markdown, '(?s)(```.*?```|`[^`\r\n]*`)')
    $safe = foreach ($part in $parts) {
        if ($part.StartsWith('`')) {
            $part
        }
        else {
            $text = $part.Replace('<', '&lt;')
            $text = [regex]::Replace($text, '!\[([^\]]*)\]\([^)]*\)', '$1')
            [regex]::Replace($text, '(?i)\]\(\s*(javascript|vbscript|data):(?:[^()]|\([^()]*\))*\)', ']()')
        }
    }
    $safe -join ''
}
