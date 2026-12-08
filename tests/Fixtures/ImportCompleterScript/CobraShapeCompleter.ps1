# Sample completer in the shape cobra generates (gh, kubectl, docker): the completer
# block is kept in a typed variable, calls two helper functions, and is registered with
# -CommandName alone, which the engine stores as a native completer. The strict grammar
# refuses it; the trusted tier imports it as one native record.

function __cobrafixture_candidates
{
    param(
        [string] $Prefix
    )

    foreach ($candidate in 'alpha', 'beta gamma', 'beta-two')
    {
        if ($candidate -like "$Prefix*")
        {
            $candidate
        }
    }
}

filter __cobrafixture_escapeStringWithSpecialChars
{
    $_ -replace '\s|#|@|\$|;|,|''|\{|\}|\(|\)|"|`|\||<|>|&', '`$&'
}

[scriptblock] ${__cobrafixtureCompleterBlock} = {
    param(
        $WordToComplete,
        $CommandAst,
        $CursorPosition
    )

    $null = $CommandAst, $CursorPosition

    foreach ($candidate in __cobrafixture_candidates -Prefix $WordToComplete)
    {
        $completion = $candidate | __cobrafixture_escapeStringWithSpecialChars
        [System.Management.Automation.CompletionResult]::new($completion, $candidate, 'ParameterValue', $candidate)
    }
}

Register-ArgumentCompleter -CommandName 'cobrafixture' -ScriptBlock ${__cobrafixtureCompleterBlock}
