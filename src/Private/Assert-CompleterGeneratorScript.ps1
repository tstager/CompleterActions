<#
.SYNOPSIS
Throws when the text a generator printed may not run.

.DESCRIPTION
Parses the text once and runs five checks, in this order, before any of it
runs. The text is refused when it has parse errors; when it defines a function
or filter named TabExpansion or TabExpansion2, scope-qualified or not; when it
defines a function or filter with global:; when it calls neither
Register-ArgumentCompleter nor Invoke-Expression (or iex) by those unqualified
names; and when it holds a break or continue whose label no loop or switch
enclosing it in the text defines, or whose label is not a literal name, which
would end or skip a loop outside the script without an error. A loop encloses
a statement in its body, not in its header, and a switch anywhere but in its
condition, as only there does the engine take the jump. Definitions,
calls, and labeled statements are found anywhere in the text, nested ones
included; a class constructor or method is not a function. The strict grammar
is not applied. A text that passes returns without output.

.PARAMETER Text
The decoded standard output of the generator.

.OUTPUTS
None
#>
function Assert-CompleterGeneratorScript
{
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [string] $Text
    )

    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($Text, [ref] $tokens, [ref] $parseErrors)

    if ($parseErrors.Count -gt 0)
    {
        $first = $parseErrors[0]
        throw "The output of the generator is not a PowerShell script: $($parseErrors.Count) parse errors, the first at line $($first.Extent.StartLineNumber), column $($first.Extent.StartColumnNumber): $($first.Message)"
    }

    # One walk finds the definitions and the labeled break and continue statements, as each walk of a large
    # script is the costly part of these checks.
    $nodes = @(
        $ast.FindAll({
                param($node)

                ($node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Parent -isnot [System.Management.Automation.Language.FunctionMemberAst]) -or
                (($node -is [System.Management.Automation.Language.BreakStatementAst] -or $node -is [System.Management.Automation.Language.ContinueStatementAst]) -and $null -ne $node.Label)
            }, $true)
    )
    $definitions = @($nodes | Where-Object { $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] })
    $jumps = @($nodes | Where-Object { $_ -isnot [System.Management.Automation.Language.FunctionDefinitionAst] })

    foreach ($definition in $definitions)
    {
        $name = $definition.Name -replace '^(?:global|local|private|script):', ''
        if ($name -in 'TabExpansion', 'TabExpansion2')
        {
            throw "The output of the generator defines the function '$name', which would replace PowerShell's completion entry point."
        }
    }

    foreach ($definition in $definitions)
    {
        if ($definition.Name -match '^global:')
        {
            throw "The output of the generator defines the global function '$($definition.Name -replace '^global:', '')'."
        }
    }

    $call = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -in 'Register-ArgumentCompleter', 'Invoke-Expression', 'iex' }, $true)
    if ($null -eq $call)
    {
        throw 'The output of the generator calls neither Register-ArgumentCompleter nor Invoke-Expression, so it registers no completer.'
    }

    foreach ($jump in $jumps)
    {
        # A loop takes the jump only from its body, and a switch from anything but its condition: a jump in a loop's
        # header, or in a switch's condition, leaves the statement. Labels match ordinally ignoring case, as the engine
        # matches them.
        $loop = $null
        if ($jump.Label -is [System.Management.Automation.Language.StringConstantExpressionAst])
        {
            $child = $jump
            $loop = $jump.Parent
            while ($null -ne $loop)
            {
                if ($loop -is [System.Management.Automation.Language.LabeledStatementAst] -and [string]::Equals($loop.Label, $jump.Label.Value, [System.StringComparison]::OrdinalIgnoreCase))
                {
                    $takesJump = if ($loop -is [System.Management.Automation.Language.SwitchStatementAst]) { -not [object]::ReferenceEquals($child, $loop.Condition) } else { [object]::ReferenceEquals($child, $loop.Body) }
                    if ($takesJump)
                    {
                        break
                    }
                }

                $child = $loop
                $loop = $loop.Parent
            }
        }

        if ($null -eq $loop)
        {
            throw "The output of the generator contains '$($jump.Extent.Text)', whose label no enclosing loop in the text defines, so it would end a loop outside the script."
        }
    }
}
