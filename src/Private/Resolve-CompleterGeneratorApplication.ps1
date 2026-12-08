<#
.SYNOPSIS
Resolves the program of a generator and throws when it may not run.

.DESCRIPTION
Resolves the name as the help probe does, with
Resolve-CompleterHelpProbeApplication: the first application of that name,
matched literally, so no function, alias, or script of that name is chosen;
on Windows only a console .exe, or an app execution alias whose target is one.
A full path resolves too. Nothing is run.

Throws the not-found text when nothing resolves, and the not-run text with the
resolver's reason alone, without the help probe's advice to pass -HelpText,
when the file resolves but may not run.

.PARAMETER Name
The program as the generator string gives it.

.OUTPUTS
CompleterActions.CompleterHelpProbeApplication
Returns the resolver's record of an application that may run.
#>
function Resolve-CompleterGeneratorApplication
{
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string] $Name
    )

    $application = Resolve-CompleterHelpProbeApplication -Name $Name

    if ($null -eq $application.Path)
    {
        throw "The program '$Name' was not found as an application."
    }

    if (-not $application.CanRun)
    {
        throw "'$($application.Path)' was not run: $($application.Reason)."
    }

    $application
}
