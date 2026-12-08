<#
.SYNOPSIS
Builds the fake bound parameters the completion engine passes to a parameter completer.

.DESCRIPTION
Binds the command statically, resolving it in the session, and keeps each
bound parameter whose argument evaluates without running code: a constant,
$true, $false, $null, or an array of these, with that value, and a bare switch
as $true. A parameter whose argument is a variable, an expression, or anything
else that would run code is left out; the engine evaluates some of those.

The static binder throws when it records two equal binding errors, as for two
parameters given no argument or one positional argument given twice, which the
engine's binder tolerates; such a line gives an empty table.

The static binder leaves out a switch given as -Name:$false, which the engine
passes as $false, so each such argument is bound again as $true to learn which
parameter it names.

.PARAMETER CommandAst
The command whose parameters are bound.

.OUTPUTS
System.Collections.Hashtable
Returns the parameter names and their values.

.EXAMPLE
PS> Get-CompleterFakeBoundParameter -CommandAst $invocation.CommandAst

Returns @{ Other = 5; Flag = $true } for 'Invoke-Tool -Other 5 -Flag -Name a'.
#>
function Get-CompleterFakeBoundParameter
{
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [System.Management.Automation.Language.CommandAst] $CommandAst
    )

    $fakeBoundParameters = @{}

    try
    {
        $bindingResult = [System.Management.Automation.Language.StaticParameterBinder]::BindCommand($CommandAst, $true)
    }
    catch
    {
        return $fakeBoundParameters
    }

    foreach ($binding in $bindingResult.BoundParameters.GetEnumerator())
    {
        if ($null -eq $binding.Value.Value)
        {
            $fakeBoundParameters[$binding.Key] = $true
            continue
        }

        try
        {
            $fakeBoundParameters[$binding.Key] = $binding.Value.Value.SafeGetValue()
        }
        catch
        {
            continue
        }
    }

    $falseArguments = @(
        $CommandAst.CommandElements |
            Where-Object { $_ -is [System.Management.Automation.Language.CommandParameterAst] -and $null -ne $_.Argument -and $_.Argument.Extent.Text -eq '$false' } |
            ForEach-Object { $_.Argument.Extent.StartOffset - $CommandAst.Extent.StartOffset }
    )

    if ($falseArguments.Count -gt 0)
    {
        # '$true ' has the length of '$false', so every offset stays where it was.
        $trueText = $CommandAst.Extent.Text

        foreach ($offset in $falseArguments)
        {
            $trueText = $trueText.Remove($offset, 6).Insert($offset, '$true ')
        }

        $tokens = $null
        $parseErrors = $null
        $trueCommandAst = [System.Management.Automation.Language.Parser]::ParseInput($trueText, [ref] $tokens, [ref] $parseErrors).Find({ param($ast) $ast -is [System.Management.Automation.Language.CommandAst] }, $true)

        foreach ($binding in [System.Management.Automation.Language.StaticParameterBinder]::BindCommand($trueCommandAst, $true).BoundParameters.GetEnumerator())
        {
            if ($null -ne $binding.Value.Value -and $falseArguments -contains $binding.Value.Value.Extent.StartOffset)
            {
                $fakeBoundParameters[$binding.Key] = $false
            }
        }
    }

    $fakeBoundParameters
}
