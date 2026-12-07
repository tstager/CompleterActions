<#
.SYNOPSIS
Derives the command, word, and cursor the completion engine passes to a completer from a command line.

.DESCRIPTION
Parses InputText as PowerShell, ignoring parse errors as the engine does, and
finds what a tab press at CursorPosition would hand an argument completer.

The command is the innermost command whose extent contains the cursor or that
ends before the cursor with only spaces and tabs after it, so a command nested
in a script block is found with the cursor after it. The element is the
argument element, other than the command name, that starts before the cursor
and ends at or after it; the argument attached to a parameter (-Name:value)
and the item of an array literal (a,b) under the cursor are taken in its
place. The word is what the engine passes for the element: a bare word's
value, with its escapes and quotes removed, a quoted string's value between
plain quotes of its kind, which also closes a quote opened and never closed, a
number or a parameter token as typed, and the empty word when there is no
element, the cursor is on the parameter part of -Name:value or -Name:, or the
cursor follows the comma of an array left open (a,).

A line where the engine calls no argument completer is refused with a message
that names the case: no command at the cursor, as in a comment, the cursor on
the command name, on a variable, splat, bare word with a variable,
parenthesised or subexpression, script block, here-string, or redirection
target, and on an expandable string, which the engine evaluates first.

.PARAMETER InputText
The command line, as typed.

.PARAMETER CursorPosition
The zero-based cursor position in InputText.

.OUTPUTS
System.Management.Automation.PSCustomObject
Returns InputText, CursorPosition, CommandAst (the command found), and
CommandElementValue (the command name's value, or its text when it is not a
literal), Element (the element under the cursor, or null), and WordToComplete.

.EXAMPLE
PS> ConvertTo-CompleterInvocation -InputText 'git checkout ma' -CursorPosition 15

Returns the git command, the element 'ma', and the word 'ma'.
#>
function ConvertTo-CompleterInvocation
{
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $InputText,

        [Parameter(Mandatory)]
        [ValidateRange(0, [int]::MaxValue)]
        [int] $CursorPosition
    )

    $tokens = $null
    $parseErrors = $null
    $scriptAst = [System.Management.Automation.Language.Parser]::ParseInput($InputText, [ref] $tokens, [ref] $parseErrors)

    # A cursor in a comment or at its end finds no command, even in a block comment inside a command's extent.
    if ($tokens | Where-Object { $_.Kind -eq 'Comment' -and $_.Extent.StartOffset -lt $CursorPosition -and $_.Extent.EndOffset -ge $CursorPosition })
    {
        throw "The input text has no command at cursor position $CursorPosition."
    }

    $commandAsts = @($scriptAst.FindAll({ param($ast) $ast -is [System.Management.Automation.Language.CommandAst] }, $true))

    # A command that ends before the cursor with only spaces and tabs after it is nested in any command that contains
    # the cursor, as in 'tool { tool x }' with the cursor before the brace, so the smallest candidate is the innermost.
    $commandAst = $commandAsts |
        Where-Object {
            ($_.Extent.StartOffset -le $CursorPosition -and $_.Extent.EndOffset -ge $CursorPosition) -or
            ($_.Extent.EndOffset -lt $CursorPosition -and $InputText.Substring($_.Extent.EndOffset, $CursorPosition - $_.Extent.EndOffset) -match '\A[ \t]*\z')
        } |
        Sort-Object -Property { $_.Extent.EndOffset - $_.Extent.StartOffset } |
        Select-Object -First 1

    if ($null -eq $commandAst)
    {
        throw "The input text has no command at cursor position $CursorPosition."
    }

    $nameElement = $commandAst.CommandElements[0]

    if ($nameElement.Extent.StartOffset -le $CursorPosition -and $nameElement.Extent.EndOffset -ge $CursorPosition)
    {
        throw "The cursor at position $CursorPosition is on the command name '$($nameElement.Extent.Text)'. Place it in an argument."
    }

    foreach ($redirection in $commandAst.Redirections)
    {
        if ($redirection.Extent.StartOffset -lt $CursorPosition -and $redirection.Extent.EndOffset -ge $CursorPosition)
        {
            $redirectionText = if ($redirection -is [System.Management.Automation.Language.FileRedirectionAst]) { $redirection.Location.Extent.Text } else { $redirection.Extent.Text }

            throw "The cursor at position $CursorPosition is on '$redirectionText', where PowerShell calls no argument completer."
        }
    }

    $element = $commandAst.CommandElements |
        Select-Object -Skip 1 |
        Where-Object { $_.Extent.StartOffset -lt $CursorPosition -and $_.Extent.EndOffset -ge $CursorPosition } |
        Select-Object -First 1

    while ($true)
    {
        if ($element -is [System.Management.Automation.Language.CommandParameterAst] -and $null -ne $element.Argument -and $element.Argument.Extent.StartOffset -lt $CursorPosition)
        {
            $element = $element.Argument
        }
        elseif ($element -is [System.Management.Automation.Language.CommandParameterAst] -and ($null -ne $element.Argument -or $element.Extent.Text.EndsWith(':')))
        {
            # The cursor is in the parameter part of -Name:value or -Name:, where the engine passes the empty word.
            $element = $null
        }
        elseif ($element -is [System.Management.Automation.Language.ArrayLiteralAst])
        {
            $element = $element.Elements |
                Where-Object { $_.Extent.StartOffset -lt $CursorPosition -and $_.Extent.EndOffset -ge $CursorPosition } |
                Select-Object -First 1
        }
        elseif ($element -is [System.Management.Automation.Language.ErrorExpressionAst] -and $element.Extent.EndOffset -eq $CursorPosition -and $element.Extent.Text.EndsWith(','))
        {
            # An array left open after its comma (a,) has no element at the cursor yet.
            $element = $null
        }
        else
        {
            break
        }
    }

    $wordToComplete = if ($null -eq $element)
    {
        ''
    }
    elseif ($element -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $element.StringConstantType -eq 'BareWord')
    {
        $element.Value
    }
    elseif ($element -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $element.StringConstantType -in 'SingleQuoted', 'DoubleQuoted')
    {
        # The engine quotes the value with a plain quote of the string's kind, which also closes a string left open.
        $quote = if ($element.StringConstantType -eq 'SingleQuoted') { "'" } else { '"' }
        $quote + $element.Value + $quote
    }
    elseif ($element -is [System.Management.Automation.Language.ConstantExpressionAst] -and $element -isnot [System.Management.Automation.Language.StringConstantExpressionAst])
    {
        $element.Extent.Text
    }
    elseif ($element -is [System.Management.Automation.Language.CommandParameterAst])
    {
        $element.Extent.Text
    }
    elseif ($element -is [System.Management.Automation.Language.ExpandableStringExpressionAst] -and $element.StringConstantType -ne 'BareWord')
    {
        throw "The cursor at position $CursorPosition is on the expandable string '$($element.Extent.Text)', which PowerShell evaluates before it calls the completer. Give the evaluated text instead."
    }
    else
    {
        throw "The cursor at position $CursorPosition is on '$($element.Extent.Text)', where PowerShell calls no argument completer."
    }

    [pscustomobject] [ordered] @{
        InputText           = $InputText
        CursorPosition      = $CursorPosition
        CommandAst          = $commandAst
        CommandElementValue = if ($nameElement -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $nameElement.Value } else { $nameElement.Extent.Text }
        Element             = $element
        WordToComplete      = $wordToComplete
    }
}
