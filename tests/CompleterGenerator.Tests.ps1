BeforeAll {
    $script:RepoRoot = Split-Path -Path $PSScriptRoot -Parent
    $script:ManifestPath = Join-Path -Path $script:RepoRoot -ChildPath 'CompleterActions.psd1'
    $script:PwshPath = Join-Path -Path $PSHOME -ChildPath ($IsWindows ? 'pwsh.exe' : 'pwsh')
    $script:GeneratorFixturePath = Join-Path -Path $PSScriptRoot -ChildPath 'Fixtures/Generator/Write-GeneratorOutput.ps1'
    $script:Rule = "The generator must be one program followed by literal arguments, such as 'rustup completions powershell'."
    $script:ValidScript = "Register-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }`n"
    $script:ValidScriptBytes = [System.Text.Encoding]::UTF8.GetBytes($script:ValidScript)

    function ConvertTo-TestQuotedText
    {
        param(
            [Parameter(Mandatory)]
            [string] $Value
        )

        "'" + $Value.Replace("'", "''") + "'"
    }

    # Writes the settings of one run of the fake generator into a new folder and returns the generator
    # string that runs it in the & form, the '<path> <arguments>' its messages show, and the marker and
    # child id paths.
    function Write-TestGenerator
    {
        param(
            [Parameter()]
            [byte[]] $StandardOutput,

            [Parameter()]
            [byte[]] $StandardError,

            [Parameter()]
            [int] $ExitCode = 0,

            [Parameter()]
            [int] $SleepSeconds = 0,

            [Parameter()]
            [switch] $HoldOutput,

            [Parameter()]
            [string] $ArgumentText
        )

        $directory = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $directory
        $settings = [ordered] @{
            Marker       = Join-Path -Path $directory -ChildPath 'marker.json'
            ExitCode     = $ExitCode
            SleepSeconds = $SleepSeconds
        }

        if ($PSBoundParameters.ContainsKey('StandardOutput'))
        {
            $settings['Output'] = Join-Path -Path $directory -ChildPath 'stdout.bin'
            [System.IO.File]::WriteAllBytes($settings['Output'], $StandardOutput)
        }

        if ($PSBoundParameters.ContainsKey('StandardError'))
        {
            $settings['Error'] = Join-Path -Path $directory -ChildPath 'stderr.bin'
            [System.IO.File]::WriteAllBytes($settings['Error'], $StandardError)
        }

        if ($HoldOutput)
        {
            $settings['HoldIdPath'] = Join-Path -Path $directory -ChildPath 'child.txt'
        }

        $settingsPath = Join-Path -Path $directory -ChildPath 'settings.json'
        $settings | ConvertTo-Json | Set-Content -LiteralPath $settingsPath -Encoding utf8

        $generator = '& {0} -NoProfile -File {1} {2}' -f (ConvertTo-TestQuotedText -Value $script:PwshPath), (ConvertTo-TestQuotedText -Value $script:GeneratorFixturePath), (ConvertTo-TestQuotedText -Value $settingsPath)
        if ($ArgumentText)
        {
            $generator = "$generator $ArgumentText"
        }

        [pscustomobject] @{
            Generator   = $generator
            CommandLine = '{0} -NoProfile -File {1} {2}' -f $script:PwshPath, $script:GeneratorFixturePath, $settingsPath
            MarkerPath  = $settings['Marker']
            HoldIdPath  = $settings['HoldIdPath']
        }
    }

    # Runs a script block and returns what it wrote to the output stream, the messages of the warnings
    # it wrote, and the message of the error that stopped it, or $null.
    function Invoke-TestCall
    {
        param(
            [Parameter(Mandatory)]
            [scriptblock] $ScriptBlock
        )

        $output = [System.Collections.Generic.List[object]]::new()
        $warnings = [System.Collections.Generic.List[string]]::new()
        $message = $null
        try
        {
            & $ScriptBlock 3>&1 | ForEach-Object -Process {
                if ($_ -is [System.Management.Automation.WarningRecord])
                {
                    $warnings.Add($_.Message)
                }
                else
                {
                    $output.Add($_)
                }
            }
        }
        catch
        {
            $message = $_.Exception.Message
        }

        [pscustomobject] @{
            Output   = $output.ToArray()
            Warnings = $warnings.ToArray()
            Message  = $message
        }
    }

    function Split-TestGenerator
    {
        param(
            [Parameter(Mandatory)]
            [AllowEmptyString()]
            [string] $Generator
        )

        InModuleScope -ModuleName 'CompleterActions' -Parameters @{ Generator = $Generator } -ScriptBlock {
            param($Generator)

            ConvertTo-CompleterGeneratorCommand -Generator $Generator
        }
    }

    function Resolve-TestGenerator
    {
        param(
            [Parameter(Mandatory)]
            [string] $Generator
        )

        InModuleScope -ModuleName 'CompleterActions' -Parameters @{ Generator = $Generator } -ScriptBlock {
            param($Generator)

            $command = ConvertTo-CompleterGeneratorCommand -Generator $Generator
            Resolve-CompleterGeneratorApplication -Name $command.Program
        }
    }

    function Invoke-TestGenerator
    {
        param(
            [Parameter(Mandatory)]
            [string] $Generator
        )

        InModuleScope -ModuleName 'CompleterActions' -Parameters @{ Generator = $Generator } -ScriptBlock {
            param($Generator)

            $command = ConvertTo-CompleterGeneratorCommand -Generator $Generator
            $application = Resolve-CompleterGeneratorApplication -Name $command.Program
            Invoke-CompleterGenerator -Application $application -Arguments $command.Arguments
        }
    }

    function Assert-TestGeneratorScript
    {
        param(
            [Parameter(Mandatory)]
            [string] $Text
        )

        InModuleScope -ModuleName 'CompleterActions' -Parameters @{ Text = $Text } -ScriptBlock {
            param($Text)

            Assert-CompleterGeneratorScript -Text $Text
        }
    }

    # Returns a valid script padded with one comment line to exactly Length bytes of UTF-8.
    function Get-TestPaddedScript
    {
        param(
            [Parameter(Mandatory)]
            [int] $Length
        )

        $script:ValidScript + '#' + [string]::new([char] 'x', $Length - $script:ValidScript.Length - 1)
    }
}

AfterAll {
    Remove-Module -Name 'CompleterActions' -Force -ErrorAction SilentlyContinue
}

Describe 'Generator runner' {
    BeforeAll {
        Remove-Module -Name 'CompleterActions' -Force -ErrorAction SilentlyContinue
        Import-Module -Name $script:ManifestPath -Force | Out-Null
    }

    Context 'Splitting the generator string' {
        It 'splits <Generator> into the program and its arguments' -TestCases @(
            @{ Generator = 'rustup completions powershell'; Program = 'rustup'; Arguments = @('completions', 'powershell') }
            @{ Generator = 'gh completion -s powershell'; Program = 'gh'; Arguments = @('completion', '-s', 'powershell') }
            @{ Generator = 'tool --shell=pwsh'; Program = 'tool'; Arguments = @('--shell=pwsh') }
            @{ Generator = 'tool "a b" ''c d'''; Program = 'tool'; Arguments = @('a b', 'c d') }
            @{ Generator = 'tool --flag="a b"'; Program = 'tool'; Arguments = @('--flag=a b') }
            @{ Generator = 'tool 5 1kb'; Program = 'tool'; Arguments = @('5', '1kb') }
            @{ Generator = '& "C:\Program Files\PowerShell\7\pwsh.exe" -NoProfile -File ''C:\a b\gen.ps1'''; Program = 'C:\Program Files\PowerShell\7\pwsh.exe'; Arguments = @('-NoProfile', '-File', 'C:\a b\gen.ps1') }
            @{ Generator = 'tool'; Program = 'tool'; Arguments = @() }
            @{ Generator = 'tool ''--%'' -- -x ~ *.txt'; Program = 'tool'; Arguments = @('--%', '--', '-x', '~', '*.txt') }
        ) {
            $result = Split-TestGenerator -Generator $Generator

            $result.Program | Should -BeExactly $Program
            $result.Arguments.GetType() | Should -Be ([string[]])
            ConvertTo-Json -InputObject @($result.Arguments) -Compress | Should -BeExactly (ConvertTo-Json -InputObject @($Arguments) -Compress)
        }

        It 'refuses <Case> with the rule and the reason' -TestCases @(
            @{ Case = 'an empty string'; Generator = ''; Reason = 'The string is empty.' }
            @{ Case = 'a blank string'; Generator = '   '; Reason = 'The string is empty.' }
            @{ Case = 'more than one statement'; Generator = 'a; b'; Reason = '''a; b'' holds more than one statement.' }
            @{ Case = 'a pipeline'; Generator = 'a | b'; Reason = '''a | b'' is a pipeline.' }
            @{ Case = 'a redirection'; Generator = 'a > f'; Reason = '''> f'' is a redirection.' }
            @{ Case = 'the dot operator'; Generator = '. tool x'; Reason = '''. tool x'' uses the dot operator.' }
            @{ Case = 'a trailing &'; Generator = 'tool a &'; Reason = '''tool a &'' ends with &, which would run it as a background job.' }
            @{ Case = 'the stop-parsing token'; Generator = 'tool --% a b'; Reason = '''--%'' is the stop-parsing token.' }
            @{ Case = 'a variable'; Generator = 'rustup $env:X'; Reason = '''$env:X'' is a variable.' }
            @{ Case = 'an expandable string'; Generator = 'tool "a$x"'; Reason = '''"a$x"'' is an expandable string.' }
            @{ Case = 'an array expression'; Generator = 'tool @(1)'; Reason = '''@(1)'' is an array.' }
            @{ Case = 'an array literal'; Generator = 'tool a,b'; Reason = '''a,b'' is an array.' }
            @{ Case = 'a subexpression'; Generator = 'tool $(1)'; Reason = '''$(1)'' is a subexpression.' }
            @{ Case = 'an attached argument'; Generator = 'tool -s:powershell'; Reason = '''-s:powershell'' is a parameter with an attached argument.' }
            @{ Case = 'a parenthesised expression'; Generator = 'tool (1)'; Reason = '''(1)'' is not a literal.' }
            @{ Case = 'an empty program name'; Generator = '& '''''; Reason = 'The program name in ''& '''''' is empty.' }
            @{ Case = 'only a comment'; Generator = '# tool'; Reason = '''# tool'' is not a command.' }
            @{ Case = 'an assignment'; Generator = '$x = 1'; Reason = '''$x = 1'' is not a command.' }
            @{ Case = 'a pipeline chain'; Generator = 'a && b'; Reason = '''a && b'' is not a command.' }
            @{ Case = 'a quoted string alone'; Generator = '"tool"'; Reason = '''"tool"'' is not a command.' }
            @{ Case = 'a using statement'; Generator = 'using namespace System; tool'; Reason = '''using namespace System; tool'' is not a command.' }
        ) {
            $call = Invoke-TestCall -ScriptBlock { Split-TestGenerator -Generator $Generator }

            $call.Output | Should -BeNullOrEmpty
            $call.Message | Should -BeExactly "$script:Rule $Reason"
        }

        It 'refuses a quoted program path without & with the rule and the first parse error' {
            $generator = '"C:\Program Files\x.exe" completion'
            $tokens = $null
            $parseErrors = $null
            $null = [System.Management.Automation.Language.Parser]::ParseInput($generator, [ref] $tokens, [ref] $parseErrors)

            $call = Invoke-TestCall -ScriptBlock { Split-TestGenerator -Generator $generator }

            $parseErrors.Count | Should -BeGreaterThan 0
            $call.Output | Should -BeNullOrEmpty
            $call.Message | Should -BeExactly "$script:Rule '$generator' does not parse: $($parseErrors[0].Message)"
        }
    }

    Context 'Resolving the program' {
        It 'fails with the not-found text when no application has the name' {
            $name = 'zz_nogenerator_{0}' -f ([guid]::NewGuid().ToString('N').Substring(0, 8))

            $call = Invoke-TestCall -ScriptBlock { Resolve-TestGenerator -Generator "$name completion powershell" }

            $call.Message | Should -BeExactly "The program '$name' was not found as an application."
        }

        It 'matches the name literally, so pw* resolves no program in a folder that holds pwsh' {
            $savedPath = $env:PATH
            try
            {
                $env:PATH = $PSHOME
                $call = Invoke-TestCall -ScriptBlock { Resolve-TestGenerator -Generator 'pw* completion powershell' }
            }
            finally
            {
                $env:PATH = $savedPath
            }

            $call.Message | Should -BeExactly "The program 'pw*' was not found as an application."
        }

        It 'gives the not-found text for a function and an alias named like the program, and calls neither' {
            $directory = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
            $null = New-Item -ItemType Directory -Path $directory
            $calledPath = Join-Path -Path $directory -ChildPath 'called.txt'

            $savedPath = $env:PATH
            try
            {
                $env:PATH = $directory
                Set-Item -Path 'Function:global:cagenfunction' -Value ({ Set-Content -LiteralPath $calledPath -Value 'called' }.GetNewClosure())
                Set-Alias -Name 'cagenalias' -Value 'cagenfunction' -Scope Global

                $functionCall = Invoke-TestCall -ScriptBlock { Resolve-TestGenerator -Generator 'cagenfunction completion powershell' }
                $aliasCall = Invoke-TestCall -ScriptBlock { Resolve-TestGenerator -Generator 'cagenalias completion powershell' }
            }
            finally
            {
                $env:PATH = $savedPath
                Remove-Alias -Name 'cagenalias' -Scope Global -Force -ErrorAction Ignore
                Remove-Item -Path 'Function:global:cagenfunction' -Force -ErrorAction Ignore
            }

            $functionCall.Message | Should -BeExactly "The program 'cagenfunction' was not found as an application."
            $aliasCall.Message | Should -BeExactly "The program 'cagenalias' was not found as an application."
            Test-Path -LiteralPath $calledPath | Should -BeFalse
        }

        It 'refuses a .cmd file on the PATH with the resolver reason and no -HelpText advice' {
            if (-not $IsWindows)
            {
                Set-ItResult -Skipped -Because 'the .cmd rule exists only on Windows'
                return
            }

            $directory = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
            $null = New-Item -ItemType Directory -Path $directory
            $shimPath = Join-Path -Path $directory -ChildPath 'cagenshim.cmd'
            Set-Content -LiteralPath $shimPath -Value '@echo off', 'echo ran' -Encoding ascii

            $savedPath = $env:PATH
            try
            {
                $env:PATH = $directory
                $call = Invoke-TestCall -ScriptBlock { Resolve-TestGenerator -Generator 'cagenshim completion powershell' }
            }
            finally
            {
                $env:PATH = $savedPath
            }

            $call.Message | Should -Be "'$shimPath' was not run: it is a .cmd file, which only runs through cmd.exe."
            $call.Message | Should -Not -Match 'HelpText'
        }
    }

    Context 'Running the generator' {
        It 'runs the program in the temporary directory with NO_COLOR=1, an empty standard input, and the arguments as written' {
            $run = Write-TestGenerator -StandardOutput $script:ValidScriptBytes -ArgumentText '''a b'' --flag="c d" 5 1kb -s ~ *.txt ''$env:PATH'''

            $savedNoColor = $env:NO_COLOR
            try
            {
                $env:NO_COLOR = '0'
                $call = Invoke-TestCall -ScriptBlock { Invoke-TestGenerator -Generator $run.Generator }
            }
            finally
            {
                $env:NO_COLOR = $savedNoColor
            }

            $call.Message | Should -BeNullOrEmpty
            $call.Warnings | Should -BeNullOrEmpty
            $call.Output | Should -HaveCount 1
            $result = $call.Output[0]
            $marker = Get-Content -LiteralPath $run.MarkerPath -Raw | ConvertFrom-Json
            $separators = [char[]] @([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)

            $marker.WorkingDirectory.TrimEnd($separators) | Should -Be ([System.IO.Path]::GetTempPath().TrimEnd($separators))
            $marker.NoColor | Should -BeExactly '1'
            $marker.StandardInput | Should -BeExactly ''
            ConvertTo-Json -InputObject @($marker.Arguments) -Compress | Should -BeExactly (ConvertTo-Json -InputObject @('a b', '--flag=c d', '5', '1kb', '-s', '~', '*.txt', '$env:PATH') -Compress)
            $result.Text | Should -BeExactly $script:ValidScript
            $result.ExitCode | Should -Be 0
            $result.Bytes | Should -Be $script:ValidScriptBytes.Length
            $result.ElapsedMilliseconds | Should -BeGreaterThan 0
        }

        It 'fails on exit 1 with the first three non-blank lines of standard error, and writes no warning' {
            $run = Write-TestGenerator -StandardOutput $script:ValidScriptBytes -StandardError ([System.Text.Encoding]::UTF8.GetBytes("one`n`n  two  `r`nthree`nfour`nfive`n")) -ExitCode 1

            $call = Invoke-TestCall -ScriptBlock { Invoke-TestGenerator -Generator $run.Generator }

            $call.Message | Should -BeExactly "'$($run.CommandLine)' exited with code 1. It wrote: one /   two   / three"
            $call.Warnings | Should -BeNullOrEmpty
        }

        It 'cuts the standard error excerpt to 500 characters' {
            $line = [string]::new([char] 'x', 600)
            $run = Write-TestGenerator -StandardError ([System.Text.Encoding]::UTF8.GetBytes("$line`nsecond`n")) -ExitCode 2

            $call = Invoke-TestCall -ScriptBlock { Invoke-TestGenerator -Generator $run.Generator }

            $call.Message | Should -BeExactly ("'$($run.CommandLine)' exited with code 2. It wrote: " + $line.Substring(0, 500))
        }

        It 'cuts the standard error excerpt at 499 characters when the 500th starts a surrogate pair' {
            $line = [string]::new([char] 'x', 499) + [char]::ConvertFromUtf32(0x1F600) + 'tail'
            $run = Write-TestGenerator -StandardError ([System.Text.Encoding]::UTF8.GetBytes("$line`n")) -ExitCode 2

            $call = Invoke-TestCall -ScriptBlock { Invoke-TestGenerator -Generator $run.Generator }

            $call.Message | Should -BeExactly ("'$($run.CommandLine)' exited with code 2. It wrote: " + [string]::new([char] 'x', 499))
        }

        It 'fails on a non-zero exit without an excerpt when standard error is blank, even after printing a script' {
            $run = Write-TestGenerator -StandardOutput $script:ValidScriptBytes -StandardError ([System.Text.Encoding]::UTF8.GetBytes(" `r`n")) -ExitCode 3

            $call = Invoke-TestCall -ScriptBlock { Invoke-TestGenerator -Generator $run.Generator }

            $call.Message | Should -BeExactly "'$($run.CommandLine)' exited with code 3."
        }

        It 'fails with the no-script text when standard output is <Case>' -TestCases @(
            @{ Case = 'empty'; Output = ''; ErrorText = ''; Suffix = '' }
            @{ Case = 'blank and standard error is not'; Output = "  `r`n`t`n"; ErrorText = "nothing to print`n"; Suffix = ' It wrote: nothing to print' }
        ) {
            $run = Write-TestGenerator -StandardOutput ([System.Text.Encoding]::UTF8.GetBytes($Output)) -StandardError ([System.Text.Encoding]::UTF8.GetBytes($ErrorText))

            $call = Invoke-TestCall -ScriptBlock { Invoke-TestGenerator -Generator $run.Generator }

            $call.Message | Should -BeExactly "'$($run.CommandLine)' wrote no script to standard output.$Suffix"
            $call.Warnings | Should -BeNullOrEmpty
        }

        It 'fails with the cap text, without the standard error excerpt, on 1048577 bytes of standard output' {
            $run = Write-TestGenerator -StandardOutput ([System.Text.Encoding]::UTF8.GetBytes((Get-TestPaddedScript -Length 1048577))) -StandardError ([System.Text.Encoding]::UTF8.GetBytes("boom`n"))

            $call = Invoke-TestCall -ScriptBlock { Invoke-TestGenerator -Generator $run.Generator }

            $call.Message | Should -BeExactly "'$($run.CommandLine)' wrote more than 1048576 bytes to standard output, the limit for a generator."
            $call.Warnings | Should -BeNullOrEmpty
        }

        It 'fails with the exit-code text, not the cap text, on 1048577 bytes of standard output and exit 2' {
            $run = Write-TestGenerator -StandardOutput ([System.Text.Encoding]::UTF8.GetBytes((Get-TestPaddedScript -Length 1048577))) -ExitCode 2

            $call = Invoke-TestCall -ScriptBlock { Invoke-TestGenerator -Generator $run.Generator }

            $call.Message | Should -BeExactly "'$($run.CommandLine)' exited with code 2."
        }

        It 'returns exactly 1048576 bytes of a valid script, which passes the checks' {
            $text = Get-TestPaddedScript -Length 1048576
            $run = Write-TestGenerator -StandardOutput ([System.Text.Encoding]::UTF8.GetBytes($text))

            $result = Invoke-TestGenerator -Generator $run.Generator

            $result.Bytes | Should -Be 1048576
            $result.Text.Length | Should -Be 1048576
            $result.Text -ceq $text | Should -BeTrue
            { Assert-TestGeneratorScript -Text $result.Text } | Should -Not -Throw
        }

        It 'decodes UTF-16 LE output with a byte-order mark' {
            $bytes = [byte[]] (@(0xFF, 0xFE) + [System.Text.Encoding]::Unicode.GetBytes($script:ValidScript))
            $run = Write-TestGenerator -StandardOutput $bytes

            $result = Invoke-TestGenerator -Generator $run.Generator

            $result.Text | Should -BeExactly $script:ValidScript
            $result.Bytes | Should -Be $bytes.Length
        }

        It 'writes one warning with the standard error excerpt of a run that succeeded, and returns its script' {
            $run = Write-TestGenerator -StandardOutput $script:ValidScriptBytes -StandardError ([System.Text.Encoding]::UTF8.GetBytes("warning: --x is deprecated`n`nuse --y`n"))

            $call = Invoke-TestCall -ScriptBlock { Invoke-TestGenerator -Generator $run.Generator }

            $call.Message | Should -BeNullOrEmpty
            $call.Warnings | Should -HaveCount 1
            $call.Warnings[0] | Should -BeExactly "'$($run.CommandLine)' wrote to standard error: warning: --x is deprecated / use --y"
            $call.Output | Should -HaveCount 1
            $call.Output[0].Text | Should -BeExactly $script:ValidScript
        }

        It 'stops a generator still running at the 5-second deadline with the deadline text' {
            InModuleScope -ModuleName 'CompleterActions' -ScriptBlock { $script:CompleterHelpProbeTimeoutSeconds } | Should -Be 5
            $run = Write-TestGenerator -StandardOutput $script:ValidScriptBytes -SleepSeconds 10

            $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
            $call = Invoke-TestCall -ScriptBlock { Invoke-TestGenerator -Generator $run.Generator }
            $stopwatch.Stop()

            $call.Message | Should -BeExactly "'$($run.CommandLine)' did not exit within 5 seconds and was stopped."
            $stopwatch.Elapsed.TotalSeconds | Should -BeGreaterOrEqual 4.5
            $stopwatch.Elapsed.TotalSeconds | Should -BeLessThan 9
        }

        Context 'A child holding the output' {
            AfterEach {
                if ($null -ne $script:HeldChildId)
                {
                    Stop-Process -Id $script:HeldChildId -Force -ErrorAction Ignore
                    Wait-Process -Id $script:HeldChildId -Timeout 10 -ErrorAction Ignore
                }
            }

            It 'fails with the held-output text when a child keeps standard output open' {
                $script:HeldChildId = $null
                $run = Write-TestGenerator -StandardOutput $script:ValidScriptBytes -HoldOutput

                $call = Invoke-TestCall -ScriptBlock { Invoke-TestGenerator -Generator $run.Generator }
                $script:HeldChildId = [int] (Get-Content -LiteralPath $run.HoldIdPath -TotalCount 1)

                $call.Message | Should -BeExactly "'$($run.CommandLine)' exited but left a process holding its output."
            }
        }

        It 'fails with the could-not-be-started text when the program does not start' {
            Mock -CommandName 'Invoke-CompleterHelpProcess' -ModuleName 'CompleterActions' -MockWith {
                [pscustomobject] @{
                    Status                  = 'StartFailed'
                    ExitCode                = $null
                    StandardOutput          = [byte[]]::new(0)
                    StandardError           = [byte[]]::new(0)
                    ElapsedMilliseconds     = [long] 3
                    ProcessId               = $null
                    StartError              = 'The fake program could not be started.'
                    StandardOutputTruncated = $false
                }
            }

            $call = Invoke-TestCall -ScriptBlock { Invoke-TestGenerator -Generator ('& {0} -NoProfile' -f (ConvertTo-TestQuotedText -Value $script:PwshPath)) }

            $call.Message | Should -BeExactly "'$($script:PwshPath)' could not be started: The fake program could not be started."
            Should -Invoke -CommandName 'Invoke-CompleterHelpProcess' -ModuleName 'CompleterActions' -Times 1 -Exactly -ParameterFilter {
                $FilePath -eq $script:PwshPath -and $TimeoutSeconds -eq 5 -and ($ArgumentList -join '|') -eq '-NoProfile'
            }
        }

        It 'runs a program whose path holds a space, quoted after &' {
            # A link named with a space stands for $PSHOME, whose path has none on the CI runners.
            $link = Join-Path -Path $TestDrive -ChildPath 'p s'
            $null = New-Item -ItemType ($IsWindows ? 'Junction' : 'SymbolicLink') -Path $link -Target $PSHOME

            try
            {
                $programPath = Join-Path -Path $link -ChildPath (Split-Path -Path $script:PwshPath -Leaf)
                $run = Write-TestGenerator -StandardOutput $script:ValidScriptBytes
                $generator = $run.Generator.Replace((ConvertTo-TestQuotedText -Value $script:PwshPath), (ConvertTo-TestQuotedText -Value $programPath))

                $call = Invoke-TestCall -ScriptBlock { Invoke-TestGenerator -Generator $generator }
            }
            finally
            {
                # Only the link is deleted, never the folder it points at.
                if ($IsWindows)
                {
                    [System.IO.Directory]::Delete($link)
                }
                else
                {
                    [System.IO.File]::Delete($link)
                }
            }

            $call.Message | Should -BeNullOrEmpty
            $call.Output | Should -HaveCount 1
            $call.Output[0].Text | Should -BeExactly $script:ValidScript
            Test-Path -LiteralPath $run.MarkerPath | Should -BeTrue
        }
    }

    Context 'Checking the printed text' {
        It 'refuses a bash script with the parse-error text' {
            $text = @(
                '# bash completion for gh'
                '__gh_debug()'
                '{'
                '    if [[ -n ${BASH_COMP_DEBUG_FILE-} ]]; then'
                '        echo "$*" >> "${BASH_COMP_DEBUG_FILE}"'
                '    fi'
                '}'
                'complete -o default -F __start_gh gh'
            ) -join "`n"
            $tokens = $null
            $parseErrors = $null
            $null = [System.Management.Automation.Language.Parser]::ParseInput($text, [ref] $tokens, [ref] $parseErrors)

            $call = Invoke-TestCall -ScriptBlock { Assert-TestGeneratorScript -Text $text }

            $parseErrors.Count | Should -BeGreaterThan 1
            $call.Message | Should -BeExactly ('The output of the generator is not a PowerShell script: {0} parse errors, the first at line {1}, column {2}: {3}' -f $parseErrors.Count, $parseErrors[0].Extent.StartLineNumber, $parseErrors[0].Extent.StartColumnNumber, $parseErrors[0].Message)
        }

        It 'refuses a script that defines <Definition>' -TestCases @(
            @{ Definition = 'function TabExpansion { }'; Message = "The output of the generator defines the function 'TabExpansion', which would replace PowerShell's completion entry point." }
            @{ Definition = 'filter TabExpansion2 { $_ }'; Message = "The output of the generator defines the function 'TabExpansion2', which would replace PowerShell's completion entry point." }
            @{ Definition = 'function script:TabExpansion2 { }'; Message = "The output of the generator defines the function 'TabExpansion2', which would replace PowerShell's completion entry point." }
            @{ Definition = 'function private:TabExpansion { }'; Message = "The output of the generator defines the function 'TabExpansion', which would replace PowerShell's completion entry point." }
            @{ Definition = 'function local:TabExpansion2 { }'; Message = "The output of the generator defines the function 'TabExpansion2', which would replace PowerShell's completion entry point." }
            @{ Definition = 'function Global:tabexpansion { }'; Message = "The output of the generator defines the function 'tabexpansion', which would replace PowerShell's completion entry point." }
            @{ Definition = 'function global:x { }'; Message = "The output of the generator defines the global function 'x'." }
            @{ Definition = 'function Global:x { }'; Message = "The output of the generator defines the global function 'x'." }
            @{ Definition = 'filter GLOBAL:x { $_ }'; Message = "The output of the generator defines the global function 'x'." }
            @{ Definition = 'function outer { function global:inner { } }'; Message = "The output of the generator defines the global function 'inner'." }
        ) {
            $text = "Register-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }`n$Definition`n"

            $call = Invoke-TestCall -ScriptBlock { Assert-TestGeneratorScript -Text $text }

            $call.Message | Should -BeExactly $Message
        }

        It 'gives the text of the first check that <Case> breaks' -TestCases @(
            @{ Case = 'a TabExpansion definition with no entry-point call'; Text = 'function TabExpansion { }'; Message = "The output of the generator defines the function 'TabExpansion', which would replace PowerShell's completion entry point." }
            @{ Case = 'a global function with no entry-point call'; Text = 'function global:x { }'; Message = "The output of the generator defines the global function 'x'." }
            @{ Case = 'a global TabExpansion2 definition with no entry-point call'; Text = 'function global:TabExpansion2 { }'; Message = "The output of the generator defines the function 'TabExpansion2', which would replace PowerShell's completion entry point." }
        ) {
            $call = Invoke-TestCall -ScriptBlock { Assert-TestGeneratorScript -Text $Text }

            $call.Output | Should -BeNullOrEmpty
            $call.Message | Should -BeExactly $Message
        }

        It 'gives the parse-error text for a text that also defines TabExpansion and calls neither command' {
            $text = "function TabExpansion { }`n}"
            $tokens = $null
            $parseErrors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseInput($text, [ref] $tokens, [ref] $parseErrors)

            $call = Invoke-TestCall -ScriptBlock { Assert-TestGeneratorScript -Text $text }

            $parseErrors.Count | Should -Be 1
            $ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'TabExpansion' }, $true) | Should -Not -BeNullOrEmpty
            $call.Message | Should -BeExactly ('The output of the generator is not a PowerShell script: 1 parse errors, the first at line {0}, column {1}: {2}' -f $parseErrors[0].Extent.StartLineNumber, $parseErrors[0].Extent.StartColumnNumber, $parseErrors[0].Message)
        }

        It 'refuses <Case>, which calls neither command, and runs none of it' -TestCases @(
            @{ Case = 'Write-Output'; Text = "Write-Output 'hello'" }
            @{ Case = 'a module-qualified Register-ArgumentCompleter'; Text = "Microsoft.PowerShell.Core\Register-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }" }
            @{ Case = 'a module-qualified Invoke-Expression'; Text = "Microsoft.PowerShell.Utility\Invoke-Expression -Command 'Write-Output hello'" }
        ) {
            $call = Invoke-TestCall -ScriptBlock { Assert-TestGeneratorScript -Text $Text }

            $call.Output | Should -BeNullOrEmpty
            $call.Message | Should -BeExactly 'The output of the generator calls neither Register-ArgumentCompleter nor Invoke-Expression, so it registers no completer.'
        }

        It 'passes a script that calls <Case>' -TestCases @(
            @{ Case = 'iex'; Text = "cagen completion powershell | Out-String | iex" }
            @{ Case = 'Invoke-Expression'; Text = "Invoke-Expression -Command 'Write-Output hello'" }
            @{ Case = 'Register-ArgumentCompleter'; Text = "Register-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }" }
            @{ Case = 'register-argumentcompleter in lower case'; Text = "register-argumentcompleter -Native -CommandName cagen -ScriptBlock { 'x' }" }
            @{ Case = 'Register-ArgumentCompleter from a helper, beside functions that only resemble the entry points'; Text = "function TabExpansionHelper { }`nfunction script:Register-CaGen { Register-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' } }`nRegister-CaGen" }
            @{ Case = 'Register-ArgumentCompleter beside a class whose constructor and method are named like the entry points'; Text = "class TabExpansion { TabExpansion() { } [void] TabExpansion2() { } }`nRegister-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }" }
        ) {
            $call = Invoke-TestCall -ScriptBlock { Assert-TestGeneratorScript -Text $Text }

            $call.Message | Should -BeNullOrEmpty
            $call.Output | Should -BeNullOrEmpty
        }

        It 'refuses a script that holds <Statement> <Where>, whose label no enclosing loop in the text defines' -TestCases @(
            @{ Statement = 'break outer'; Where = 'at the top level'; Text = "Register-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }`nbreak outer" }
            @{ Statement = 'continue outer'; Where = 'at the top level'; Text = "Register-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }`ncontinue outer" }
            @{ Statement = 'break outer'; Where = 'inside the completer'; Text = "Register-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { break outer; 'x' }" }
            @{ Statement = 'break $label'; Where = 'with a label that is not a literal'; Text = "Register-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }`n:outer foreach (`$x in 1) { break `$label }" }
            @{ Statement = 'continue "o$x"'; Where = 'with an expandable label'; Text = "Register-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }`n:o foreach (`$x in 1) { continue `"o`$x`" }" }
            @{ Statement = 'break outer'; Where = 'after a loop labeled outer that does not enclose it'; Text = ":outer foreach (`$x in 1) { }`nRegister-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }`nbreak outer" }
            @{ Statement = 'break outer'; Where = 'in a loop labeled inner'; Text = "Register-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }`n:inner while (`$true) { break outer }" }
        ) {
            $call = Invoke-TestCall -ScriptBlock { Assert-TestGeneratorScript -Text $Text }

            $call.Output | Should -BeNullOrEmpty
            $call.Message | Should -BeExactly "The output of the generator contains '$Statement', whose label no enclosing loop in the text defines, so it would end a loop outside the script."
        }

        It 'passes a script whose <Case>' -TestCases @(
            @{ Case = 'loop labeled outer holds break outer'; Text = ":outer foreach (`$x in 1, 2) { break outer }`nRegister-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }" }
            @{ Case = 'loop labeled Outer holds continue outer in a nested loop, as labels match ignoring case'; Text = ":Outer foreach (`$x in 1, 2) { foreach (`$y in 1) { continue outer } }`nRegister-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }" }
            @{ Case = 'switch labeled pick holds break ''pick'''; Text = ":pick switch (1, 2) { default { break 'pick' } }`nRegister-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }" }
            @{ Case = 'completer holds an unlabeled break and continue'; Text = "Register-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { switch (1) { 1 { 'x'; break } }; foreach (`$y in 1) { continue } }`nbreak" }
            @{ Case = 'switch labeled outer holds break outer in a clause condition'; Text = ":outer switch (1) { { `$(break outer) } { } }`nRegister-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }" }
            @{ Case = 'loop labeled outer defines and calls a function that holds break outer'; Text = ":outer foreach (`$x in 1) { function f { break outer }; f }`nRegister-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }" }
            @{ Case = 'loop labeled outer holds break outer in a ForEach-Object block'; Text = ":outer foreach (`$x in 1) { 1 | ForEach-Object { break outer } }`nRegister-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }" }
        ) {
            $call = Invoke-TestCall -ScriptBlock { Assert-TestGeneratorScript -Text $Text }

            $call.Message | Should -BeNullOrEmpty
            $call.Output | Should -BeNullOrEmpty
        }

        It 'refuses break outer in the <Where> of a statement labeled outer, where the engine does not take it, so it ends the caller''s loop' -TestCases @(
            @{ Where = 'collection of a foreach loop'; Statement = ':outer foreach ($x in $(break outer)) { }' }
            @{ Where = 'condition of a switch'; Statement = ':outer switch ($(break outer)) { default { } }' }
            @{ Where = 'initializer of a for loop'; Statement = ':outer for ($i = $(break outer); $false; ) { }' }
            @{ Where = 'condition of a for loop'; Statement = ':outer for ($i = 0; $(break outer); ) { }' }
            @{ Where = 'iterator of a for loop'; Statement = ':outer for ($i = 0; $i -lt 1; $i = $(break outer)) { }' }
            @{ Where = 'condition of a while loop'; Statement = ':outer while ($(break outer)) { }' }
            @{ Where = 'condition of a do-while loop'; Statement = ':outer do { } while ($(break outer))' }
            @{ Where = 'condition of a do-until loop'; Statement = ':outer do { } until ($(break outer))' }
        ) {
            $call = Invoke-TestCall -ScriptBlock { Assert-TestGeneratorScript -Text "Register-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }`n$Statement" }

            $call.Output | Should -BeNullOrEmpty
            $call.Message | Should -BeExactly "The output of the generator contains 'break outer', whose label no enclosing loop in the text defines, so it would end a loop outside the script."

            $finished = 0
            :outer foreach ($pass in 1, 2)
            {
                . ([scriptblock]::Create($Statement))
                $finished++
            }

            $finished | Should -Be 0 -Because 'the jump leaves the statement of the text and ends the caller''s loop'
        }

        It 'refuses a label that equals the loop''s only ignoring case by culture, as the engine compares labels ordinally' {
            # The Kelvin sign (U+212A) equals the letter k under the invariant culture, not ordinally ignoring case.
            $statement = ":$([char] 0x212A)ey foreach (`$x in 1) { break key }"

            $call = Invoke-TestCall -ScriptBlock { Assert-TestGeneratorScript -Text "Register-ArgumentCompleter -Native -CommandName cagen -ScriptBlock { 'x' }`n$statement" }

            $call.Output | Should -BeNullOrEmpty
            $call.Message | Should -BeExactly "The output of the generator contains 'break key', whose label no enclosing loop in the text defines, so it would end a loop outside the script."

            $finished = 0
            :key foreach ($pass in 1, 2)
            {
                . ([scriptblock]::Create($statement))
                $finished++
            }

            $finished | Should -Be 0 -Because 'the loop of the text does not take the jump, which ends the caller''s loop'
        }

        It 'gives the calls-neither text for a text that also holds break outer' {
            $call = Invoke-TestCall -ScriptBlock { Assert-TestGeneratorScript -Text "Write-Output 'hello'`nbreak outer" }

            $call.Message | Should -BeExactly 'The output of the generator calls neither Register-ArgumentCompleter nor Invoke-Expression, so it registers no completer.'
        }
    }
}

Describe 'Register-Completer -FromGenerator' {
    BeforeAll {
        $script:ShapeFixturePath = Join-Path -Path $PSScriptRoot -ChildPath 'Fixtures/Generator/Write-CompletionScript.ps1'
        $script:GeneratorNames = @(
            'cagen', 'cacheck', 'cafail', 'caflow', 'caerror', 'catabtime', 'catabtimeinner', 'caexport',
            'clapdemo', 'clapdemo2', 'cobrademo', 'justdemo', 'typerdemo', 'cademo', 'cademo2', 'cademo3'
        )

        # Importing PSReadLine defines a global function, so it is imported before any snapshot is taken.
        Import-Module -Name 'PSReadLine' -ErrorAction SilentlyContinue

        # The two printed scripts of the capture tests that are not shape fixtures: one calls each of the six
        # neutralised commands twice, and one registers a completer that writes an error before its match and
        # one that calls Register-ArgumentCompleter at tab time.
        $script:NeutralizingScript = @'
function Get-CaNeutralValue
{
    'neutral-alias-match'
}

Set-Alias -Name 'zzcaneutral' -Value 'Get-CaNeutralValue'
Import-Module -Name 'zzcanomodule'
Import-Module -Name 'zzcanomodule' -Global
Set-PSReadLineKeyHandler -Chord 'Ctrl+Alt+F12' -Function 'MenuComplete'
Set-PSReadLineKeyHandler -Chord 'Ctrl+Alt+F11' -Function 'MenuComplete'
Remove-PSReadLineKeyHandler -Chord 'Tab'
Remove-PSReadLineKeyHandler -Chord 'Enter'
Set-PSReadLineOption -ContinuationPrompt 'zzca> '
Set-PSReadLineOption -BellStyle 'None'
Set-Alias -Name 'zzca' -Value 'Get-Date' -Scope Global
Set-Alias -Name 'zzca' -Value 'Get-Date' -Scope Global
New-Alias -Name 'zzcanew' -Value 'Get-Date' -Scope Global
New-Alias -Name 'zzcanew' -Value 'Get-Date' -Scope Global
Register-ArgumentCompleter -Native -CommandName 'cacheck' -ScriptBlock { zzcaneutral }
'@
        $script:TabTimeScript = @'
Register-ArgumentCompleter -Native -CommandName 'caerror' -ScriptBlock {
    Write-Error -Message 'caerror tab-time error'
    'caerror-match'
}

Register-ArgumentCompleter -Native -CommandName 'catabtime' -ScriptBlock {
    Register-ArgumentCompleter -Native -CommandName 'catabtimeinner' -ScriptBlock { 'inner' }
    'catabtime-match'
}
'@

        # Returns the generator string that runs the shape fixture in the & form, the '<path> <arguments>'
        # its messages show, and the path of the marker it writes.
        function Get-TestShapeGenerator
        {
            param(
                [Parameter(Mandatory)]
                [string] $Shape
            )

            $markerPath = Join-Path -Path $TestDrive -ChildPath ('{0}.json' -f [guid]::NewGuid().ToString('N'))

            [pscustomobject] @{
                Generator   = '& {0} -NoProfile -File {1} {2} {3}' -f (ConvertTo-TestQuotedText -Value $script:PwshPath), (ConvertTo-TestQuotedText -Value $script:ShapeFixturePath), $Shape, (ConvertTo-TestQuotedText -Value $markerPath)
                CommandLine = '{0} -NoProfile -File {1} {2} {3}' -f $script:PwshPath, $script:ShapeFixturePath, $Shape, $markerPath
                MarkerPath  = $markerPath
            }
        }

        # Returns the generator of a run of the fake generator that prints the text.
        function Get-TestTextGenerator
        {
            param(
                [Parameter(Mandatory)]
                [string] $Text
            )

            Write-TestGenerator -StandardOutput ([System.Text.Encoding]::UTF8.GetBytes($Text))
        }

        # Runs Register-Completer -FromGenerator with -PassThru and -Verbose and returns its records, the
        # messages of its warnings and of its verbose lines other than the ShouldProcess one, and the
        # message of the error that stopped it, or $null.
        function Invoke-TestRegistration
        {
            param(
                [Parameter(Mandatory)]
                [string[]] $CommandName,

                [Parameter(Mandatory)]
                [AllowEmptyString()]
                [string] $Generator,

                [Parameter()]
                [switch] $Force
            )

            $records = [System.Collections.Generic.List[object]]::new()
            $warnings = [System.Collections.Generic.List[string]]::new()
            $verbose = [System.Collections.Generic.List[string]]::new()
            $message = $null

            try
            {
                Register-Completer -CommandName $CommandName -FromGenerator $Generator -Force:$Force -PassThru -Verbose 4>&1 3>&1 | ForEach-Object -Process {
                    if ($_ -is [System.Management.Automation.WarningRecord])
                    {
                        $warnings.Add($_.Message)
                    }
                    elseif ($_ -is [System.Management.Automation.VerboseRecord])
                    {
                        if ($_.Message -notlike 'Performing the operation *')
                        {
                            $verbose.Add($_.Message)
                        }
                    }
                    else
                    {
                        $records.Add($_)
                    }
                }
            }
            catch
            {
                $message = $_.Exception.Message
            }

            [pscustomobject] @{
                Records  = $records.ToArray()
                Warnings = $warnings.ToArray()
                Verbose  = $verbose.ToArray()
                Message  = $message
            }
        }

        function Get-TestRuntimeBlock
        {
            param(
                [Parameter(Mandatory)]
                [string] $Name
            )

            InModuleScope -ModuleName 'CompleterActions' -Parameters @{ Name = $Name } -ScriptBlock {
                param($Name)

                (Find-RuntimeCompleterRegistration -CommandName $Name -Native).ScriptBlock
            }
        }

        # Removes the live native entry of every name the tests use, which outlives an import of the module.
        function Invoke-TestNativeEntryCleanup
        {
            InModuleScope -ModuleName 'CompleterActions' -Parameters @{ Names = $script:GeneratorNames } -ScriptBlock {
                param($Names)

                foreach ($name in $Names)
                {
                    $null = Remove-RuntimeCompleterRegistration -CommandName $name -Native
                }
            }
        }

        # The functions and aliases visible here and the names of the global variables, leaving out the
        # automatic variables the engine sets as commands run.
        function Get-TestGlobalCommandSnapshot
        {
            @(Get-ChildItem -LiteralPath 'Function:\', 'Alias:\' | ForEach-Object -MemberName PSPath | Sort-Object)
            @(Get-Variable -Scope Global | Where-Object -Property Name -NotIn -Value '?', '^', '$', '_', 'Error', 'LASTEXITCODE', 'Matches', 'StackTrace' | ForEach-Object -Process { "Variable:\$($_.Name)" } | Sort-Object)
        }

        function Get-TestModuleFunctionSnapshot
        {
            @(& (Get-Module -Name 'CompleterActions') { Get-ChildItem -LiteralPath 'Function:\' | ForEach-Object -MemberName Name } | Sort-Object)
        }

        function Get-TestPSReadLineSnapshot
        {
            [pscustomobject] @{
                KeyHandlers = @(Get-PSReadLineKeyHandler -Bound -Unbound | ForEach-Object -Process { '{0}={1}' -f $_.Key, $_.Function })
                Options     = Get-PSReadLineOption | Format-List -Property * | Out-String
            }
        }
    }

    BeforeEach {
        Remove-Module -Name 'CompleterActions' -Force -ErrorAction SilentlyContinue
        Import-Module -Name $script:ManifestPath -Force | Out-Null
        Invoke-TestNativeEntryCleanup

        $script:GlobalCommandsBefore = Get-TestGlobalCommandSnapshot
        $script:ModuleFunctionsBefore = Get-TestModuleFunctionSnapshot
    }

    AfterEach {
        $globalCommandsAfter = Get-TestGlobalCommandSnapshot
        $moduleFunctionsAfter = Get-TestModuleFunctionSnapshot
        Invoke-TestNativeEntryCleanup

        $globalCommandsAfter | Should -Be $script:GlobalCommandsBefore -Because 'a generator adds no global function, alias, or variable'
        $moduleFunctionsAfter | Should -Be $script:ModuleFunctionsBefore -Because 'a generator leaves the functions of CompleterActions as they were'
    }

    Context 'Binding and the generator string' {
        It 'declares the Generator set with a mandatory -CommandName that is not bound from the pipeline, and keeps CommandParameter the default' {
            $command = Get-Command -Name 'Register-Completer'
            $generatorSet = $command.ParameterSets | Where-Object -Property Name -EQ -Value 'Generator'
            $commandName = $generatorSet.Parameters | Where-Object -Property Name -EQ -Value 'CommandName'
            $fromGenerator = $generatorSet.Parameters | Where-Object -Property Name -EQ -Value 'FromGenerator'
            $commonParameters = [System.Management.Automation.PSCmdlet]::CommonParameters + [System.Management.Automation.PSCmdlet]::OptionalCommonParameters

            $command.DefaultParameterSet | Should -Be 'CommandParameter'
            @($generatorSet.Parameters.Name | Where-Object -FilterScript { $_ -notin $commonParameters } | Sort-Object) | Should -Be @('CommandName', 'Force', 'FromGenerator', 'PassThru')
            $commandName.IsMandatory | Should -BeTrue
            $commandName.ValueFromPipeline | Should -BeFalse
            $commandName.ValueFromPipelineByPropertyName | Should -BeFalse
            $fromGenerator.IsMandatory | Should -BeTrue
            $fromGenerator.ParameterType | Should -Be ([string])
            @($command.Parameters['FromGenerator'].ParameterSets.Keys) | Should -Be @('Generator')
        }

        It 'refuses -FromGenerator alone, with each parameter the Generator set excludes, and under a piped object, in a child process' {
            $probePath = Join-Path -Path $TestDrive -ChildPath 'binding.ps1'
            Set-Content -LiteralPath $probePath -Encoding utf8 -Value (@'
Import-Module -Name {Manifest}
$cases = [ordered] @{
    Alone       = { Register-Completer -FromGenerator 'g' }
    Native      = { Register-Completer -CommandName 'x' -FromGenerator 'g' -Native }
    Parameter   = { Register-Completer -CommandName 'x' -FromGenerator 'g' -ParameterName 'p' }
    ScriptBlock = { Register-Completer -CommandName 'x' -FromGenerator 'g' -ScriptBlock { } }
    Path        = { Register-Completer -CommandName 'x' -FromGenerator 'g' -Path 'x.ps1' }
    LiteralPath = { Register-Completer -CommandName 'x' -FromGenerator 'g' -LiteralPath 'x.ps1' }
    Lazy        = { Register-Completer -CommandName 'x' -FromGenerator 'g' -Lazy }
    Trusted     = { Register-Completer -CommandName 'x' -FromGenerator 'g' -Trusted }
    InputObject = { Register-Completer -CommandName 'x' -FromGenerator 'g' -InputObject ([pscustomobject] @{ CommandName = 'x'; Native = $true }) }
    Piped       = { [pscustomobject] @{ CommandName = 'x'; Native = $true } | Register-Completer -FromGenerator 'g' }
}
foreach ($case in $cases.GetEnumerator())
{
    try
    {
        & $case.Value
        '{0}=bound' -f $case.Key
    }
    catch
    {
        '{0}={1}' -f $case.Key, $_.FullyQualifiedErrorId
    }
}
'@).Replace('{Manifest}', (ConvertTo-TestQuotedText -Value $script:ManifestPath))

            $output = @(& $script:PwshPath -NoProfile -NonInteractive -File $probePath 2>&1 | ForEach-Object -Process { "$_" })

            $output | Should -Be @(
                'Alone=MissingMandatoryParameter,Register-Completer'
                'Native=AmbiguousParameterSet,Register-Completer'
                'Parameter=AmbiguousParameterSet,Register-Completer'
                'ScriptBlock=AmbiguousParameterSet,Register-Completer'
                'Path=AmbiguousParameterSet,Register-Completer'
                'LiteralPath=AmbiguousParameterSet,Register-Completer'
                'Lazy=AmbiguousParameterSet,Register-Completer'
                'Trusted=AmbiguousParameterSet,Register-Completer'
                'InputObject=AmbiguousParameterSet,Register-Completer'
                'Piped=MissingMandatoryParameter,Register-Completer'
            )
        }

        It 'runs the program with the arguments of the generator string as written' {
            $run = Write-TestGenerator -StandardOutput $script:ValidScriptBytes -ArgumentText 'completions powershell completion -s powershell --shell=pwsh "a b" ''c d'' --flag="a b" 5 1kb'

            $call = Invoke-TestRegistration -CommandName 'cagen' -Generator $run.Generator
            $marker = Get-Content -LiteralPath $run.MarkerPath -Raw | ConvertFrom-Json

            $call.Message | Should -BeNullOrEmpty
            @($call.Records.RuntimeKey) | Should -Be @('cagen')
            ConvertTo-Json -InputObject @($marker.Arguments) -Compress | Should -BeExactly (ConvertTo-Json -InputObject @('completions', 'powershell', 'completion', '-s', 'powershell', '--shell=pwsh', 'a b', 'c d', '--flag=a b', '5', '1kb') -Compress)
        }

        It 'refuses <Case> with the rule and its reason, and runs nothing' -TestCases @(
            @{ Case = 'an empty string'; Format = ''; Reason = 'The string is empty.' }
            @{ Case = 'more than one statement'; Format = '{0}; Write-Output b'; Reason = '* holds more than one statement.' }
            @{ Case = 'a pipeline'; Format = '{0} | Out-Null'; Reason = '* is a pipeline.' }
            @{ Case = 'a redirection'; Format = '{0} > out.txt'; Reason = '''> out.txt'' is a redirection.' }
            @{ Case = 'the dot operator'; Format = '. {1}'; Reason = '* uses the dot operator.' }
            @{ Case = 'a trailing &'; Format = '{0} &'; Reason = '* ends with &, which would run it as a background job.' }
            @{ Case = 'the stop-parsing token'; Format = '{0} --% a b'; Reason = '''--%'' is the stop-parsing token.' }
            @{ Case = 'a variable'; Format = '{0} $env:X'; Reason = '''$env:X'' is a variable.' }
            @{ Case = 'an expandable string'; Format = '{0} "a$x"'; Reason = '''"a$x"'' is an expandable string.' }
            @{ Case = 'an array'; Format = '{0} @(1)'; Reason = '''@(1)'' is an array.' }
            @{ Case = 'an attached argument'; Format = '{0} -s:powershell'; Reason = '''-s:powershell'' is a parameter with an attached argument.' }
            @{ Case = 'a quoted program path without &'; Format = '{1}'; Reason = '* does not parse: *' }
        ) {
            $run = Write-TestGenerator -StandardOutput $script:ValidScriptBytes
            $generator = $Format -f $run.Generator, $run.Generator.Substring(2)

            $call = Invoke-TestRegistration -CommandName 'cagen' -Generator $generator

            $call.Message | Should -BeLike ([WildcardPattern]::Escape("Failed to register completers from the generator '$generator'. $script:Rule ") + $Reason)
            $call.Records | Should -BeNullOrEmpty
            Test-Path -LiteralPath $run.MarkerPath | Should -BeFalse
            Get-Completer -CommandName 'cagen' -Native | Should -BeNullOrEmpty
        }
    }

    Context 'Running the generator' {
        It 'registers nothing when the generator <Case>' -TestCases @(
            @{ Case = 'exits with code 1 after printing a script'; Output = 'valid'; ErrorText = "first`nsecond`n"; ExitCode = 1; SleepSeconds = 0; HoldOutput = $false; Reason = 'exited with code 1. It wrote: first / second' }
            @{ Case = 'prints only blank text'; Output = 'blank'; ErrorText = ''; ExitCode = 0; SleepSeconds = 0; HoldOutput = $false; Reason = 'wrote no script to standard output.' }
            @{ Case = 'prints 1048577 bytes'; Output = 'over'; ErrorText = ''; ExitCode = 0; SleepSeconds = 0; HoldOutput = $false; Reason = 'wrote more than 1048576 bytes to standard output, the limit for a generator.' }
            @{ Case = 'prints a script and is still running at the 5-second deadline'; Output = 'valid'; ErrorText = ''; ExitCode = 0; SleepSeconds = 10; HoldOutput = $false; Reason = 'did not exit within 5 seconds and was stopped.' }
            @{ Case = 'prints a script and leaves a child holding standard output'; Output = 'valid'; ErrorText = ''; ExitCode = 0; SleepSeconds = 0; HoldOutput = $true; Reason = 'exited but left a process holding its output.' }
        ) {
            $text = switch ($Output)
            {
                'valid' { $script:ValidScript }
                'blank' { " `r`n`t`n" }
                'over' { Get-TestPaddedScript -Length 1048577 }
            }

            $run = Write-TestGenerator -StandardOutput ([System.Text.Encoding]::UTF8.GetBytes($text)) -StandardError ([System.Text.Encoding]::UTF8.GetBytes($ErrorText)) -ExitCode $ExitCode -SleepSeconds $SleepSeconds -HoldOutput:$HoldOutput

            try
            {
                $call = Invoke-TestRegistration -CommandName 'cagen' -Generator $run.Generator
            }
            finally
            {
                if ($HoldOutput)
                {
                    $heldChildId = [int] (Get-Content -LiteralPath $run.HoldIdPath -TotalCount 1)
                    Stop-Process -Id $heldChildId -Force -ErrorAction Ignore
                    Wait-Process -Id $heldChildId -Timeout 10 -ErrorAction Ignore
                }
            }

            $call.Message | Should -BeExactly "Failed to register completers from the generator '$($run.Generator)'. '$($run.CommandLine)' $Reason"
            $call.Records | Should -BeNullOrEmpty
            Get-Completer -CommandName 'cagen' -Native | Should -BeNullOrEmpty
        }

        It 'registers the target of a generator that prints <Case>' -TestCases @(
            @{ Case = 'exactly 1048576 bytes'; Warned = $false }
            @{ Case = 'UTF-16 LE with a byte-order mark'; Warned = $false }
            @{ Case = 'a script and a standard error line, with one warning'; Warned = $true }
        ) {
            $parameters = @{}
            switch -Wildcard ($Case)
            {
                'exactly*' { $parameters['StandardOutput'] = [System.Text.Encoding]::UTF8.GetBytes((Get-TestPaddedScript -Length 1048576)) }
                'UTF-16*' { $parameters['StandardOutput'] = [byte[]] (@(0xFF, 0xFE) + [System.Text.Encoding]::Unicode.GetBytes($script:ValidScript)) }
                'a script*' { $parameters['StandardOutput'] = $script:ValidScriptBytes; $parameters['StandardError'] = [System.Text.Encoding]::UTF8.GetBytes("note: deprecated flag`n") }
            }

            $run = Write-TestGenerator @parameters

            $call = Invoke-TestRegistration -CommandName 'cagen' -Generator $run.Generator

            $call.Message | Should -BeNullOrEmpty
            @($call.Records.RuntimeKey) | Should -Be @('cagen')
            (Get-Completer -CommandName 'cagen' -Native).Generator | Should -BeExactly $run.Generator

            if ($Warned)
            {
                $call.Warnings | Should -Be @("'$($run.CommandLine)' wrote to standard error: note: deprecated flag")
            }
            else
            {
                $call.Warnings | Should -BeNullOrEmpty
            }
        }

        It 'fails with the could-not-be-started text for a script on the PATH without the execute bit, and registers nothing' {
            if ($IsWindows)
            {
                Set-ItResult -Skipped -Because 'execute bits exist on Linux and macOS only'
                return
            }

            $directory = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
            $null = New-Item -ItemType Directory -Path $directory
            $programPath = Join-Path -Path $directory -ChildPath 'cagen'
            Set-Content -LiteralPath $programPath -Value @('#!/bin/sh', "printf '%s\n' `"$($script:ValidScript.TrimEnd())`"")
            $savedPath = $env:PATH

            try
            {
                $env:PATH = $directory
                $call = Invoke-TestRegistration -CommandName 'cagen' -Generator 'cagen'
            }
            finally
            {
                $env:PATH = $savedPath
            }

            $call.Message | Should -Match ('^' + [regex]::Escape("Failed to register completers from the generator 'cagen'. '$programPath' could not be started: "))
            $call.Records | Should -BeNullOrEmpty
            Get-Completer -CommandName 'cagen' -Native | Should -BeNullOrEmpty
        }
    }

    Context 'Checking the printed text' {
        It 'refuses a printed bash script with the parse-error text' {
            $text = "# bash completion for cacheck`n__cacheck_debug()`n{`n    if [[ -n `${BASH_COMP_DEBUG_FILE-} ]]; then`n        echo `"`$*`"`n    fi`n}`ncomplete -o default -F __start_cacheck cacheck`n"
            $tokens = $null
            $parseErrors = $null
            $null = [System.Management.Automation.Language.Parser]::ParseInput($text, [ref] $tokens, [ref] $parseErrors)
            $run = Get-TestTextGenerator -Text $text

            $call = Invoke-TestRegistration -CommandName 'cacheck' -Generator $run.Generator

            $call.Message | Should -BeExactly ("Failed to register completers from the generator '{0}'. The output of the generator is not a PowerShell script: {1} parse errors, the first at line {2}, column {3}: {4}" -f $run.Generator, $parseErrors.Count, $parseErrors[0].Extent.StartLineNumber, $parseErrors[0].Extent.StartColumnNumber, $parseErrors[0].Message)
            Get-Completer -CommandName 'cacheck' -Native | Should -BeNullOrEmpty
        }

        It 'refuses a script that writes a second marker and then <Case>, before any of it runs' -TestCases @(
            @{ Case = 'defines function TabExpansion'; Definition = 'function TabExpansion { }'; Reason = "The output of the generator defines the function 'TabExpansion', which would replace PowerShell's completion entry point." }
            @{ Case = 'defines filter TabExpansion2'; Definition = 'filter TabExpansion2 { $_ }'; Reason = "The output of the generator defines the function 'TabExpansion2', which would replace PowerShell's completion entry point." }
            @{ Case = 'defines function script:TabExpansion2'; Definition = 'function script:TabExpansion2 { }'; Reason = "The output of the generator defines the function 'TabExpansion2', which would replace PowerShell's completion entry point." }
            @{ Case = 'defines function global:x'; Definition = 'function global:x { }'; Reason = "The output of the generator defines the global function 'x'." }
        ) {
            $secondMarkerPath = Join-Path -Path $TestDrive -ChildPath ('{0}.txt' -f [guid]::NewGuid().ToString('N'))
            $run = Get-TestTextGenerator -Text ("Set-Content -LiteralPath {0} -Value 'ran'`n{1}`nRegister-ArgumentCompleter -Native -CommandName 'cacheck' -ScriptBlock {{ 'x' }}`n" -f (ConvertTo-TestQuotedText -Value $secondMarkerPath), $Definition)

            $call = Invoke-TestRegistration -CommandName 'cacheck' -Generator $run.Generator

            $call.Message | Should -BeExactly "Failed to register completers from the generator '$($run.Generator)'. $Reason"
            Test-Path -LiteralPath $run.MarkerPath | Should -BeTrue -Because 'the generator itself ran'
            Test-Path -LiteralPath $secondMarkerPath | Should -BeFalse -Because 'none of the printed script ran'
            Get-Completer -CommandName 'cacheck' -Native | Should -BeNullOrEmpty
        }

        It 'refuses a script that registers, writes a second marker, and holds <Statement> <Where>, and leaves the caller''s loop labeled outer running' -TestCases @(
            @{ Statement = 'break outer'; Where = 'at the top level'; Completer = "'x'"; Line = 'break outer' }
            @{ Statement = 'continue outer'; Where = 'at the top level'; Completer = "'x'"; Line = 'continue outer' }
            @{ Statement = 'break outer'; Where = 'inside the completer'; Completer = "break outer; 'x'"; Line = '' }
            @{ Statement = 'break $label'; Where = 'at the top level'; Completer = "'x'"; Line = 'break $label' }
        ) {
            $secondMarkerPath = Join-Path -Path $TestDrive -ChildPath ('{0}.txt' -f [guid]::NewGuid().ToString('N'))
            $run = Get-TestTextGenerator -Text ("Register-ArgumentCompleter -Native -CommandName 'cacheck' -ScriptBlock {{ {0} }}`nSet-Content -LiteralPath {1} -Value 'ran'`n{2}`n" -f $Completer, (ConvertTo-TestQuotedText -Value $secondMarkerPath), $Line)
            $calls = [System.Collections.Generic.List[object]]::new()

            :outer foreach ($pass in 1..3)
            {
                $calls.Add((Invoke-TestRegistration -CommandName 'cacheck' -Generator $run.Generator))
            }

            $calls | Should -HaveCount 3 -Because 'the refused text runs nothing, so every pass of the loop runs to its end'
            @($calls.Message | Select-Object -Unique) | Should -Be @("Failed to register completers from the generator '$($run.Generator)'. The output of the generator contains '$Statement', whose label no enclosing loop in the text defines, so it would end a loop outside the script.")
            Test-Path -LiteralPath $secondMarkerPath | Should -BeFalse -Because 'none of the printed script ran'
            Get-Completer -CommandName 'cacheck' -Native | Should -BeNullOrEmpty
        }

        It 'registers a script whose loop labeled outer holds break outer' {
            $run = Get-TestTextGenerator -Text ":outer foreach (`$pass in 1, 2) {`n    Register-ArgumentCompleter -Native -CommandName 'cacheck' -ScriptBlock { 'labeled-match' }`n    break outer`n}`n"

            $call = Invoke-TestRegistration -CommandName 'cacheck' -Generator $run.Generator

            $call.Message | Should -BeNullOrEmpty
            @($call.Records.RuntimeKey) | Should -Be @('cacheck')
            @(Test-CompleterRegistration -CommandName 'cacheck' -Native -InputText 'cacheck ' -TargetOnly).CompletionText | Should -Be @('labeled-match')
        }

        It 'refuses Write-Output ''hello'' with the calls-neither text and prints nothing' {
            $run = Get-TestTextGenerator -Text "Write-Output 'hello'`n"
            $message = $null

            $streams = @(
                try
                {
                    Register-Completer -CommandName 'cacheck' -FromGenerator $run.Generator -ErrorAction Continue *>&1
                }
                catch
                {
                    $message = $_.Exception.Message
                }
            )

            $message | Should -BeExactly "Failed to register completers from the generator '$($run.Generator)'. The output of the generator calls neither Register-ArgumentCompleter nor Invoke-Expression, so it registers no completer."
            $streams | Should -BeNullOrEmpty
        }

        It 'registers a script that reaches Register-ArgumentCompleter only through iex' {
            $run = Get-TestTextGenerator -Text "'Register-ArgumentCompleter -Native -CommandName cacheck -ScriptBlock { ''iex-match'' }' | iex`n"

            $call = Invoke-TestRegistration -CommandName 'cacheck' -Generator $run.Generator

            $call.Message | Should -BeNullOrEmpty
            @(Test-CompleterRegistration -CommandName 'cacheck' -Native -InputText 'cacheck ' -TargetOnly).CompletionText | Should -Be @('iex-match')
        }
    }

    Context 'Capture shapes' {
        It 'registers the one native target of the <Shape> shape, which completes <Line> as its script does' -TestCases @(
            @{ Shape = 'clap'; Name = 'clapdemo'; Line = 'clapdemo '; Texts = @('build', 'run'); Neutralized = @() }
            @{ Shape = 'cobra'; Name = 'cobrademo'; Line = 'cobrademo pr '; Texts = @('checkout', 'create', 'list'); Neutralized = @() }
            @{ Shape = 'just'; Name = 'justdemo'; Line = 'justdemo '; Texts = @('recipe-build', 'recipe-test'); Neutralized = @() }
            @{ Shape = 'typer'; Name = 'typerdemo'; Line = 'typerdemo s'; Texts = @('serve', 'status'); Neutralized = @('Import-Module', 'Set-PSReadLineKeyHandler') }
        ) {
            $shape = Get-TestShapeGenerator -Shape $Shape

            $call = Invoke-TestRegistration -CommandName $Name -Generator $shape.Generator

            $call.Message | Should -BeNullOrEmpty
            @($call.Records.RuntimeKey) | Should -Be @($Name)
            $call.Verbose[2] | Should -BeExactly "Captured 1 registrations from the output of '$($shape.Generator)': '$Name'."
            @($call.Warnings) | Should -Be @($Neutralized | ForEach-Object -Process { "The script the generator '$($shape.Generator)' printed called $_, which CompleterActions did not run: a generated script may not change PSReadLine, import modules, or define global aliases." })
            @(Test-CompleterRegistration -CommandName $Name -Native -InputText $Line -TargetOnly).CompletionText | Should -Be $Texts
            [System.Environment]::GetEnvironmentVariable('CAJUSTDEMO_COMPLETE') | Should -BeNullOrEmpty
        }

        It 'neutralises each of the six commands with one warning, and keeps an alias set without a scope for its completer' {
            if ($null -eq (Get-Module -Name 'PSReadLine'))
            {
                Set-ItResult -Skipped -Because 'PSReadLine is not loaded in this session'
                return
            }

            $run = Get-TestTextGenerator -Text $script:NeutralizingScript
            $before = Get-TestPSReadLineSnapshot

            $call = Invoke-TestRegistration -CommandName 'cacheck' -Generator $run.Generator
            $after = Get-TestPSReadLineSnapshot

            $call.Message | Should -BeNullOrEmpty
            @($call.Warnings) | Should -Be @('Import-Module', 'Set-PSReadLineKeyHandler', 'Remove-PSReadLineKeyHandler', 'Set-PSReadLineOption', 'Set-Alias', 'New-Alias' | ForEach-Object -Process { "The script the generator '$($run.Generator)' printed called $_, which CompleterActions did not run: a generated script may not change PSReadLine, import modules, or define global aliases." })
            $after.KeyHandlers | Should -Be $before.KeyHandlers
            $after.Options | Should -BeExactly $before.Options
            Get-Alias -Name 'zzca', 'zzcanew' -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
            @(Test-CompleterRegistration -CommandName 'cacheck' -Native -InputText 'cacheck ' -TargetOnly).CompletionText | Should -Be @('neutral-alias-match')
        }

        It 'returns the match of a captured completer that writes an error first, and lets a completer reach the real Register-ArgumentCompleter at tab time' {
            $run = Get-TestTextGenerator -Text $script:TabTimeScript
            $call = Invoke-TestRegistration -CommandName 'caerror', 'catabtime' -Generator $run.Generator

            # The completers run under the session's preference, which the suite may have set to Stop.
            $savedPreference = (Get-Variable -Name 'ErrorActionPreference' -Scope Global).Value
            try
            {
                Set-Variable -Name 'ErrorActionPreference' -Scope Global -Value 'Continue'
                $errorMatches = @(Test-CompleterRegistration -CommandName 'caerror' -Native -InputText 'caerror ' -TargetOnly)
                $tabTimeMatches = @(Test-CompleterRegistration -CommandName 'catabtime' -Native -InputText 'catabtime ' -TargetOnly)
            }
            finally
            {
                Set-Variable -Name 'ErrorActionPreference' -Scope Global -Value $savedPreference
            }

            $call.Message | Should -BeNullOrEmpty
            @($errorMatches.CompletionText) | Should -Be @('caerror-match')
            @($tabTimeMatches.CompletionText) | Should -Be @('catabtime-match')
            (Get-Completer -CommandName 'catabtimeinner' -Native).Source | Should -Be 'Discovered'
        }
    }

    Context 'PSReadLine' {
        It 'leaves the PSReadLine key handlers unchanged across registering every capture fixture and measuring its targets' {
            if ($null -eq (Get-Module -Name 'PSReadLine'))
            {
                Set-ItResult -Skipped -Because 'PSReadLine is not loaded in this session'
                return
            }

            $registrations = @(
                @{ Names = @('clapdemo'); Generator = (Get-TestShapeGenerator -Shape 'clap').Generator }
                @{ Names = @('cobrademo'); Generator = (Get-TestShapeGenerator -Shape 'cobra').Generator }
                @{ Names = @('justdemo'); Generator = (Get-TestShapeGenerator -Shape 'just').Generator }
                @{ Names = @('typerdemo'); Generator = (Get-TestShapeGenerator -Shape 'typer').Generator }
                @{ Names = @('cacheck'); Generator = (Get-TestTextGenerator -Text $script:NeutralizingScript).Generator }
                @{ Names = @('caerror', 'catabtime'); Generator = (Get-TestTextGenerator -Text $script:TabTimeScript).Generator }
            )
            $names = @($registrations | ForEach-Object -Process { $_.Names })
            $before = @(Get-PSReadLineKeyHandler -Bound -Unbound | ForEach-Object -Process { '{0}={1}' -f $_.Key, $_.Function })

            $messages = @(
                foreach ($registration in $registrations)
                {
                    (Invoke-TestRegistration -CommandName $registration.Names -Generator $registration.Generator).Message
                }
            )
            $records = @(Measure-Completer -CommandName $names -Native)

            $after = @(Get-PSReadLineKeyHandler -Bound -Unbound | ForEach-Object -Process { '{0}={1}' -f $_.Key, $_.Function })
            @($messages | Where-Object -FilterScript { $_ }) | Should -BeNullOrEmpty
            @($records.RuntimeKey) | Should -Be $names
            @($records.State) | Should -Be @($names | ForEach-Object -Process { 'Active' })
            @($records.ResultCount) | Should -Be @(2, 3, 2, 2, 1, 1, 1)
            @($records.ErrorCount) | Should -Be @(0, 0, 0, 0, 0, 1, 0)
            $before.Count | Should -BeGreaterThan 0
            $after | Should -Be $before
        }
    }

    Context 'Capture failures' {
        It 'fails a script that <Case> with its text, and registers nothing' -TestCases @(
            @{ Case = 'throws'; Text = "Register-ArgumentCompleter -Native -CommandName 'cafail' -ScriptBlock { 'x' }`nthrow 'cafail thrown'"; Reason = 'The script the generator printed failed: cafail thrown' }
            @{ Case = 'writes a non-terminating error'; Text = "Write-Error -Message 'cafail written'`nRegister-ArgumentCompleter -Native -CommandName 'cafail' -ScriptBlock { 'x' }"; Reason = 'The script the generator printed failed: cafail written' }
            @{ Case = 'registers no completer'; Text = "Invoke-Expression -Command '`$null = 1'"; Reason = 'The script the generator printed registered no completer.' }
        ) {
            $run = Get-TestTextGenerator -Text $Text

            $call = Invoke-TestRegistration -CommandName 'cafail' -Generator $run.Generator

            $call.Message | Should -BeExactly "Failed to register completers from the generator '$($run.Generator)'. $Reason"
            $call.Records | Should -BeNullOrEmpty
            Get-Completer -CommandName 'cafail' -Native | Should -BeNullOrEmpty
        }

        It 'puts CAJUSTDEMO_COMPLETE back as it was, <Before>, when the second stage of the just shape fails' -TestCases @(
            @{ Before = 'not set'; Value = $null }
            @{ Before = 'set to before'; Value = 'before' }
        ) {
            $shape = Get-TestShapeGenerator -Shape 'just'
            $generator = "$($shape.Generator) fail"

            try
            {
                [System.Environment]::SetEnvironmentVariable('CAJUSTDEMO_COMPLETE', $(if ($null -eq $Value) { [NullString]::Value } else { $Value }))
                $call = Invoke-TestRegistration -CommandName 'justdemo' -Generator $generator
                $after = [System.Environment]::GetEnvironmentVariable('CAJUSTDEMO_COMPLETE')
            }
            finally
            {
                [System.Environment]::SetEnvironmentVariable('CAJUSTDEMO_COMPLETE', [NullString]::Value)
            }

            $call.Message | Should -BeExactly "Failed to register completers from the generator '$generator'. The script the generator printed failed: The second stage of justdemo failed."
            $after | Should -Be $Value
            Get-Completer -CommandName 'justdemo' -Native | Should -BeNullOrEmpty
        }

        It 'ends the text at a top-level <Statement> and registers what it recorded, leaving the caller''s loop running' -TestCases @(
            @{ Statement = 'break' }
            @{ Statement = 'continue' }
            @{ Statement = 'exit 7' }
        ) {
            $run = Get-TestTextGenerator -Text "Register-ArgumentCompleter -Native -CommandName 'caflow' -ScriptBlock { 'x' }`n$Statement`nthrow 'caflow ran on'"
            $calls = [System.Collections.Generic.List[object]]::new()

            foreach ($pass in 1, 2)
            {
                $calls.Add((Invoke-TestRegistration -CommandName 'caflow' -Generator $run.Generator))
            }

            $calls | Should -HaveCount 2 -Because 'the statement ends the text, not this loop'
            @($calls.Message | Where-Object -FilterScript { $_ }) | Should -BeNullOrEmpty
            @($calls.Records.RuntimeKey) | Should -Be @('caflow', 'caflow')
            (Get-Completer -CommandName 'caflow' -Native).Generator | Should -BeExactly $run.Generator
        }

        It 'fails a text that reaches a top-level <Statement> before it registers anything, and puts back the variable it set' -TestCases @(
            @{ Statement = 'break' }
            @{ Statement = 'continue' }
        ) {
            $run = Get-TestTextGenerator -Text "`$env:CAFLOW_TEST = 'set'`n$Statement`nRegister-ArgumentCompleter -Native -CommandName 'caflow' -ScriptBlock { 'x' }"
            $calls = [System.Collections.Generic.List[object]]::new()

            try
            {
                foreach ($pass in 1)
                {
                    $calls.Add((Invoke-TestRegistration -CommandName 'caflow' -Generator $run.Generator))
                }

                $after = [System.Environment]::GetEnvironmentVariable('CAFLOW_TEST')
            }
            finally
            {
                [System.Environment]::SetEnvironmentVariable('CAFLOW_TEST', [NullString]::Value)
            }

            $calls | Should -HaveCount 1
            $calls[0].Message | Should -BeExactly "Failed to register completers from the generator '$($run.Generator)'. The script the generator printed registered no completer."
            $after | Should -BeNullOrEmpty
            Get-Completer -CommandName 'caflow' -Native | Should -BeNullOrEmpty
        }

        It 'puts back the variable the text set when a labeled break it runs through Invoke-Expression leaves the call, and registers nothing' {
            # The checks refuse a labeled break in the printed text itself; text passed to Invoke-Expression is not checked.
            $run = Get-TestTextGenerator -Text "`$env:CAFLOW_TEST = 'set'`nRegister-ArgumentCompleter -Native -CommandName 'caflow' -ScriptBlock { 'x' }`nInvoke-Expression 'break caflowouter'"

            try
            {
                :caflowouter foreach ($pass in 1)
                {
                    $null = Invoke-TestRegistration -CommandName 'caflow' -Generator $run.Generator
                }

                $after = [System.Environment]::GetEnvironmentVariable('CAFLOW_TEST')
            }
            finally
            {
                [System.Environment]::SetEnvironmentVariable('CAFLOW_TEST', [NullString]::Value)
            }

            $after | Should -BeNullOrEmpty
            Get-Completer -CommandName 'caflow' -Native | Should -BeNullOrEmpty
        }
    }

    Context 'Targets' {
        It 'registers only cademo for -CommandName cademo, with a verbose line for each of the four registrations it does not name' {
            $shape = Get-TestShapeGenerator -Shape 'cademo'
            $others = @("'cademo2'", "'cademo' / 'Mode' (parameter)", "'Shared' (every command)", '(native fallback)')

            $call = Invoke-TestRegistration -CommandName 'cademo' -Generator $shape.Generator

            $call.Message | Should -BeNullOrEmpty
            @($call.Records.RuntimeKey) | Should -Be @('cademo')
            @($call.Verbose | Select-Object -Skip 2) | Should -Be @(
                "Captured 5 registrations from the output of '$($shape.Generator)': 'cademo', 'cademo2', 'cademo' / 'Mode' (parameter), 'Shared' (every command), (native fallback)."
                $others | ForEach-Object -Process { "The generator '$($shape.Generator)' also registers $_, which -CommandName does not name, so it was not registered." }
                "Registered 'cademo' from the generator '$($shape.Generator)'."
            )
            Get-Completer -CommandName 'cademo2' -Native | Should -BeNullOrEmpty
            Get-Completer -CommandName 'cademo' -ParameterName 'Mode' | Should -BeNullOrEmpty
        }

        It 'returns <Expected> for -CommandName <Names>' -TestCases @(
            @{ Names = @('cademo2', 'cademo'); Expected = @('cademo2', 'cademo') }
            @{ Names = @('cademo', 'cademo'); Expected = @('cademo') }
            @{ Names = @('CADEMO'); Expected = @('CADEMO') }
        ) {
            $call = Invoke-TestRegistration -CommandName $Names -Generator (Get-TestShapeGenerator -Shape 'cademo').Generator

            $call.Message | Should -BeNullOrEmpty
            @($call.Records.RuntimeKey) | Should -BeExactly $Expected
            @(Get-Completer -State Active | Where-Object -Property Source -EQ -Value 'Managed' | ForEach-Object -MemberName RuntimeKey | Sort-Object) | Should -BeExactly @($Expected | Sort-Object)
        }

        It 'fails -CommandName cademo3 with the list of what the script registers' {
            $shape = Get-TestShapeGenerator -Shape 'cademo'

            $call = Invoke-TestRegistration -CommandName 'cademo3' -Generator $shape.Generator

            $call.Message | Should -BeExactly "Failed to register completers from the generator '$($shape.Generator)'. The script the generator printed does not register a native completer for 'cademo3'. It registers: 'cademo', 'cademo2', 'cademo' / 'Mode' (parameter), 'Shared' (every command), (native fallback)."
            @(Get-Completer -State Active) | Should -BeNullOrEmpty
        }
    }

    Context 'All or none, the same generator again, and -Force' {
        It 'fails -CommandName cademo, cademo2 over an unmanaged entry for cademo2, and leaves cademo unregistered' {
            $shape = Get-TestShapeGenerator -Shape 'cademo'
            $unmanaged = { 'unmanaged' }
            Register-ArgumentCompleter -Native -CommandName 'cademo2' -ScriptBlock $unmanaged

            $call = Invoke-TestRegistration -CommandName 'cademo', 'cademo2' -Generator $shape.Generator

            $call.Message | Should -BeExactly "Failed to register completers from the generator '$($shape.Generator)'. A runtime completer registration already exists for 'cademo2'. Use -Force to replace it."
            Get-Completer -CommandName 'cademo' -Native | Should -BeNullOrEmpty
            [object]::ReferenceEquals((Get-TestRuntimeBlock -Name 'cademo2'), $unmanaged) | Should -BeTrue
        }

        It 'restores the earlier state of the first target when the runtime write of the second fails' {
            $shape = Get-TestShapeGenerator -Shape 'cademo'
            $earlier = Register-Completer -CommandName 'cademo' -Native -ScriptBlock { 'earlier' } -PassThru

            & (Get-Module -Name 'CompleterActions') {
                $script:TestRuntimeWriteFunction = ${function:Add-RuntimeCompleterRegistration}

                function script:Add-RuntimeCompleterRegistration
                {
                    param($Target, $ScriptBlock, $Runtime)

                    if ($Target.RuntimeKey -eq 'cademo2')
                    {
                        throw 'forced runtime write failure'
                    }

                    & $script:TestRuntimeWriteFunction @PSBoundParameters
                }
            }

            $call = Invoke-TestRegistration -CommandName 'cademo', 'cademo2' -Generator $shape.Generator -Force
            $kept = Get-Completer -CommandName 'cademo' -Native

            $call.Message | Should -BeExactly "Failed to register completers from the generator '$($shape.Generator)'. Failed to register the completer 'cademo2'. forced runtime write failure"
            $kept.State | Should -Be 'Active'
            $kept.Generator | Should -BeExactly ''
            [object]::ReferenceEquals($kept.ScriptBlock, $earlier.ScriptBlock) | Should -BeTrue
            [object]::ReferenceEquals((Get-TestRuntimeBlock -Name 'cademo'), $earlier.ScriptBlock) | Should -BeTrue
            Get-Completer -CommandName 'cademo2' -Native | Should -BeNullOrEmpty
        }

        It 'returns equal records for the same call twice and keeps the runtime entries of the first call' {
            $shape = Get-TestShapeGenerator -Shape 'cademo'
            $first = Invoke-TestRegistration -CommandName 'cademo', 'cademo2' -Generator $shape.Generator
            $runtimeBlocks = @(Get-TestRuntimeBlock -Name 'cademo'; Get-TestRuntimeBlock -Name 'cademo2')

            $second = Invoke-TestRegistration -CommandName 'cademo', 'cademo2' -Generator $shape.Generator

            $first.Message | Should -BeNullOrEmpty
            $second.Message | Should -BeNullOrEmpty
            $second.Records | Should -HaveCount 2

            for ($index = 0; $index -lt 2; $index++)
            {
                foreach ($property in 'Key', 'RuntimeKey', 'CommandName', 'IsNative', 'Source', 'State', 'Trusted', 'ScriptPath', 'ScriptText', 'Generator')
                {
                    $second.Records[$index].$property | Should -BeExactly $first.Records[$index].$property -Because "the second call returns the record of the first ($property)"
                }

                [object]::ReferenceEquals($second.Records[$index].ScriptBlock, $first.Records[$index].ScriptBlock) | Should -BeTrue
                [object]::ReferenceEquals($second.Records[$index].ImportModule, $first.Records[$index].ImportModule) | Should -BeTrue
            }

            [object]::ReferenceEquals((Get-TestRuntimeBlock -Name 'cademo'), $runtimeBlocks[0]) | Should -BeTrue
            [object]::ReferenceEquals((Get-TestRuntimeBlock -Name 'cademo2'), $runtimeBlocks[1]) | Should -BeTrue
            @($second.Verbose | Select-Object -Last 2) | Should -Be @(
                "'cademo' is already registered from the generator '$($shape.Generator)'."
                "'cademo2' is already registered from the generator '$($shape.Generator)'."
            )
        }

        It 'needs -Force over <Case>, and -Force replaces the target' -TestCases @(
            @{ Case = 'a changed completer text'; Setup = 'Changed'; Reason = "A module-managed completer registration already exists for 'cademo'. Use -Force to replace it." }
            @{ Case = 'a completer text that differs only in case'; Setup = 'TextCase'; Reason = "A module-managed completer registration already exists for 'cademo'. Use -Force to replace it." }
            @{ Case = 'another generator string for the same program'; Setup = 'Other'; Reason = "A module-managed completer registration already exists for 'cademo'. Use -Force to replace it." }
            @{ Case = 'a generator string that differs only in case'; Setup = 'GeneratorCase'; Reason = "A module-managed completer registration already exists for 'cademo'. Use -Force to replace it." }
            @{ Case = 'a Stale generator record'; Setup = 'Stale'; Reason = "The module-managed completer registration for 'cademo' is stale: the runtime registration was replaced or removed outside this module. Use -Force to replace the live registration and reconcile the managed record." }
            @{ Case = 'a Register-Completer -ScriptBlock record'; Setup = 'ScriptBlock'; Reason = "A module-managed completer registration already exists for 'cademo'. Use -Force to replace it." }
        ) {
            $shape = Get-TestShapeGenerator -Shape 'cademo'
            $generator = $shape.Generator

            if ($Setup -eq 'ScriptBlock')
            {
                Register-Completer -CommandName 'cademo' -Native -ScriptBlock { 'own' }
            }
            else
            {
                (Invoke-TestRegistration -CommandName 'cademo' -Generator $generator).Message | Should -BeNullOrEmpty
            }

            switch ($Setup)
            {
                'Stale' { Register-ArgumentCompleter -Native -CommandName 'cademo' -ScriptBlock { 'outside' } }
                'Other' { $generator = "$generator other" }
                # The fixture's shape switch ignores case, so the program prints the same text.
                'GeneratorCase' { $generator = $generator.Replace(' cademo ', ' CADEMO ') }
            }

            try
            {
                switch ($Setup)
                {
                    'Changed' { [System.Environment]::SetEnvironmentVariable('CADEMO_FIXTURE_VERSION', '2') }
                    'TextCase' { [System.Environment]::SetEnvironmentVariable('CADEMO_FIXTURE_VERSION', 'case') }
                }

                $refused = Invoke-TestRegistration -CommandName 'cademo' -Generator $generator
                $forced = Invoke-TestRegistration -CommandName 'cademo' -Generator $generator -Force
            }
            finally
            {
                [System.Environment]::SetEnvironmentVariable('CADEMO_FIXTURE_VERSION', [NullString]::Value)
            }

            $expectedTexts = switch ($Setup)
            {
                'Changed' { @('cademo-three') }
                'TextCase' { @('CADEMO-ONE', 'CADEMO-TWO') }
                default { @('cademo-one', 'cademo-two') }
            }

            $refused.Message | Should -BeExactly "Failed to register completers from the generator '$generator'. $Reason"
            $refused.Records | Should -BeNullOrEmpty
            $forced.Message | Should -BeNullOrEmpty
            $forced.Records[0].State | Should -Be 'Active'
            $forced.Records[0].Generator | Should -BeExactly $generator
            [object]::ReferenceEquals((Get-TestRuntimeBlock -Name 'cademo'), $forced.Records[0].ScriptBlock) | Should -BeTrue
            @(Test-CompleterRegistration -CommandName 'cademo' -Native -InputText 'cademo ' -TargetOnly).CompletionText | Should -BeExactly $expectedTexts
        }
    }

    Context '-WhatIf and -Confirm' {
        It 'prints one What if line in a child process, and runs and registers nothing' {
            $shape = Get-TestShapeGenerator -Shape 'clap'
            $probePath = Join-Path -Path $TestDrive -ChildPath 'whatif.ps1'
            Set-Content -LiteralPath $probePath -Encoding utf8 -Value @(
                'Import-Module -Name {0}' -f (ConvertTo-TestQuotedText -Value $script:ManifestPath)
                'Register-Completer -CommandName clapdemo, clapdemo2 -FromGenerator {0} -WhatIf' -f (ConvertTo-TestQuotedText -Value $shape.Generator)
                '''Registered: '' + @(Get-Completer | Where-Object -Property CommandName -Like -Value ''clapdemo*'').Count'
            )

            $output = @(& $script:PwshPath -NoProfile -NonInteractive -File $probePath 2>&1 | ForEach-Object -Process { "$_" })

            $output | Should -Be @(
                "What if: Performing the operation ""Register completers from the output of '$($shape.CommandLine)'"" on target ""clapdemo, clapdemo2""."
                'Registered: 0'
            )
            Test-Path -LiteralPath $shape.MarkerPath | Should -BeFalse
        }

        It 'fails a refused string and an unknown program under -WhatIf with their texts' {
            $name = 'zz_nogenerator_{0}' -f ([guid]::NewGuid().ToString('N').Substring(0, 8))

            $refused = { Register-Completer -CommandName 'clapdemo' -FromGenerator 'tool | more' -WhatIf } | Should -Throw -PassThru
            $unknown = { Register-Completer -CommandName 'clapdemo' -FromGenerator "$name completion powershell" -WhatIf } | Should -Throw -PassThru

            $refused.Exception.Message | Should -BeExactly "Failed to register completers from the generator 'tool | more'. $script:Rule 'tool | more' is a pipeline."
            $unknown.Exception.Message | Should -BeExactly "Failed to register completers from the generator '$name completion powershell'. The program '$name' was not found as an application."
        }

        It 'runs and registers nothing when -Confirm is declined, in a child process' {
            $shape = Get-TestShapeGenerator -Shape 'clap'
            $probePath = Join-Path -Path $TestDrive -ChildPath 'confirm.ps1'
            Set-Content -LiteralPath $probePath -Encoding utf8 -Value @(
                'Import-Module -Name {0}' -f (ConvertTo-TestQuotedText -Value $script:ManifestPath)
                'Register-Completer -CommandName clapdemo -FromGenerator {0} -Confirm' -f (ConvertTo-TestQuotedText -Value $shape.Generator)
                '''Registered: '' + @(Get-Completer | Where-Object -Property CommandName -EQ -Value ''clapdemo'').Count'
            )

            $output = @('n' | & $script:PwshPath -NoProfile -NoLogo -File $probePath 2>&1 | ForEach-Object -Process { "$_" })

            $LASTEXITCODE | Should -Be 0 -Because ($output -join [Environment]::NewLine)
            $output -join [Environment]::NewLine | Should -Match '(?m)(?:^|"\):)n\s*$' -Because 'the host echoes the answer the prompt consumed, on its own line on Windows and after the prompt text on Linux'
            $output | Should -Contain 'Registered: 0'
            Test-Path -LiteralPath $shape.MarkerPath | Should -BeFalse
        }
    }

    Context 'The record' {
        It 'returns one Active, Managed, trusted record that carries the generator and its capture module, with the verbose lines in order, and Unregister-Completer removes it' {
            $shape = Get-TestShapeGenerator -Shape 'clap'

            $call = Invoke-TestRegistration -CommandName 'clapdemo' -Generator $shape.Generator
            $record = $call.Records[0]

            $call.Message | Should -BeNullOrEmpty
            $call.Records | Should -HaveCount 1
            $record | Should -BeOfType ([CompleterActions.CompleterRegistration])
            $record.RuntimeKey | Should -BeExactly 'clapdemo'
            $record.IsNative | Should -BeTrue
            $record.State | Should -Be 'Active'
            $record.Source | Should -Be 'Managed'
            $record.IsManaged | Should -BeTrue
            $record.Trusted | Should -BeTrue
            $record.ScriptPath | Should -BeNullOrEmpty
            $record.Generator | Should -BeExactly $shape.Generator
            $record.ImportModule | Should -Not -BeNullOrEmpty
            $record.ImportModule.Name | Should -Not -Be 'CompleterActions'
            [object]::ReferenceEquals($record.ScriptBlock.Module, $record.ImportModule) | Should -BeTrue
            $record.ScriptText | Should -BeExactly $record.ScriptBlock.ToString()
            $call.Verbose | Should -HaveCount 4
            $call.Verbose[0] | Should -BeExactly "Resolved '$script:PwshPath' to the application '$script:PwshPath'."
            $call.Verbose[1] | Should -Match ('^' + [regex]::Escape("Ran '$($shape.CommandLine)': exit 0, ") + '[0-9]+ bytes, [0-9]+ ms\.$')
            $call.Verbose[2] | Should -BeExactly "Captured 1 registrations from the output of '$($shape.Generator)': 'clapdemo'."
            $call.Verbose[3] | Should -BeExactly "Registered 'clapdemo' from the generator '$($shape.Generator)'."

            Unregister-Completer -CommandName 'clapdemo' -Native -Confirm:$false

            Get-Completer -CommandName 'clapdemo' -Native | Should -BeNullOrEmpty
        }

        It 'returns the record Stale with its Generator after Register-ArgumentCompleter replaces the entry' {
            $shape = Get-TestShapeGenerator -Shape 'clap'
            $null = Invoke-TestRegistration -CommandName 'clapdemo' -Generator $shape.Generator
            Register-ArgumentCompleter -Native -CommandName 'clapdemo' -ScriptBlock { 'outside' }

            $stale = Get-Completer -CommandName 'clapdemo' -Native | Where-Object -Property Source -EQ -Value 'Managed'

            $stale.State | Should -Be 'Stale'
            $stale.Generator | Should -BeExactly $shape.Generator
        }

        It 'keeps Trusted True for a piped object that is not a registration record but has a Generator property, as 3.1.0 does' {
            $inputObject = [pscustomobject] @{ CommandName = 'cagen'; Native = $true; ScriptBlock = { 'c' }; Trusted = $true; Generator = 'something' }

            $record = $inputObject | Register-Completer -PassThru

            $record.Trusted | Should -BeTrue
            $record.Generator | Should -BeExactly ''
            (Get-Completer -CommandName 'cagen' -Native).Trusted | Should -BeTrue
        }
    }

    Context 'Generator records in the other commands' {
        BeforeEach {
            $script:CademoShape = Get-TestShapeGenerator -Shape 'cademo'
            $script:CademoCall = Invoke-TestRegistration -CommandName 'cademo', 'cademo2' -Generator $script:CademoShape.Generator
            $script:CademoCall.Message | Should -BeNullOrEmpty
        }

        It 'returns a generator record from Get-Completer -State Active and completes it through Test-CompleterRegistration -TargetOnly' {
            $record = Get-Completer -State Active | Where-Object -Property RuntimeKey -EQ -Value 'cademo'

            $record.Generator | Should -BeExactly $script:CademoShape.Generator
            @(Test-CompleterRegistration -CommandName 'cademo' -Native -InputText 'cademo ' -TargetOnly).CompletionText | Should -Be @('cademo-one', 'cademo-two')
        }

        It 'measures the generator records piped from Get-Completer as Active, through their live entries' {
            $runtimeBlocks = @(Get-TestRuntimeBlock -Name 'cademo'; Get-TestRuntimeBlock -Name 'cademo2')

            $records = @(Get-Completer -State Active | Where-Object -Property Generator -EQ -Value $script:CademoShape.Generator | Measure-Completer)

            @($records.RuntimeKey) | Should -Be @('cademo', 'cademo2')
            @($records.State) | Should -Be @('Active', 'Active')
            @($records.ResultCount) | Should -Be @(2, 1)
            @($records.Error) | Should -Be @('', '')
            @($records.ErrorCount) | Should -Be @(0, 0)
            @($records | Where-Object { $null -eq $_.ElapsedMilliseconds -or $null -ne $_.LoadMilliseconds }) | Should -BeNullOrEmpty
            [object]::ReferenceEquals((Get-TestRuntimeBlock -Name 'cademo'), $runtimeBlocks[0]) | Should -BeTrue
            [object]::ReferenceEquals((Get-TestRuntimeBlock -Name 'cademo2'), $runtimeBlocks[1]) | Should -BeTrue
            @((Get-Completer -CommandName 'cademo', 'cademo2' -Native).Generator) | Should -Be @($script:CademoShape.Generator, $script:CademoShape.Generator)
        }

        It 'refuses Reset-Completer with one CompleterResetFailed that names both targets and no target of another generator or a script block, and the line it suggests runs as printed' {
            $generator = $script:CademoShape.Generator
            $line = "Register-Completer -CommandName cademo, cademo2 -FromGenerator '$($generator.Replace("'", "''"))' -Force"
            (Invoke-TestRegistration -CommandName 'clapdemo' -Generator (Get-TestShapeGenerator -Shape 'clap').Generator).Message | Should -BeNullOrEmpty
            Register-Completer -CommandName 'cagen' -Native -ScriptBlock { 'own' }
            $before = Get-TestRuntimeBlock -Name 'cademo'

            $resetErrors = @(Reset-Completer -CommandName 'cademo' -Native -ErrorAction Continue 2>&1)

            $resetErrors | Should -HaveCount 1
            $resetErrors[0].FullyQualifiedErrorId | Should -BeLike 'CompleterResetFailed,*'
            $resetErrors[0].Exception.Message | Should -BeExactly "Failed to reset the completer 'cademo'. The completer registration 'cademo' was registered from the generator '$generator', so there is no script to reload. Run $line to run the generator again."
            (Get-Completer -CommandName 'cademo' -Native).State | Should -Be 'Active'

            & ([scriptblock]::Create($line))

            $after = @(Get-Completer -CommandName 'cademo', 'cademo2' -Native)
            @($after.State) | Should -Be @('Active', 'Active')
            @($after.Generator) | Should -Be @($generator, $generator)
            [object]::ReferenceEquals((Get-TestRuntimeBlock -Name 'cademo'), $before) | Should -BeFalse -Because 'the generator ran again'
        }

        It 'refuses Reset-Completer on a generator record removed outside the module with the generator text, and the line it suggests runs as printed' {
            $generator = $script:CademoShape.Generator
            $line = "Register-Completer -CommandName cademo, cademo2 -FromGenerator '$($generator.Replace("'", "''"))' -Force"
            InModuleScope -ModuleName 'CompleterActions' -ScriptBlock { $null = Remove-RuntimeCompleterRegistration -CommandName 'cademo' -Native }
            (Get-Completer -CommandName 'cademo' -Native).State | Should -Be 'Stale'

            $resetErrors = @(Reset-Completer -CommandName 'cademo' -Native -ErrorAction Continue 2>&1)

            $resetErrors | Should -HaveCount 1
            $resetErrors[0].FullyQualifiedErrorId | Should -BeLike 'CompleterResetFailed,*'
            $resetErrors[0].Exception.Message | Should -BeExactly "Failed to reset the completer 'cademo'. The completer registration 'cademo' was registered from the generator '$generator', so there is no script to reload. Run $line to run the generator again."

            & ([scriptblock]::Create($line))

            $after = @(Get-Completer -CommandName 'cademo', 'cademo2' -Native)
            @($after.State) | Should -Be @('Active', 'Active')
            @($after.Generator) | Should -Be @($generator, $generator)
        }

        It 'leaves generator records out of Export-CompleterSet without input, with one warning each, and a script-block record out without one' {
            $scriptPath = Join-Path -Path $TestDrive -ChildPath 'caexport_completer.ps1'
            Set-Content -LiteralPath $scriptPath -Value "Register-ArgumentCompleter -Native -CommandName 'caexport' -ScriptBlock { 'x' }" -Encoding utf8
            Register-Completer -LiteralPath $scriptPath -Lazy -Trusted -CommandName 'caexport' -Native
            Register-Completer -CommandName 'cagen' -Native -ScriptBlock { 'own' }
            $setPath = Join-Path -Path $TestDrive -ChildPath 'generator.psd1'

            Export-CompleterSet -Path $setPath -WarningVariable exportWarnings -WarningAction SilentlyContinue

            @($exportWarnings.Message | Sort-Object) | Should -Be @(
                "The completer 'cademo' was registered from the generator '$($script:CademoShape.Generator)' and has no script file, so it is not in the set."
                "The completer 'cademo2' was registered from the generator '$($script:CademoShape.Generator)' and has no script file, so it is not in the set."
            )
            @((Import-PowerShellDataFile -LiteralPath $setPath).Entries.Targets.CommandName) | Should -Be @('caexport')
        }

        It 'fails Export-CompleterSet given a generator record, with the generator text' {
            $setPath = Join-Path -Path $TestDrive -ChildPath 'piped.psd1'

            $failure = { Get-Completer -CommandName 'cademo' -Native | Export-CompleterSet -Path $setPath } | Should -Throw -PassThru

            $failure.Exception.Message | Should -BeExactly "Failed to export completer set. The completer 'cademo' was registered from the generator '$($script:CademoShape.Generator)'. A completer set holds script files; save the generator's output to a file and register that file to put it in a set."
            Test-Path -LiteralPath $setPath | Should -BeFalse
        }

        It 'replaces a generator record with Register-Completer -Native -ScriptBlock -Force, which leaves Generator empty' {
            $record = Register-Completer -CommandName 'cademo' -Native -ScriptBlock { 'own' } -Force -PassThru

            $record.Generator | Should -BeExactly ''
            $record.Trusted | Should -BeFalse
            (Get-Completer -CommandName 'cademo' -Native).Generator | Should -BeExactly ''
        }

        It 'gives Generator empty and Trusted False to a generator record piped to Register-Completer -Force' {
            $generatorRecord = Get-Completer -CommandName 'cademo' -Native

            $record = $generatorRecord | Register-Completer -Force -PassThru

            $record.Generator | Should -BeExactly ''
            $record.Trusted | Should -BeFalse
            $record.ScriptText | Should -BeExactly $generatorRecord.ScriptText
        }
    }
}
