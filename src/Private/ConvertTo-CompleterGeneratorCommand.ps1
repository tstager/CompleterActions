<#
.SYNOPSIS
Splits a generator string into the program and its arguments.

.DESCRIPTION
Parses the string as PowerShell. It must be one command, with or without the
call operator &, whose elements are all literal: a bare word or a quoted string
with no variable or subexpression passes its value, a number passes its text,
and a parameter token without an attached argument passes its text. The first
element is the program. Nothing is expanded, so ~ and wildcards reach the
program as written. Nothing is run.

Anything else throws one message: the rule, then the reason, naming the text.
The reasons are an empty string, a parse error, more than one statement,
anything that is not one command, a pipeline, a trailing &, the dot operator,
a redirection, the stop-parsing token --%, a variable, a subexpression, an
expandable string, an array, an attached argument, an empty program name, and
any other element that is not a literal.

.PARAMETER Generator
The generator string as the user gave it.

.OUTPUTS
CompleterActions.CompleterGeneratorCommand
Returns a record with Program (the first element's value) and Arguments (the
values of the other elements, in order).
#>
function ConvertTo-CompleterGeneratorCommand
{
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $Generator
    )

    $rule = "The generator must be one program followed by literal arguments, such as 'rustup completions powershell'."

    if ([string]::IsNullOrWhiteSpace($Generator))
    {
        throw "$rule The string is empty."
    }

    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($Generator, [ref] $tokens, [ref] $parseErrors)

    if ($parseErrors.Count -gt 0)
    {
        throw "$rule '$Generator' does not parse: $($parseErrors[0].Message)"
    }

    $endBlock = $ast.EndBlock
    $plain = $null -ne $endBlock -and $endBlock.Unnamed -and $null -eq $endBlock.Traps -and $null -eq $ast.ParamBlock -and $ast.UsingStatements.Count -eq 0

    if ($plain -and $endBlock.Statements.Count -gt 1)
    {
        throw "$rule '$Generator' holds more than one statement."
    }

    $pipeline = if ($plain -and $endBlock.Statements.Count -eq 1) { $endBlock.Statements[0] }
    if ($pipeline -isnot [System.Management.Automation.Language.PipelineAst])
    {
        throw "$rule '$Generator' is not a command."
    }

    if ($pipeline.PipelineElements.Count -gt 1)
    {
        throw "$rule '$Generator' is a pipeline."
    }

    if ($pipeline.Background)
    {
        throw "$rule '$Generator' ends with &, which would run it as a background job."
    }

    $command = $pipeline.PipelineElements[0]
    if ($command -isnot [System.Management.Automation.Language.CommandAst])
    {
        throw "$rule '$Generator' is not a command."
    }

    if ($command.InvocationOperator -eq [System.Management.Automation.Language.TokenKind]::Dot)
    {
        throw "$rule '$Generator' uses the dot operator."
    }

    if ($command.Redirections.Count -gt 0)
    {
        throw "$rule '$($command.Redirections[0].Extent.Text)' is a redirection."
    }

    $values = @(
        foreach ($element in $command.CommandElements)
        {
            $text = $element.Extent.Text

            if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst])
            {
                if ($element.StringConstantType -eq [System.Management.Automation.Language.StringConstantType]::BareWord -and $text -ceq '--%')
                {
                    throw "$rule '--%' is the stop-parsing token."
                }

                $element.Value
            }
            elseif ($element -is [System.Management.Automation.Language.ConstantExpressionAst])
            {
                $text
            }
            elseif ($element -is [System.Management.Automation.Language.CommandParameterAst])
            {
                if ($null -ne $element.Argument)
                {
                    throw "$rule '$text' is a parameter with an attached argument."
                }

                $text
            }
            elseif ($element -is [System.Management.Automation.Language.VariableExpressionAst])
            {
                throw "$rule '$text' is a variable."
            }
            elseif ($element -is [System.Management.Automation.Language.SubExpressionAst])
            {
                throw "$rule '$text' is a subexpression."
            }
            elseif ($element -is [System.Management.Automation.Language.ExpandableStringExpressionAst])
            {
                throw "$rule '$text' is an expandable string."
            }
            elseif ($element -is [System.Management.Automation.Language.ArrayExpressionAst] -or $element -is [System.Management.Automation.Language.ArrayLiteralAst])
            {
                throw "$rule '$text' is an array."
            }
            else
            {
                throw "$rule '$text' is not a literal."
            }
        }
    )

    if ($values[0].Length -eq 0)
    {
        throw "$rule The program name in '$Generator' is empty."
    }

    [pscustomobject] [ordered] @{
        PSTypeName = 'CompleterActions.CompleterGeneratorCommand'
        Program    = $values[0]
        Arguments  = [string[]] @($values | Select-Object -Skip 1)
    }
}
