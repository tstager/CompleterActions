<#
.SYNOPSIS
Calls a completer script block once and reports how long it took, what it returned, and the errors it raised.

.DESCRIPTION
Invokes the script block with $ErrorActionPreference defined as 'Continue' in
its own scope, so the caller's preference, local or global, cannot make a
non-terminating error terminating; a preference set in this module's scope
would not reach a block bound to the global session state. Non-terminating
errors are collected instead of being written, and a terminating error ends
the call and is reported by the message of its innermost exception; for an
error a Stop preference made terminating, that of the error it stopped on. A
break or continue that leaves the block ends the call with no output. Host,
warning, information, and verbose output reach their streams. The stopwatch
runs around the call alone.

.PARAMETER ScriptBlock
The completer script block to call.

.PARAMETER ArgumentList
The arguments the completion engine would pass.

.OUTPUTS
System.Management.Automation.PSCustomObject
Returns ElapsedMilliseconds, Output (the collection the block returned, not
unrolled, or null after a terminating error), Errors (the non-terminating error
records), and TerminatingError (the message, or an empty string).

.EXAMPLE
PS> Invoke-CompleterMeasuredCall -ScriptBlock $completer -ArgumentList @('', $commandAst, 4)

Calls a native completer for an empty word and returns its timing and output.
#>
function Invoke-CompleterMeasuredCall
{
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [scriptblock] $ScriptBlock,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]] $ArgumentList
    )

    $variables = [System.Collections.Generic.List[psvariable]]::new()
    $variables.Add([psvariable]::new('ErrorActionPreference', 'Continue'))
    $stopwatch = [System.Diagnostics.Stopwatch]::new()
    $call = [ordered] @{
        ElapsedMilliseconds = 0.0
        Output              = $null
        Errors              = [System.Collections.Generic.List[object]]::new()
        TerminatingError    = ''
    }

    # The terminating error is caught inside the dot-sourced block: escaping it, it would be added to the caller's
    # -ErrorVariable.
    . {
        $stopwatch.Start()

        try
        {
            # A break or continue in the block ends this one-pass loop instead of a loop of the caller.
            do
            {
                $call.Output = $ScriptBlock.InvokeWithContext($null, $variables, $ArgumentList)
            }
            while ($false)
        }
        catch
        {
            # An error the Stop preference made terminating arrives wrapped; its record holds the error the completer met.
            $failure = $_.Exception.GetBaseException()

            if ($failure -is [System.Management.Automation.ActionPreferenceStopException])
            {
                $failure = $failure.ErrorRecord.Exception.GetBaseException()
            }

            $call.TerminatingError = $failure.Message
        }
        finally
        {
            $stopwatch.Stop()
        }
    } 2>&1 | ForEach-Object { $call.Errors.Add($_) }

    $call.ElapsedMilliseconds = $stopwatch.Elapsed.TotalMilliseconds
    [pscustomobject] $call
}
