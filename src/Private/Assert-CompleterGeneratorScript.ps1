<#
.SYNOPSIS
Throws when the text a generator printed may not run.

.DESCRIPTION
Parses the text once and runs four checks, in this order, before any of it
runs. The text is refused when it has parse errors; when it defines a function
or filter named TabExpansion or TabExpansion2, scope-qualified or not; when it
defines a function or filter with global:; and when it calls neither
Register-ArgumentCompleter nor Invoke-Expression (or iex) by those unqualified
names. Definitions and calls are found anywhere in the text, nested ones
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

    $definitions = @($ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Parent -isnot [System.Management.Automation.Language.FunctionMemberAst] }, $true))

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
}
