# A fake generator that prints a hand-written completion script in the shape a tool prints, run as
# & '<pwsh>' -NoProfile -File '<this file>' <shape> '<marker path>' <arguments>. The marker records the
# arguments after the marker path, the working directory, NO_COLOR, and what standard input held; an empty
# marker path writes none. The shapes:
#   clap    an inline -Native block for clapdemo under using namespace
#   cobra   the block in a typed variable, two helpers, and no -Native, for cobrademo
#   just    a first stage that sets CAJUSTDEMO_COMPLETE, pipes this fixture's second stage for justdemo to
#           Invoke-Expression, and removes the variable; with the argument fail the second stage throws
#   typer   Import-Module PSReadLine and Set-PSReadLineKeyHandler before the registration for typerdemo
#   cademo  natives for cademo and cademo2, a parameter completer for cademo -Mode, one for -Shared of every
#           command, and a native fallback; with CADEMO_FIXTURE_VERSION=2 the cademo completer's text changes,
#           and with CADEMO_FIXTURE_VERSION=case it changes only in letter case
$shape = $args[0]
$marker = $args[1]
$arguments = @($args | Select-Object -Skip 2)

if ($marker)
{
    [ordered] @{
        Arguments        = $arguments
        WorkingDirectory = (Get-Location).ProviderPath
        NoColor          = $env:NO_COLOR
        StandardInput    = [Console]::In.ReadToEnd()
    } | ConvertTo-Json | Set-Content -LiteralPath $marker -Encoding utf8
}

$text = switch ($shape)
{
    'clap'
    {
        @'
using namespace System.Management.Automation
using namespace System.Management.Automation.Language

Register-ArgumentCompleter -Native -CommandName 'clapdemo' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    $commandElements = $commandAst.CommandElements
    $command = @(
        'clapdemo'
        for ($i = 1; $i -lt $commandElements.Count; $i++) {
            $element = $commandElements[$i]
            if ($element -isnot [StringConstantExpressionAst] -or
                $element.StringConstantType -ne [StringConstantType]::BareWord -or
                $element.Value.StartsWith('-') -or
                $element.Value -eq $wordToComplete) {
                break
            }
            $element.Value
        }) -join ';'

    $completions = @(switch ($command) {
        'clapdemo' {
            [CompletionResult]::new('build', 'build', [CompletionResultType]::ParameterValue, 'Compile the project')
            [CompletionResult]::new('run', 'run', [CompletionResultType]::ParameterValue, 'Run the project')
            break
        }
        'clapdemo;build' {
            [CompletionResult]::new('--release', '--release', [CompletionResultType]::ParameterName, 'Build optimised')
            break
        }
    })

    $completions.Where{ $_.CompletionText -like "$wordToComplete*" } |
        Sort-Object -Property ListItemText
}
'@
    }

    'cobra'
    {
        @'
# powershell completion for cobrademo

function __cobrademo_debug {
    if ($env:BASH_COMP_DEBUG_FILE) {
        "$args" | Out-File -Append -FilePath "$env:BASH_COMP_DEBUG_FILE"
    }
}

filter __cobrademo_escapeStringWithSpecialChars {
    $_ -replace '\s|#|@|\$|;|,|''|\{|\}|\(|\)|"|`|\||<|>|&','`$&'
}

[scriptblock]${__cobrademoCompleterBlock} = {
    param(
            $WordToComplete,
            $CommandAst,
            $CursorPosition
        )

    __cobrademo_debug "========= starting completion logic =========="
    $Words = @($CommandAst.CommandElements | Select-Object -Skip 1 | ForEach-Object { $_.Extent.Text })
    $Values = if ($Words.Count -gt 0 -and $Words[0] -eq 'pr' -and ($Words.Count -gt 1 -or $WordToComplete -eq '')) {
        'checkout', 'create', 'list'
    } else {
        'issue', 'pr', 'repo'
    }

    $Values | Where-Object { $_ -like "$WordToComplete*" } | __cobrademo_escapeStringWithSpecialChars | ForEach-Object {
        [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
    }
}

Register-ArgumentCompleter -CommandName 'cobrademo' -ScriptBlock ${__cobrademoCompleterBlock}
'@
    }

    'just'
    {
        if ($env:CAJUSTDEMO_COMPLETE -eq 'powershell')
        {
            if ($arguments -contains 'fail')
            {
                "throw 'The second stage of justdemo failed.'"
            }
            else
            {
                @'
Register-ArgumentCompleter -Native -CommandName justdemo -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    'recipe-build', 'recipe-test' | Where-Object { $_ -like "$wordToComplete*" } | ForEach-Object {
        [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
    }
}
'@
            }
        }
        else
        {
            $quoted = @([Environment]::ProcessPath, $PSCommandPath) + $arguments | ForEach-Object { "'" + $_.Replace("'", "''") + "'" }
            @(
                '$env:CAJUSTDEMO_COMPLETE = "powershell"'
                "& $($quoted[0]) -NoProfile -File $($quoted[1]) just '' $(@($quoted | Select-Object -Skip 2) -join ' ') | Out-String | Invoke-Expression"
                'Remove-Item Env:\CAJUSTDEMO_COMPLETE'
            ) -join "`n"
        }
    }

    'typer'
    {
        @'
Import-Module PSReadLine
Set-PSReadLineKeyHandler -Chord Tab -Function MenuComplete
$scriptblock = {
    param($wordToComplete, $commandAst, $cursorPosition)
    'serve', 'status' | Where-Object { $_ -like "$wordToComplete*" } | ForEach-Object {
        [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
    }
}
Register-ArgumentCompleter -Native -CommandName typerdemo -ScriptBlock $scriptblock
'@
    }

    'cademo'
    {
        $values = switch ($env:CADEMO_FIXTURE_VERSION)
        {
            '2' { "'cademo-three'" }
            'case' { "'CADEMO-ONE', 'CADEMO-TWO'" }
            default { "'cademo-one', 'cademo-two'" }
        }
        @'
Register-ArgumentCompleter -Native -CommandName cademo -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    {Values} | Where-Object { $_ -like "$wordToComplete*" }
}
Register-ArgumentCompleter -Native -CommandName cademo2 -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    'cademo2-one' | Where-Object { $_ -like "$wordToComplete*" }
}
Register-ArgumentCompleter -CommandName cademo -ParameterName Mode -ScriptBlock { 'fast', 'slow' }
Register-ArgumentCompleter -ParameterName Shared -ScriptBlock { 'shared' }
Register-ArgumentCompleter -NativeFallback -ScriptBlock { 'fallback' }
'@.Replace('{Values}', $values)
    }
}

$bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($text + "`n")
$stdout = [Console]::OpenStandardOutput()
$stdout.Write($bytes, 0, $bytes.Length)
$stdout.Flush()
