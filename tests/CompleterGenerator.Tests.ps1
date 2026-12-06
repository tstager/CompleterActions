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
    }
}
