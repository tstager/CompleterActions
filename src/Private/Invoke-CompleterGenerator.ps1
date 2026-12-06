<#
.SYNOPSIS
Runs a generator once and returns the script it printed.

.DESCRIPTION
Runs the program with Invoke-CompleterHelpProcess, as the help probe does: no
shell or window, standard input closed at once, the temporary directory as
the working directory, NO_COLOR=1, each stream read up to 1 MiB, and the help
probe's deadline, $script:CompleterHelpProbeTimeoutSeconds. Standard output is
decoded with ConvertFrom-CompleterHelpOutput.

Unlike the probe, the run fails when the program could not be started, was
still running at the deadline, left a process holding its output, exited with
a code other than 0, wrote more than 1048576 bytes to standard output, or wrote
only blank text there. Each failure throws its text, which names the program
path and the arguments joined with single spaces. Standard error is never the
script. When the run fails on the exit code or on blank output and standard
error is not blank, the text ends with ' It wrote: ' and the excerpt.

The excerpt is the first three non-blank lines of standard error, as written,
joined with ' / ', and cut to 500 characters, or to 499 when the 500th would
split a surrogate pair. When the run succeeds and standard error is not blank,
it writes one warning, '<path> <arguments>' wrote to standard error: and the
excerpt, and returns the record.

.PARAMETER Application
The record Resolve-CompleterGeneratorApplication returned.

.PARAMETER Arguments
The arguments, each passed as one argument without shell parsing.

.OUTPUTS
CompleterActions.CompleterGeneratorRun
Returns a record with Text (the decoded standard output), ExitCode, Bytes (the
length of standard output in bytes), and ElapsedMilliseconds.
#>
function Invoke-CompleterGenerator
{
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [psobject] $Application,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]] $Arguments
    )

    $path = $Application.Path
    $commandLine = (@($path) + $Arguments) -join ' '
    $result = Invoke-CompleterHelpProcess -FilePath $path -ArgumentList $Arguments -TimeoutSeconds $script:CompleterHelpProbeTimeoutSeconds

    switch ($result.Status)
    {
        'StartFailed'
        {
            throw "'$path' could not be started: $($result.StartError)"
        }
        'TimedOut'
        {
            $limit = $script:CompleterHelpProbeTimeoutSeconds.ToString([System.Globalization.CultureInfo]::InvariantCulture)
            throw "'$commandLine' did not exit within $limit seconds and was stopped."
        }
        'HeldOutput'
        {
            throw "'$commandLine' exited but left a process holding its output."
        }
    }

    $excerpt = $null
    $errorText = ConvertFrom-CompleterHelpOutput -Bytes $result.StandardError
    if (-not [string]::IsNullOrWhiteSpace($errorText))
    {
        $lines = @($errorText -split '\r\n|\r|\n' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 3)
        $excerpt = $lines -join ' / '
        if ($excerpt.Length -gt 500)
        {
            $length = if ([char]::IsHighSurrogate($excerpt[499])) { 499 } else { 500 }
            $excerpt = $excerpt.Substring(0, $length)
        }
    }

    $wrote = if ($null -eq $excerpt) { '' } else { " It wrote: $excerpt" }

    if ($result.ExitCode -ne 0)
    {
        throw "'$commandLine' exited with code $($result.ExitCode).$wrote"
    }

    if ($result.StandardOutputTruncated)
    {
        throw "'$commandLine' wrote more than 1048576 bytes to standard output, the limit for a generator."
    }

    $text = ConvertFrom-CompleterHelpOutput -Bytes $result.StandardOutput
    if ([string]::IsNullOrWhiteSpace($text))
    {
        throw "'$commandLine' wrote no script to standard output.$wrote"
    }

    if ($null -ne $excerpt)
    {
        Write-Warning -Message "'$commandLine' wrote to standard error: $excerpt"
    }

    [pscustomobject] [ordered] @{
        PSTypeName          = 'CompleterActions.CompleterGeneratorRun'
        Text                = $text
        ExitCode            = $result.ExitCode
        Bytes               = $result.StandardOutput.Length
        ElapsedMilliseconds = $result.ElapsedMilliseconds
    }
}
