BeforeAll {
    function Invoke-TestRuntimeCompleterCleanup
    {
        param(
            [Parameter(Mandatory)]
            [string] $CommandName,

            [Parameter()]
            [string] $ParameterName,

            [Parameter(Mandatory)]
            [ValidateSet('Parameter', 'Native')]
            [string] $CompleterType
        )

        $engineField = $ExecutionContext.GetType().GetField(
            '_context',
            [System.Reflection.BindingFlags]::Instance -bor [System.Reflection.BindingFlags]::NonPublic
        )

        if ($null -eq $engineField)
        {
            return
        }

        $engineExecutionContext = $engineField.GetValue($ExecutionContext)
        if ($null -eq $engineExecutionContext)
        {
            return
        }

        $bindingFlags = [System.Reflection.BindingFlags]::Instance -bor
            [System.Reflection.BindingFlags]::NonPublic -bor
            [System.Reflection.BindingFlags]::Public

        $propertyName = if ($CompleterType -eq 'Native') { 'NativeArgumentCompleters' } else { 'CustomArgumentCompleters' }
        $property = $engineExecutionContext.GetType().GetProperty($propertyName, $bindingFlags)
        if ($null -eq $property)
        {
            return
        }

        $registrations = $property.GetValue($engineExecutionContext)
        if ($null -eq $registrations)
        {
            return
        }

        $targetKey = if ($CompleterType -eq 'Native') { $CommandName } else { '{0}:{1}' -f $CommandName, $ParameterName }

        foreach ($candidateKey in @($registrations.Keys))
        {
            if ([string]::Equals($candidateKey, $targetKey, [System.StringComparison]::OrdinalIgnoreCase))
            {
                $null = $registrations.Remove($candidateKey)
                break
            }
        }
    }

    function Get-TestRuntimeScriptBlock
    {
        param(
            [Parameter(Mandatory)]
            [string] $CommandName
        )

        & (Get-Module -Name 'CompleterActions') {
            param($NativeCommandName)

            (Find-RuntimeCompleterRegistration -Target (Resolve-CompleterTarget -CommandName $NativeCommandName -Native)).ScriptBlock
        } $CommandName
    }

    # The records Get-Completer returns for a native target, managed and runtime, in order, as one text.
    function Get-TestTableSnapshot
    {
        param(
            [Parameter(Mandatory)]
            [string] $CommandName
        )

        $records = @(Get-Completer -CommandName $CommandName -Native | ForEach-Object { '{0}/{1}/{2}/{3}' -f $_.Source, $_.State, $_.LoadError, $_.ScriptText })
        '{0} records: {1}' -f $records.Count, ($records -join ' | ')
    }

    function Get-TestCall
    {
        param(
            [Parameter(Mandatory)]
            [string] $Target
        )

        @($CompleterMeasureCalls | Where-Object { $_.Target -eq $Target })
    }

    function Get-TestFailureMessage
    {
        param(
            [Parameter(Mandatory)]
            [scriptblock] $Script
        )

        try
        {
            $null = & $Script
        }
        catch
        {
            $_.Exception.Message
        }
    }

    # catool is a native command for its native completer and a command with -Name and -Mode for its parameter
    # completers. It is defined as a function so the static binder resolves it at once; a name that resolves to
    # nothing costs a command search on every parameter line.
    function Register-TestCaTool
    {
        $null = Register-Completer -CommandName 'catool' -Native -ScriptBlock {
            param($wordToComplete, $commandAst, $cursorPosition)

            $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'catool'; Word = $wordToComplete; Command = $commandAst.Extent.Text; Cursor = $cursorPosition })
            'n1', 'n2'
        }

        $null = Register-Completer -CommandName 'catool' -ParameterName 'Mode' -ScriptBlock {
            param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)

            $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'catool:Mode'; Word = $wordToComplete; Parameter = $parameterName; CommandName = $commandName; Fake = $fakeBoundParameters })
            'm1'
        }

        $null = Register-Completer -CommandName 'catool' -ParameterName 'Name' -ScriptBlock {
            param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)

            Start-Sleep -Milliseconds 20
            $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'catool:Name'; Word = $wordToComplete; Parameter = $parameterName; CommandName = $commandName; Fake = $fakeBoundParameters })
            'x1'
        }
    }

    function Register-TestInvokeCaTool
    {
        $null = Register-Completer -CommandName 'Invoke-CaTool' -ParameterName 'Name' -ScriptBlock {
            param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)

            $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'Invoke-CaTool:Name'; Word = $wordToComplete; CommandName = $commandName; Fake = $fakeBoundParameters })
            'a1'
        }
    }

    # The completers appendix A, run 2 of the 3.2.0 spec probed, registered as a profile would register them.
    function Register-TestProbeTool
    {
        Register-ArgumentCompleter -Native -CommandName 'probetool' -ScriptBlock {
            param($wordToComplete, $commandAst, $cursorPosition)

            $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'probetool'; Word = $wordToComplete; Command = $commandAst.Extent.Text; Cursor = $cursorPosition })
            'zz'
        }

        Register-ArgumentCompleter -CommandName 'Invoke-TestTool' -ParameterName 'Name' -ScriptBlock {
            param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)

            $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'Invoke-TestTool:Name'; Word = $wordToComplete; Command = $commandAst.Extent.Text; Cursor = $null })
            'zz'
        }

        Set-Alias -Name 'pt' -Value 'probetool' -Scope Global
    }

    $script:RepoRoot = Split-Path -Path $PSScriptRoot -Parent
    $script:ManifestPath = Join-Path -Path $script:RepoRoot -ChildPath 'CompleterActions.psd1'
    $script:PwshPath = Join-Path -Path $PSHOME -ChildPath ($IsWindows ? 'pwsh.exe' : 'pwsh')
    $script:FixtureRoot = Join-Path -Path $PSScriptRoot -ChildPath 'Fixtures/Measure'
    $script:SlowFixturePath = Join-Path -Path $script:FixtureRoot -ChildPath 'SlowLazyCompleter.ps1'
    $script:ThrowingFixturePath = Join-Path -Path $script:FixtureRoot -ChildPath 'ThrowingLazyCompleter.ps1'
    $script:UnregisteringFixturePath = Join-Path -Path $script:FixtureRoot -ChildPath 'UnregisteringLazyCompleter.ps1'
    $script:ReregisteringFixturePath = Join-Path -Path $script:FixtureRoot -ChildPath 'ReregisteringLazyCompleter.ps1'
    $script:FallbackKey = '___ps::<native_fallback_key>@@___'
    # The runtime keeps a name spelled with the Kelvin sign (U+212A) apart from one spelled with the letter k.
    $script:KelvinName = "measure$([char] 0x212A)elvin"
    $script:MeasureCleanupTargets = @(
        @(
            'catool', 'catool.exe', 'other', 'probetool', 'measurelazy', 'measurelazy2', 'measurethrow', 'measureunregister',
            'measurereregister', 'measurereplaced', 'measureremoved', 'measurediscovered', 'measurethrows', 'measureinner', 'measurestopself', 'measurestoppref',
            'measurestreams', 'measurecount', 'measuresleep', 'measurebreak', 'measurecontinue', 'measureerroraction', 'measureerrorlist',
            'measuretostring', 'measurekelvin', $script:KelvinName, $script:FallbackKey
        ) | ForEach-Object { @{ CommandName = $_; CompleterType = 'Native' } }
        @{ CommandName = 'catool'; ParameterName = 'Mode'; CompleterType = 'Parameter' }
        @{ CommandName = 'catool'; ParameterName = 'Name'; CompleterType = 'Parameter' }
        @{ CommandName = 'Invoke-CaTool'; ParameterName = 'Name'; CompleterType = 'Parameter' }
        @{ CommandName = 'Invoke-CaTool'; ParameterName = 'Flag'; CompleterType = 'Parameter' }
        @{ CommandName = 'Invoke-TestTool'; ParameterName = 'Name'; CompleterType = 'Parameter' }
        @{ CommandName = 'Invoke-TestAdvTool'; ParameterName = 'Name'; CompleterType = 'Parameter' }
        @{ CommandName = 'Invoke-TestAdvTool'; ParameterName = 'Other'; CompleterType = 'Parameter' }
        @{ CommandName = 'Invoke-TestNoSuchTool'; ParameterName = 'Name'; CompleterType = 'Parameter' }
        @{ CommandName = ($IsWindows ? 'cmd' : 'sh'); ParameterName = 'Name'; CompleterType = 'Parameter' }
    )
}

Describe 'Measure-Completer' {
    BeforeEach {
        Remove-Module -Name 'CompleterActions' -Force -ErrorAction SilentlyContinue

        foreach ($cleanupTarget in $script:MeasureCleanupTargets)
        {
            Invoke-TestRuntimeCompleterCleanup @cleanupTarget
        }

        Import-Module -Name $script:ManifestPath -Force | Out-Null
        Set-Variable -Name 'CompleterMeasureCalls' -Scope Global -Value ([System.Collections.Generic.List[object]]::new())

        function global:catool
        {
            param([string] $Name, [string] $Mode)
        }

        function global:Invoke-CaTool
        {
            param([string] $Name, [object] $Other, [switch] $Flag)
        }

        function global:Invoke-TestTool
        {
            param([Alias('Nm')] [string] $Name, [string] $Other, [switch] $Flag)
        }

        function global:Invoke-TestAdvTool
        {
            [CmdletBinding()]
            param([string] $Name, [string] $Other)
        }
    }

    AfterEach {
        foreach ($cleanupTarget in $script:MeasureCleanupTargets)
        {
            Invoke-TestRuntimeCompleterCleanup @cleanupTarget
        }

        # A Function:\global:<name> path removes nothing, so the functions are removed by name, as only the global
        # scope defines them.
        foreach ($functionName in 'catool', 'Invoke-CaTool', 'Invoke-TestTool', 'Invoke-TestAdvTool')
        {
            Remove-Item -Path "Function:\$functionName" -ErrorAction SilentlyContinue
        }

        foreach ($aliasName in 'icat', 'pt', 'catoolalias')
        {
            Remove-Alias -Name $aliasName -Scope Global -Force -ErrorAction SilentlyContinue
        }

        Remove-Variable -Name 'CompleterMeasureCalls' -Scope Global -ErrorAction SilentlyContinue
        Remove-Module -Name 'CompleterActions' -Force -ErrorAction SilentlyContinue

        Get-Command -Name 'catool', 'Invoke-CaTool', 'Invoke-TestTool', 'Invoke-TestAdvTool', 'icat', 'pt', 'catoolalias' -CommandType Function, Alias -ErrorAction Ignore |
            Should -BeNullOrEmpty -Because 'the tests leave no global function or alias behind'
        Get-Variable -Name 'CompleterMeasureCalls' -Scope Global -ErrorAction Ignore | Should -BeNullOrEmpty
    }

    Context 'binding and output' {
        It 'measures every target of catool in the order native, Mode, Name, and the records sort by ElapsedMilliseconds' {
            Register-TestCaTool

            $records = @(Measure-Completer -CommandName 'catool')

            $records.Count | Should -Be 3
            @($records.ParameterName) | Should -Be @('', 'Mode', 'Name')
            @($records.ResultCount) | Should -Be @(2, 1, 1)

            foreach ($record in $records)
            {
                $record | Should -BeOfType ([CompleterActions.CompleterMeasurement])
                $record.State | Should -Be 'Active'
                $record.ElapsedMilliseconds | Should -BeOfType ([double])
                $record.Error | Should -BeExactly ''
            }

            $sorted = @(Measure-Completer -CommandName 'catool' | Sort-Object -Property 'ElapsedMilliseconds' -Descending)

            $sorted.Count | Should -Be 3
            $sorted[0].ElapsedMilliseconds | Should -BeGreaterOrEqual $sorted[1].ElapsedMilliseconds
            $sorted[1].ElapsedMilliseconds | Should -BeGreaterOrEqual $sorted[2].ElapsedMilliseconds
        }

        It 'declares the four parameter sets of the spec with Command the default' {
            $command = Get-Command -Name 'Measure-Completer' -Module 'CompleterActions'
            $syntax = @((Get-Command -Name 'Measure-Completer' -Syntax) -split '\r?\n' | Where-Object { $_ })

            $command.DefaultParameterSet | Should -Be 'Command'
            @($syntax | Sort-Object) | Should -Be @(
                @(
                    'Measure-Completer [-CommandName] <string[]> [-InputText <string>] [-CursorPosition <int>] [<CommonParameters>]'
                    'Measure-Completer -CommandName <string[]> -Native [-InputText <string>] [-CursorPosition <int>] [<CommonParameters>]'
                    'Measure-Completer -CommandName <string[]> -ParameterName <string[]> [-InputText <string>] [-CursorPosition <int>] [<CommonParameters>]'
                    'Measure-Completer -InputObject <object[]> [-InputText <string>] [-CursorPosition <int>] [<CommonParameters>]'
                ) | Sort-Object
            )
        }

        It 'binds -CommandName alone, by name or position, to Command, with -Native to Native, and with -ParameterName to CommandParameter' {
            Register-TestCaTool

            @(Measure-Completer -CommandName 'catool').Count | Should -Be 3
            @(Measure-Completer 'catool').Count | Should -Be 3

            $native = @(Measure-Completer -CommandName 'catool' -Native)
            $native.Count | Should -Be 1
            $native[0].IsNative | Should -BeTrue

            $parameter = @(Measure-Completer -CommandName 'catool' -ParameterName 'Name')
            $parameter.Count | Should -Be 1
            $parameter[0].ParameterName | Should -Be 'Name'

            { Measure-Completer 'catool' -Native } | Should -Throw -ExceptionType ([System.Management.Automation.ParameterBindingException])
        }

        It 'selects a command''s records by -CommandName ignoring case, and takes the name literally' {
            Register-TestCaTool
            $null = Register-Completer -CommandName 'catool.exe' -Native -ScriptBlock {
                param($wordToComplete, $commandAst, $cursorPosition)

                $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'catool.exe'; Word = $wordToComplete; Cursor = $cursorPosition; Command = $commandAst.Extent.Text })
                'e1'
            }

            @(Measure-Completer -CommandName 'CATOOL').RuntimeKey | Should -Be @('catool', 'catool:Mode', 'catool:Name')
            @(Measure-Completer -CommandName 'catool').RuntimeKey | Should -Be @('catool', 'catool:Mode', 'catool:Name')
            Get-TestCall -Target 'catool.exe' | Should -BeNullOrEmpty -Because 'catool.exe is another command'
            @(Measure-Completer -CommandName 'catool.exe').RuntimeKey | Should -Be @('catool.exe')

            $CompleterMeasureCalls.Clear()
            $output = @(Measure-Completer -CommandName 'cat*' -ErrorAction Continue 2>&1)

            $output.Count | Should -Be 1
            $output[0].Exception.Message | Should -BeExactly "Failed to measure the completer. No completer registration was found for the command 'cat*'."
            @($CompleterMeasureCalls).Count | Should -Be 0
        }

        It 'compares command names ordinally ignoring case, as the runtime compares its keys' {
            Register-ArgumentCompleter -Native -CommandName 'measurekelvin' -ScriptBlock {
                param($wordToComplete, $commandAst, $cursorPosition)

                $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'measurekelvin'; Word = $wordToComplete; Cursor = $cursorPosition; Command = $commandAst.Extent.Text })
                'k1'
            }
            Register-ArgumentCompleter -Native -CommandName $script:KelvinName -ScriptBlock {
                param($wordToComplete, $commandAst, $cursorPosition)

                $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'kelvin-sign'; Word = $wordToComplete; Cursor = $cursorPosition; Command = $commandAst.Extent.Text })
                'k2'
            }
            $line = "$($script:KelvinName) a"

            $null = TabExpansion2 -InputScript $line -CursorColumn $line.Length
            Get-TestCall -Target 'measurekelvin' | Should -BeNullOrEmpty -Because 'the engine runs the completer of the name spelled with the Kelvin sign'
            $CompleterMeasureCalls.Clear()

            $records = @(Measure-Completer -CommandName 'measurekelvin')
            $output = @(Measure-Completer -CommandName 'measurekelvin' -Native -InputText $line -ErrorAction Continue 2>&1)

            $records.Count | Should -Be 1
            $records[0].RuntimeKey | Should -BeExactly 'measurekelvin'
            $output.Count | Should -Be 1
            $output[0].Exception.Message | Should -BeExactly "Failed to measure the completer 'measurekelvin'. The input text runs '$($script:KelvinName)', not 'measurekelvin'."
            @(Get-TestCall -Target 'measurekelvin').Count | Should -Be 1 -Because 'only the measurement without -InputText called it'
            Get-TestCall -Target 'kelvin-sign' | Should -BeNullOrEmpty
        }

        It 'pairs the -CommandName and -ParameterName arrays as Reset-Completer does, and reports arrays that do not pair' {
            Register-TestCaTool
            Register-TestInvokeCaTool

            @(Measure-Completer -CommandName 'catool', 'Invoke-CaTool' -ParameterName 'Mode', 'Name').RuntimeKey | Should -Be @('catool:Mode', 'Invoke-CaTool:Name')
            @(Measure-Completer -CommandName 'catool' -ParameterName 'Name', 'Mode').RuntimeKey | Should -Be @('catool:Name', 'catool:Mode')

            $CompleterMeasureCalls.Clear()
            $output = @(Measure-Completer -CommandName 'catool', 'catool', 'Invoke-CaTool' -ParameterName 'Mode', 'Name' -ErrorAction Continue 2>&1)

            $output.Count | Should -Be 1
            $output[0].FullyQualifiedErrorId | Should -Be 'CompleterMeasureFailed,Measure-Completer'
            $output[0].Exception.Message | Should -BeExactly 'Failed to measure the completer. CommandName and ParameterName arrays must have matching lengths, or one side must provide a single value to broadcast.'
            @($CompleterMeasureCalls).Count | Should -Be 0
        }

        It 'binds a piped Get-Completer record to InputObject and measures its target' {
            Register-TestCaTool

            $records = @(Get-Completer -CommandName 'catool' -Native | Measure-Completer)

            $records.Count | Should -Be 1
            $records[0].RuntimeKey | Should -BeExactly 'catool'
            @(Get-TestCall -Target 'catool').Count | Should -Be 1
        }

        It 'measures a Stale record and its Conflicted twin piped together once, and a command named twice once' {
            Register-TestCaTool
            Register-ArgumentCompleter -Native -CommandName 'catool' -ScriptBlock {
                param($wordToComplete, $commandAst, $cursorPosition)

                $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'catool-outside'; Word = $wordToComplete; Cursor = $cursorPosition; Command = $commandAst.Extent.Text })
                'o1'
            }

            $pair = @(Get-Completer -CommandName 'catool' -Native)
            @($pair.State | ForEach-Object { "$_" } | Sort-Object) | Should -Be @('Conflicted', 'Stale')

            $records = @($pair | Measure-Completer)

            $records.Count | Should -Be 1
            $records[0].State | Should -Be 'Conflicted'
            @(Get-TestCall -Target 'catool-outside').Count | Should -Be 1
            @(Measure-Completer -CommandName 'catool', 'catool').Count | Should -Be 3
        }

        It 'writes each record before it calls the next target''s completer' {
            Register-TestCaTool

            $modeCallsSeen = @(Measure-Completer -CommandName 'catool' | ForEach-Object { @(Get-TestCall -Target 'catool:Mode').Count })

            $modeCallsSeen | Should -Be @(0, 1, 1)
        }
    }

    Context 'the command line' {
        It 'passes the word, command, and cursor TabExpansion2 passes for <Line> at <Cursor>' -TestCases @(
            @{ Line = 'probetool '; Cursor = 10; Target = 'Native' }
            @{ Line = 'probetool sub ab'; Cursor = 10; Target = 'Native' }
            @{ Line = 'probetool sub ab'; Cursor = 11; Target = 'Native' }
            @{ Line = 'probetool sub ab'; Cursor = 12; Target = 'Native' }
            @{ Line = 'probetool sub ab'; Cursor = 13; Target = 'Native' }
            @{ Line = 'probetool sub ab'; Cursor = 14; Target = 'Native' }
            @{ Line = 'probetool sub ab'; Cursor = 15; Target = 'Native' }
            @{ Line = 'probetool sub ab'; Cursor = 16; Target = 'Native' }
            @{ Line = 'echo 1; probetool sub ab'; Cursor = 24; Target = 'Native' }
            @{ Line = 'probetool sub | Out-Null'; Cursor = 11; Target = 'Native' }
            @{ Line = 'probetool sub | Out-Null'; Cursor = 13; Target = 'Native' }
            @{ Line = 'probetool sub  '; Cursor = 15; Target = 'Native' }
            @{ Line = 'probetool "a b'; Cursor = 14; Target = 'Native' }
            @{ Line = "probetool 'a b"; Cursor = 14; Target = 'Native' }
            @{ Line = "probetool 'a b'"; Cursor = 15; Target = 'Native' }
            @{ Line = 'probetool --opt=val'; Cursor = 19; Target = 'Native' }
            @{ Line = 'probetool -x'; Cursor = 12; Target = 'Native' }
            @{ Line = 'probetool -x:val'; Cursor = 16; Target = 'Native' }
            @{ Line = 'probetool a,b'; Cursor = 13; Target = 'Native' }
            @{ Line = 'probetool 5'; Cursor = 11; Target = 'Native' }
            @{ Line = 'probetool a 2>&1 b'; Cursor = 18; Target = 'Native' }
            @{ Line = 'probetool.exe a'; Cursor = 15; Target = 'Native' }
            @{ Line = 'C:\x\probetool.exe a'; Cursor = 20; Target = 'Native'; WindowsOnly = $true }
            @{ Line = 'PROBETOOL a'; Cursor = 11; Target = 'Native' }
            @{ Line = 'probetool.cmd a'; Cursor = 15; Target = 'Native' }
            @{ Line = 'Invoke-TestTool -Name ab'; Cursor = 24; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Name:ab'; Cursor = 24; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Other x -Name '; Cursor = 31; Target = 'Parameter' }
            @{ Line = 'probetool a` b'; Cursor = 14; Target = 'Native' }
            @{ Line = 'probetool C:\Program` Files\'; Cursor = 27; Target = 'Native' }
            @{ Line = "probetool 'it''s'"; Cursor = 17; Target = 'Native' }
            @{ Line = 'probetool "a`"b"'; Cursor = 16; Target = 'Native' }
            @{ Line = 'probetool a"b"'; Cursor = 14; Target = 'Native' }
            @{ Line = 'probetool a,'; Cursor = 12; Target = 'Native' }
            @{ Line = 'probetool -x:'; Cursor = 13; Target = 'Native' }
            @{ Line = 'probetool { probetool x }'; Cursor = 24; Target = 'Native' }
            @{ Line = 'Invoke-TestTool -Name a` b'; Cursor = 26; Target = 'Parameter' }
            @{ Line = "Invoke-TestTool -Name 'it''s'"; Cursor = 29; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Name a,'; Cursor = 24; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Name a,-'; Cursor = 25; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Name:ab'; Cursor = 17; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Name:ab'; Cursor = 22; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Name:'; Cursor = 22; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Name: a'; Cursor = 23; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Other { Invoke-TestTool -Name }'; Cursor = 47; Target = 'Parameter' }
            @{ Line = "& 'probetool' a"; Cursor = 15; Target = 'Native' }
            @{ Line = "& 'Invoke-TestTool' -Name a"; Cursor = 27; Target = 'Parameter' }
            @{ Line = "probetool $([char] 0x2018)a b"; Cursor = 14; Target = 'Native' }
            @{ Line = 'probetool a"b c"d'; Cursor = 17; Target = 'Native' }
            @{ Line = 'Invoke-TestTool -Name:ab'; Cursor = 19; Target = 'Parameter' }
            @{ Line = 'probetool --'; Cursor = 12; Target = 'Native' }
            @{ Line = 'Invoke-TestTool -Name --'; Cursor = 24; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Name:--'; Cursor = 24; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Na --'; Cursor = 22; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Nm --'; Cursor = 22; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Nm:--'; Cursor = 22; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -NAME:--'; Cursor = 24; Target = 'Parameter' }
            @{ Line = "Invoke-TestTool -Name $([char] 0x2013)$([char] 0x2013)"; Cursor = 24; Target = 'Parameter' }
            @{ Line = "Invoke-TestTool -Name:-$([char] 0x2014)"; Cursor = 24; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Name -,-'; Cursor = 25; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Name `-,x'; Cursor = 24; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Name "-",-'; Cursor = 27; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Name "--"'; Cursor = 26; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Name ---'; Cursor = 25; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Name "-x"'; Cursor = 26; Target = 'Parameter' }
            @{ Line = "Invoke-TestTool -Name `"-$([char] 0xAD)`""; Cursor = 26; Target = 'Parameter' }
            @{ Line = "Invoke-TestTool -Name -$([char] 0x200B)"; Cursor = 24; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool -Name -- '; Cursor = 25; Target = 'Parameter' }
            @{ Line = 'Invoke-TestTool a'; Cursor = 17; Target = 'Parameter' }
        ) {
            param($Line, $Cursor, $Target, $WindowsOnly)

            if ($WindowsOnly -and -not $IsWindows)
            {
                Set-ItResult -Skipped -Because 'a drive-letter path names a program only on Windows'
                return
            }

            Register-TestProbeTool
            $targetParameters = if ($Target -eq 'Native') { @{ CommandName = 'probetool'; Native = $true } } else { @{ CommandName = 'Invoke-TestTool'; ParameterName = 'Name' } }

            $null = TabExpansion2 -InputScript $Line -CursorColumn $Cursor
            $engine = @($CompleterMeasureCalls)
            $CompleterMeasureCalls.Clear()
            $records = @(Measure-Completer @targetParameters -InputText $Line -CursorPosition $Cursor)
            $measured = @($CompleterMeasureCalls)

            $engine.Count | Should -BeGreaterThan 0 -Because 'the engine calls the completer for this line'
            $records.Count | Should -Be 1
            $measured.Count | Should -Be 1
            $measured[0].Word | Should -BeExactly $engine[-1].Word
            $measured[0].Command | Should -BeExactly $engine[-1].Command
            $measured[0].Cursor | Should -Be $engine[-1].Cursor
            $records[0].WordToComplete | Should -BeExactly $engine[-1].Word
            $records[0].InputText | Should -BeExactly $Line
            $records[0].CursorPosition | Should -Be $Cursor
        }

        It 'refuses <Line> at <Cursor>, where the engine calls no completer, before any target' -TestCases @(
            @{ Line = 'probetool $x'; Cursor = 12; Text = "The cursor at position 12 is on '`$x', where PowerShell calls no argument completer." }
            @{ Line = 'probetool @x'; Cursor = 12; Text = "The cursor at position 12 is on '@x', where PowerShell calls no argument completer." }
            @{ Line = 'probetool a$x'; Cursor = 13; Text = "The cursor at position 13 is on 'a`$x', where PowerShell calls no argument completer." }
            @{ Line = 'probetool (sub)'; Cursor = 15; Text = "The cursor at position 15 is on '(sub)', where PowerShell calls no argument completer." }
            @{ Line = 'probetool $(sub x)'; Cursor = 11; Text = "The cursor at position 11 is on '`$(sub x)', where PowerShell calls no argument completer." }
            @{ Line = 'probetool {a}'; Cursor = 13; Text = "The cursor at position 13 is on '{a}', where PowerShell calls no argument completer." }
            @{ Line = 'probetool @{a=1}'; Cursor = 16; Text = "The cursor at position 16 is on '@{a=1}', where PowerShell calls no argument completer." }
            @{ Line = 'probetool a > f'; Cursor = 15; Text = "The cursor at position 15 is on 'f', where PowerShell calls no argument completer." }
            @{ Line = 'probetool a; '; Cursor = 13; Text = 'The input text has no command at cursor position 13.' }
            @{ Line = 'probetool a | '; Cursor = 14; Text = 'The input text has no command at cursor position 14.' }
            @{ Line = 'probetool sub # c'; Cursor = 17; Text = 'The input text has no command at cursor position 17.' }
            @{ Line = 'probetool <# c #> a'; Cursor = 14; Text = 'The input text has no command at cursor position 14.' }
            @{ Line = 'probetool <# c #> a'; Cursor = 17; Text = 'The input text has no command at cursor position 17.' }
            @{ Line = "probetool a`n"; Cursor = 12; Text = 'The input text has no command at cursor position 12.' }
            @{ Line = "probetool a `n"; Cursor = 13; Text = 'The input text has no command at cursor position 13.' }
            @{ Line = "probetool @'`nhere`n'@"; Cursor = 20; Text = "The cursor at position 20 is on '@'`nhere`n'@', where PowerShell calls no argument completer." }
            @{ Line = 'probetool sub ab'; Cursor = 4; Text = "The cursor at position 4 is on the command name 'probetool'. Place it in an argument." }
        ) {
            param($Line, $Cursor, $Text)

            Register-TestProbeTool

            $null = TabExpansion2 -InputScript $Line -CursorColumn $Cursor
            @($CompleterMeasureCalls).Count | Should -Be 0 -Because 'the engine calls no completer for this line'

            Get-TestFailureMessage -Script { Measure-Completer -CommandName 'probetool' -Native -InputText $Line -CursorPosition $Cursor } |
                Should -BeExactly "Failed to measure the completer. $Text"
            @($CompleterMeasureCalls).Count | Should -Be 0
        }

        It 'refuses an expandable string, which the engine evaluates before it calls the completer' {
            Register-TestProbeTool

            Get-TestFailureMessage -Script { Measure-Completer -CommandName 'probetool' -Native -InputText 'probetool "a$x"' -CursorPosition 15 } |
                Should -BeExactly 'Failed to measure the completer. The cursor at position 15 is on the expandable string ''"a$x"'', which PowerShell evaluates before it calls the completer. Give the evaluated text instead.'
            @($CompleterMeasureCalls).Count | Should -Be 0
        }

        It 'refuses <Line> for its target only, where the engine calls no completer' -TestCases @(
            @{ Line = 'pt a'; Cursor = 4; Target = 'Native'; Text = "Failed to measure the completer 'probetool'. The input text runs 'pt', not 'probetool'." }
            @{ Line = 'Invoke-TestTool -Name'; Cursor = 21; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 21 is on a parameter name, where PowerShell calls no argument completer." }
            @{ Line = 'Invoke-TestTool -Na'; Cursor = 19; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 19 is on a parameter name, where PowerShell calls no argument completer." }
            @{ Line = "& '' -Name a"; Cursor = 12; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The input text runs '', not 'Invoke-TestTool'." }
            @{ Line = 'Invoke-TestTool -'; Cursor = 17; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 17 is on a parameter name, where PowerShell calls no argument completer." }
            @{ Line = 'Invoke-TestTool -Name a -'; Cursor = 25; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 25 is on a parameter name, where PowerShell calls no argument completer." }
            @{ Line = 'Invoke-TestTool --'; Cursor = 18; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 18 is on a parameter name, where PowerShell calls no argument completer." }
            @{ Line = 'Invoke-TestTool -Other --'; Cursor = 25; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 25 is on a parameter name, where PowerShell calls no argument completer." }
            @{ Line = 'Invoke-TestTool -Name "-"'; Cursor = 25; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 25 is on '`"-`"', a lone dash, where PowerShell calls no argument completer." }
            @{ Line = "Invoke-TestTool -Name '-'"; Cursor = 25; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 25 is on ''-'', a lone dash, where PowerShell calls no argument completer." }
            @{ Line = 'Invoke-TestTool -Name `-'; Cursor = 24; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 24 is on '``-', a lone dash, where PowerShell calls no argument completer." }
            @{ Line = 'Invoke-TestTool -Name:-'; Cursor = 23; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 23 is on '-', a lone dash, where PowerShell calls no argument completer." }
            @{ Line = 'Invoke-TestTool -Name:"-"'; Cursor = 25; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 25 is on '`"-`"', a lone dash, where PowerShell calls no argument completer." }
            @{ Line = 'Invoke-TestTool "-"'; Cursor = 19; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 19 is on '`"-`"', a lone dash, where PowerShell calls no argument completer." }
            @{ Line = 'Invoke-TestTool -Name " -"'; Cursor = 26; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 26 is on '`" -`"', a lone dash, where PowerShell calls no argument completer." }
            @{ Line = 'Invoke-TestTool -Name "-","x"'; Cursor = 25; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 25 is on '`"-`"', a lone dash, where PowerShell calls no argument completer." }
            @{ Line = "Invoke-TestTool -Name a,'-'"; Cursor = 27; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 27 is on ''-'', a lone dash, where PowerShell calls no argument completer." }
            @{ Line = 'Invoke-TestTool -- -Name'; Cursor = 24; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 24 is after '--', where PowerShell calls no argument completer." }
            @{ Line = 'Invoke-TestTool -- a'; Cursor = 20; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 20 is after '--', where PowerShell calls no argument completer." }
            @{ Line = 'Invoke-TestTool -Name -- b'; Cursor = 26; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 26 is after '--', where PowerShell calls no argument completer." }
            @{ Line = "Invoke-TestTool -Name $([char] 0x2013)$([char] 0x2013) b"; Cursor = 26; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 26 is after '--', where PowerShell calls no argument completer." }
            @{ Line = "Invoke-TestTool $([char] 0x2013)- a"; Cursor = 20; Target = 'Parameter'; Text = "Failed to measure the completer 'Invoke-TestTool:Name'. The cursor at position 20 is after '--', where PowerShell calls no argument completer." }
        ) {
            param($Line, $Cursor, $Target, $Text)

            Register-TestProbeTool
            $targetParameters = if ($Target -eq 'Native') { @{ CommandName = 'probetool'; Native = $true } } else { @{ CommandName = 'Invoke-TestTool'; ParameterName = 'Name' } }

            $null = TabExpansion2 -InputScript $Line -CursorColumn $Cursor
            @($CompleterMeasureCalls).Count | Should -Be 0 -Because 'the engine calls no completer for this line'

            $output = @(Measure-Completer @targetParameters -InputText $Line -CursorPosition $Cursor -ErrorAction Continue 2>&1)

            $output.Count | Should -Be 1
            $output[0] | Should -BeOfType ([System.Management.Automation.ErrorRecord])
            $output[0].Exception.Message | Should -BeExactly $Text
            @($CompleterMeasureCalls).Count | Should -Be 0
        }

        It 'measures <Line> anyway, where the engine does not call the <Target> completer' -TestCases @(
            @{ Line = 'Invoke-TestTool -Name a -Name b'; Cursor = 31; Word = 'b'; Target = 'Invoke-TestTool:Name' }
            @{ Line = 'Invoke-TestTool -Other x'; Cursor = 24; Word = 'x'; Target = 'Invoke-TestTool:Name' }
            @{ Line = 'Invoke-TestTool -Other:x'; Cursor = 18; Word = ''; Target = 'Invoke-TestTool:Name' }
            @{ Line = 'Invoke-TestTool -Flag:'; Cursor = 22; Word = ''; Target = 'Invoke-TestTool:Name' }
            @{ Line = 'Invoke-TestTool -- '; Cursor = 19; Word = ''; Target = 'Invoke-TestTool:Name' }
            @{ Line = 'Invoke-TestTool -Name a,"y"'; Cursor = 27; Word = '"y"'; Target = 'Invoke-TestTool:Name' }
            @{ Line = 'probetool -- -x'; Cursor = 15; Word = '-x'; Target = 'probetool' }
            @{ Line = 'probetool [int]::MaxValue'; Cursor = 25; Word = '[int]::MaxValue'; Target = 'probetool' }
            @{ Line = "probetool a,'y'"; Cursor = 15; Word = "'y'"; Target = 'probetool' }
        ) {
            param($Line, $Cursor, $Word, $Target)

            Register-TestProbeTool
            $targetParameters = if ($Target -eq 'probetool') { @{ CommandName = 'probetool'; Native = $true } } else { @{ CommandName = 'Invoke-TestTool'; ParameterName = 'Name' } }

            $null = TabExpansion2 -InputScript $Line -CursorColumn $Cursor
            @(Get-TestCall -Target $Target).Count | Should -Be 0 -Because "the engine does not call the $Target completer for this line"

            $records = @(Measure-Completer @targetParameters -InputText $Line -CursorPosition $Cursor)

            $records.Count | Should -Be 1
            $records[0].WordToComplete | Should -BeExactly $Word
            @(Get-TestCall -Target $Target).Word | Should -Be @($Word)
        }

        It 'passes each catool target its default line when -InputText is omitted' {
            Register-TestCaTool

            $records = @(Measure-Completer -CommandName 'catool')
            $native = @(Get-TestCall -Target 'catool')
            $name = @(Get-TestCall -Target 'catool:Name')

            @($records.InputText) | Should -Be @('catool ', 'catool -Mode ', 'catool -Name ')
            @($records.CursorPosition) | Should -Be @(7, 13, 13)
            $native.Count | Should -Be 1
            $native[0].Word | Should -BeExactly ''
            $native[0].Command | Should -BeExactly 'catool'
            $native[0].Cursor | Should -Be 7
            $name.Count | Should -Be 1
            $name[0].Word | Should -BeExactly ''
            $name[0].Parameter | Should -BeExactly 'Name'
            $name[0].CommandName | Should -BeExactly 'catool'
        }

        It 'passes the fake bound parameters whose arguments evaluate without running code' {
            Register-TestInvokeCaTool
            Set-Alias -Name 'icat' -Value 'Invoke-CaTool' -Scope Global

            $fakeFor = {
                param($Line)

                $CompleterMeasureCalls.Clear()
                $null = Measure-Completer -CommandName 'Invoke-CaTool' -ParameterName 'Name' -InputText $Line
                @(Get-TestCall -Target 'Invoke-CaTool:Name')[0]
            }

            $call = & $fakeFor 'Invoke-CaTool -Other 5 -Flag -Name a'
            @($call.Fake.Keys | Sort-Object) | Should -Be @('Flag', 'Name', 'Other')
            $call.Fake['Other'] | Should -BeOfType ([int])
            $call.Fake['Other'] | Should -Be 5
            $call.Fake['Flag'] | Should -BeTrue
            $call.Fake['Name'] | Should -BeExactly 'a'

            $call = & $fakeFor 'Invoke-CaTool -Flag:$false -Name a'
            $call.Fake.ContainsKey('Flag') | Should -BeTrue
            $call.Fake['Flag'] | Should -BeOfType ([bool])
            $call.Fake['Flag'] | Should -BeFalse

            $call = & $fakeFor 'Invoke-CaTool -Other $true -Name a'
            $call.Fake['Other'] | Should -BeOfType ([bool])
            $call.Fake['Other'] | Should -BeTrue

            $call = & $fakeFor 'Invoke-CaTool -Other $null -Name a'
            $call.Fake.ContainsKey('Other') | Should -BeTrue
            $call.Fake['Other'] | Should -BeNull

            $call = & $fakeFor 'Invoke-CaTool -Other 1,2 -Name a'
            @($call.Fake['Other']) | Should -Be @(1, 2)

            foreach ($line in 'Invoke-CaTool -Other $x -Name a', 'Invoke-CaTool -Other (1+1) -Name a')
            {
                $call = & $fakeFor $line
                @($call.Fake.Keys) | Should -Be @('Name') -Because "the argument of -Other in '$line' runs code"
            }

            $call = & $fakeFor 'icat -Name a'
            $call.CommandName | Should -BeExactly 'Invoke-CaTool'
            @($call.Fake.Keys) | Should -Be @('Name')
        }

        It 'gives each parameter completer of one line its own fake bound parameters' {
            Register-TestInvokeCaTool
            $null = Register-Completer -CommandName 'Invoke-CaTool' -ParameterName 'Flag' -ScriptBlock {
                param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)

                $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'Invoke-CaTool:Flag'; Keys = @($fakeBoundParameters.Keys | Sort-Object) })
                $fakeBoundParameters['Other'][0] = 'MUTATED'
                $fakeBoundParameters.Clear()
                $fakeBoundParameters['Injected'] = 1
                'f1'
            }

            $records = @(Measure-Completer -CommandName 'Invoke-CaTool' -ParameterName 'Flag', 'Name' -InputText 'Invoke-CaTool -Other 1,2 -Name a')
            $nameFake = @(Get-TestCall -Target 'Invoke-CaTool:Name')[0].Fake

            @($records.RuntimeKey) | Should -Be @('Invoke-CaTool:Flag', 'Invoke-CaTool:Name')
            @(Get-TestCall -Target 'Invoke-CaTool:Flag')[0].Keys | Should -Be @('Name', 'Other')
            @($nameFake.Keys | Sort-Object) | Should -Be @('Name', 'Other') -Because 'the Flag completer changed its own table only'
            @($nameFake['Other']) | Should -Be @(1, 2) -Because 'the Flag completer changed its own array only'
        }

        It 'measures <Line>, which the static binder cannot bind, with empty fake bound parameters' -TestCases @(
            @{ Line = 'Invoke-CaTool -Other -Name ' }
            @{ Line = 'Invoke-CaTool a a a -Name ' }
        ) {
            param($Line)

            Register-TestInvokeCaTool

            $null = TabExpansion2 -InputScript $Line -CursorColumn $Line.Length
            @(Get-TestCall -Target 'Invoke-CaTool:Name').Count | Should -Be 1 -Because 'the engine completes this line'
            $CompleterMeasureCalls.Clear()

            $output = @(Measure-Completer -CommandName 'Invoke-CaTool' -ParameterName 'Name' -InputText $Line -ErrorAction Continue 2>&1)
            $calls = @(Get-TestCall -Target 'Invoke-CaTool:Name')

            $output.Count | Should -Be 1
            $output[0] | Should -BeOfType ([CompleterActions.CompleterMeasurement])
            $output[0].Error | Should -BeExactly ''
            $calls.Count | Should -Be 1
            $calls[0].Fake.Count | Should -Be 0
        }

        It 'refuses <Case> before any target is measured' -TestCases @(
            @{ Case = '-CursorPosition without -InputText'; Parameters = @{ CursorPosition = 3 }; Text = 'Failed to measure the completer. -CursorPosition needs -InputText, because the default line differs for each target.' }
            @{ Case = 'a cursor past the end'; Parameters = @{ InputText = 'catool a'; CursorPosition = 20 }; Text = 'Failed to measure the completer. CursorPosition 20 is past the end of InputText, which has 8 characters.' }
            @{ Case = 'no command at the cursor'; Parameters = @{ InputText = 'catool a; ' }; Text = 'Failed to measure the completer. The input text has no command at cursor position 10.' }
            @{ Case = 'the cursor on the command name'; Parameters = @{ InputText = 'catool a'; CursorPosition = 3 }; Text = "Failed to measure the completer. The cursor at position 3 is on the command name 'catool'. Place it in an argument." }
            @{ Case = 'catool (sub)'; Parameters = @{ InputText = 'catool (sub)' }; Text = "Failed to measure the completer. The cursor at position 12 is on '(sub)', where PowerShell calls no argument completer." }
            @{ Case = 'catool "a$x"'; Parameters = @{ InputText = 'catool "a$x"' }; Text = 'Failed to measure the completer. The cursor at position 12 is on the expandable string ''"a$x"'', which PowerShell evaluates before it calls the completer. Give the evaluated text instead.' }
        ) {
            param($Parameters, $Text)

            Register-TestCaTool

            Get-TestFailureMessage -Script { Measure-Completer -CommandName 'catool' @Parameters } | Should -BeExactly $Text
            @($CompleterMeasureCalls).Count | Should -Be 0
        }

        It 'refuses <Case> under -ErrorAction <ErrorAction> in a script with no try around the call, measuring nothing' -TestCases @(
            @{ Case = '-CursorPosition without -InputText'; ErrorAction = 'SilentlyContinue'; Text = 'Failed to measure the completer. -CursorPosition needs -InputText, because the default line differs for each target.' }
            @{ Case = 'a cursor past the end'; ErrorAction = 'SilentlyContinue'; Text = 'Failed to measure the completer. CursorPosition 20 is past the end of InputText, which has 8 characters.' }
            @{ Case = 'the cursor on the command name'; ErrorAction = 'Ignore'; Text = "Failed to measure the completer. The cursor at position 3 is on the command name 'catool'. Place it in an argument." }
        ) {
            param($Case, $ErrorAction, $Text)

            # A try anywhere around a throw catches it whatever the preference, so the call runs in a script without one.
            $childPath = Join-Path -Path $TestDrive -ChildPath 'measure-line-erroraction.ps1'
            Set-Content -LiteralPath $childPath -Encoding utf8 -Value @'
param([string] $ManifestPath, [string] $Case, [string] $Preference)

Import-Module -Name $ManifestPath -Force
$global:MeasureLineCalls = 0
$null = Register-Completer -CommandName 'catool' -Native -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    $global:MeasureLineCalls++
    'n1'
}

$parameters = switch ($Case)
{
    '-CursorPosition without -InputText' { @{ CursorPosition = 3 } }
    'a cursor past the end' { @{ InputText = 'catool a'; CursorPosition = 20 } }
    'the cursor on the command name' { @{ InputText = 'catool a'; CursorPosition = 3 } }
}

$Error.Clear()
$records = @(Measure-Completer -CommandName 'catool' -Native @parameters -ErrorAction $Preference)

[pscustomobject] @{
    ModuleBase = (Get-Module -Name 'CompleterActions').ModuleBase
    Records    = $records.Count
    Calls      = $global:MeasureLineCalls
    Error      = $Error[0].Exception.Message
} | ConvertTo-Json -Compress
'@

            $output = @(& $script:PwshPath -NoProfile -NoLogo -NonInteractive -File $childPath -ManifestPath $script:ManifestPath -Case $Case -Preference $ErrorAction 2>&1)

            $LASTEXITCODE | Should -Be 0 -Because ($output -join [Environment]::NewLine)
            $result = $output[-1] | ConvertFrom-Json
            $result.ModuleBase | Should -Be $script:RepoRoot
            $result.Records | Should -Be 0
            $result.Calls | Should -Be 0
            $result.Error | Should -BeExactly $Text
        }

        It 'refuses each target a line does not run, measures the target it runs, and leaves a Pending target unloaded' {
            Register-TestCaTool
            $null = Register-Completer -CommandName 'other' -Native -ScriptBlock {
                param($wordToComplete, $commandAst, $cursorPosition)

                $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'other'; Word = $wordToComplete; Cursor = $cursorPosition; Command = $commandAst.Extent.Text })
                'o1'
            }
            $null = Register-Completer -LiteralPath $script:SlowFixturePath -Lazy -Trusted -CommandName 'measurelazy' -Native

            $output = @(Measure-Completer -CommandName 'catool', 'other', 'measurelazy' -InputText 'other a' -ErrorAction Continue 2>&1)
            $errors = @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
            $records = @($output | Where-Object { $_ -is [CompleterActions.CompleterMeasurement] })

            @($errors.Exception.Message) | Should -Be @(
                "Failed to measure the completer 'catool'. The input text runs 'other', not 'catool'."
                "Failed to measure the completer 'catool:Mode'. The input text runs 'other', not 'catool'."
                "Failed to measure the completer 'catool:Name'. The input text runs 'other', not 'catool'."
                "Failed to measure the completer 'measurelazy'. The input text runs 'other', not 'measurelazy'."
            )
            $records.Count | Should -Be 1
            $records[0].RuntimeKey | Should -BeExactly 'other'
            $records[0].WordToComplete | Should -BeExactly 'a'
            (Get-Completer -CommandName 'measurelazy' -Native).State | Should -Be 'Pending'
            Get-TestCall -Target 'measurelazy-load' | Should -BeNullOrEmpty
        }

        It 'does not run a native target through an alias of its command, and refuses a cursor on a parameter name for a parameter target' {
            Register-TestCaTool
            Register-TestInvokeCaTool
            Set-Alias -Name 'catoolalias' -Value 'catool' -Scope Global

            $aliasOutput = @(Measure-Completer -CommandName 'catool' -Native -InputText 'catoolalias a' -ErrorAction Continue 2>&1)
            $nameOutput = @(Measure-Completer -CommandName 'Invoke-CaTool' -ParameterName 'Name' -InputText 'Invoke-CaTool -Name' -ErrorAction Continue 2>&1)

            $aliasOutput.Count | Should -Be 1
            $aliasOutput[0].Exception.Message | Should -BeExactly "Failed to measure the completer 'catool'. The input text runs 'catoolalias', not 'catool'."
            $nameOutput.Count | Should -Be 1
            $nameOutput[0].Exception.Message | Should -BeExactly "Failed to measure the completer 'Invoke-CaTool:Name'. The cursor at position 19 is on a parameter name, where PowerShell calls no argument completer."
            @($CompleterMeasureCalls).Count | Should -Be 0
        }

        It 'refuses <Line> for the -Name target with one per-target error, <Reason>' -TestCases @(
            @{ Line = 'Invoke-CaTool -'; Reason = 'the parameter-name text'; Text = 'The cursor at position 15 is on a parameter name, where PowerShell calls no argument completer.' }
            @{ Line = 'Invoke-CaTool -Name "-"'; Reason = 'the lone-dash text'; Text = "The cursor at position 23 is on '`"-`"', a lone dash, where PowerShell calls no argument completer." }
            @{ Line = 'Invoke-CaTool -- -Name'; Reason = 'the after-dash-dash text'; Text = "The cursor at position 22 is after '--', where PowerShell calls no argument completer." }
        ) {
            param($Line, $Text)

            Register-TestInvokeCaTool

            $output = @(Measure-Completer -CommandName 'Invoke-CaTool' -ParameterName 'Name' -InputText $Line -ErrorAction Continue 2>&1)

            $output.Count | Should -Be 1
            $output[0] | Should -BeOfType ([System.Management.Automation.ErrorRecord])
            $output[0].FullyQualifiedErrorId | Should -Be 'CompleterMeasureFailed,Measure-Completer'
            $output[0].TargetObject | Should -BeExactly 'Invoke-CaTool:Name'
            $output[0].Exception.Message | Should -BeExactly "Failed to measure the completer 'Invoke-CaTool:Name'. $Text"
            @($CompleterMeasureCalls).Count | Should -Be 0
        }

        It 'resolves the parameter before -- in <Line> as the engine does, <Outcome>, and adds no other error to $Error or -ErrorVariable' -TestCases @(
            @{ Line = 'Invoke-TestTool -Bogus --'; Target = 'Invoke-TestTool:Name'; Outcome = 'refusing an unknown parameter' }
            @{ Line = 'Invoke-TestAdvTool -Ou --'; Target = 'Invoke-TestAdvTool:Other'; Outcome = 'refusing a prefix of two common parameters' }
            @{ Line = 'Invoke-TestNoSuchTool -Name --'; Target = 'Invoke-TestNoSuchTool:Name'; Outcome = 'refusing a command that does not resolve' }
            @{ Line = 'Invoke-TestAdvTool -O --'; Target = 'Invoke-TestAdvTool:Other'; Outcome = 'measuring a prefix that names one parameter of the command beside common ones' }
            @{ Line = "$($IsWindows ? 'cmd' : 'sh') -Name --"; Target = "$($IsWindows ? 'cmd' : 'sh'):Name"; Outcome = 'refusing an application, which has no parameters' }
            @{ Line = "$($IsWindows ? 'cmd' : 'sh') -Name:--"; Target = "$($IsWindows ? 'cmd' : 'sh'):Name"; Outcome = 'refusing an application, which has no parameters' }
        ) {
            param($Line, $Target, $Outcome)

            foreach ($registeredTarget in 'Invoke-TestTool:Name', 'Invoke-TestAdvTool:Name', 'Invoke-TestAdvTool:Other', 'Invoke-TestNoSuchTool:Name', $Target)
            {
                $commandName, $parameterName = $registeredTarget -split ':'
                Register-ArgumentCompleter -CommandName $commandName -ParameterName $parameterName -ScriptBlock {
                    param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)

                    $CompleterMeasureCalls.Add([pscustomobject] @{ Target = "${commandName}:$parameterName"; Word = $wordToComplete })
                    'zz'
                }
            }

            $null = TabExpansion2 -InputScript $Line -CursorColumn $Line.Length
            $engine = @(Get-TestCall -Target $Target)
            $CompleterMeasureCalls.Clear()
            $commandName, $parameterName = $Target -split ':'
            # $Error keeps at most $MaximumErrorCount entries, newest first, so the new entries are those before the newest old one.
            $newestBefore = if ($Error.Count -gt 0) { $Error[0] } else { $null }

            $records = @(Measure-Completer -CommandName $commandName -ParameterName $parameterName -InputText $Line -ErrorAction SilentlyContinue -ErrorVariable measureErrors)

            $added = @(foreach ($entry in $Error) { if ([object]::ReferenceEquals($entry, $newestBefore)) { break }; $entry })
            if ($engine.Count -gt 0)
            {
                $engine[0].Word | Should -BeExactly '--'
                $records.Count | Should -Be 1
                $records[0].WordToComplete | Should -BeExactly '--'
                $measureErrors.Count | Should -Be 0
                $added.Count | Should -Be 0
            }
            else
            {
                $records.Count | Should -Be 0
                $measureErrors.Count | Should -Be 1
                $measureErrors[0].Exception.Message | Should -BeExactly "Failed to measure the completer '$Target'. The cursor at position $($Line.Length) is on a parameter name, where PowerShell calls no argument completer."
                $added.Count | Should -Be 1 -Because 'only the refusal is added'
            }

            $Outcome -like 'measuring*' | Should -Be ($engine.Count -gt 0) -Because 'the engine calls the completer exactly when the row measures'
        }
    }

    Context 'missing and refused targets' {
        It 'reports a native target with no registration as one non-terminating CompleterMeasureFailed error' {
            $output = @(Measure-Completer -CommandName 'nope' -Native -ErrorAction Continue 2>&1)

            $output.Count | Should -Be 1
            $output[0].FullyQualifiedErrorId | Should -Be 'CompleterMeasureFailed,Measure-Completer'
            $output[0].CategoryInfo.Category | Should -Be 'InvalidOperation'
            $output[0].TargetObject | Should -BeExactly 'nope'
            $output[0].Exception.Message | Should -BeExactly "Failed to measure the completer 'nope'. No completer registration was found for the requested target."

            Measure-Completer -CommandName 'nope' -Native -ErrorAction SilentlyContinue
            $succeeded = $?
            $succeeded | Should -BeFalse
        }

        It 'stops at a missing target under -ErrorAction Stop' {
            Register-TestCaTool

            Get-TestFailureMessage -Script { Measure-Completer -CommandName 'nope', 'catool' -Native -ErrorAction Stop } |
                Should -BeExactly "Failed to measure the completer 'nope'. No completer registration was found for the requested target."
            @($CompleterMeasureCalls).Count | Should -Be 0
        }

        It 'reports a command name that selects no registration' {
            $output = @(Measure-Completer -CommandName 'nope' -ErrorAction Continue 2>&1)

            $output.Count | Should -Be 1
            $output[0].FullyQualifiedErrorId | Should -Be 'CompleterMeasureFailed,Measure-Completer'
            $output[0].TargetObject | Should -BeExactly 'nope'
            $output[0].Exception.Message | Should -BeExactly "Failed to measure the completer. No completer registration was found for the command 'nope'."
        }

        It 'measures the registered target of a call that also names a missing one' {
            Register-TestCaTool

            $output = @(Measure-Completer -CommandName 'nope', 'catool' -Native -ErrorAction Continue 2>&1)

            @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }).Count | Should -Be 1
            @($output | Where-Object { $_ -is [CompleterActions.CompleterMeasurement] }).RuntimeKey | Should -Be @('catool')
        }

        It 'reports a bare-key input object with the resolver''s text and the object as the target' {
            $output = @([pscustomobject] @{ Key = 'catool' } | Measure-Completer -ErrorAction Continue 2>&1)

            $output.Count | Should -Be 1
            $output[0].FullyQualifiedErrorId | Should -Be 'CompleterMeasureFailed,Measure-Completer'
            $output[0].Exception.Message | Should -BeLike "Failed to measure the completer. Failed to resolve a completer target from InputObject. InputObject supplies the key 'catool' without an IsNative or Native property.*"
            $output[0].TargetObject.Key | Should -BeExactly 'catool'
        }

        It 'refuses PowerShell''s native fallback completer' {
            if (-not (Get-Command -Name 'Register-ArgumentCompleter').Parameters.ContainsKey('NativeFallback'))
            {
                Set-ItResult -Skipped -Because 'the native fallback completer exists on 7.6 and later'
                return
            }

            $fallback = @{
                NativeFallback = $true
                ScriptBlock    = {
                    param($wordToComplete, $commandAst, $cursorPosition)

                    $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'fallback'; Word = $wordToComplete; Cursor = $cursorPosition; Command = $commandAst.Extent.Text })
                    'fb'
                }
            }
            Register-ArgumentCompleter @fallback

            $output = @(Get-Completer -State Discovered | Where-Object { $_.RuntimeKey -ceq $script:FallbackKey } | Measure-Completer -ErrorAction Continue 2>&1)

            $output.Count | Should -Be 1
            $output[0].Exception.Message | Should -BeExactly "Failed to measure the completer '$($script:FallbackKey)'. The target is PowerShell's native fallback completer, which Measure-Completer does not measure."
            @($CompleterMeasureCalls).Count | Should -Be 0
        }

        It 'writes a Measured verbose line for each target' {
            Register-TestCaTool

            $verbose = @(
                Measure-Completer -CommandName 'catool' -Verbose 4>&1 |
                    Where-Object { $_ -is [System.Management.Automation.VerboseRecord] } |
                    ForEach-Object Message
            )

            $verbose.Count | Should -Be 3
            $verbose[0] | Should -Match "^Measured 'catool': Active, call \d+[.,]\d\d ms, 2 results\.$"
            $verbose[1] | Should -Match "^Measured 'catool:Mode': Active, call \d+[.,]\d\d ms, 1 results\.$"
            $verbose[2] | Should -Match "^Measured 'catool:Name': Active, call \d+[.,]\d\d ms, 1 results\.$"
        }

        It 'leaves the parts that do not apply out of the Measured line of a Pending, Failed, and Stale target' {
            $null = Register-Completer -LiteralPath $script:SlowFixturePath -Lazy -Trusted -CommandName 'measurelazy' -Native
            $null = Register-Completer -LiteralPath $script:ThrowingFixturePath -Lazy -Trusted -CommandName 'measurethrow' -Native
            $null = Register-Completer -CommandName 'measureremoved' -Native -ScriptBlock { 'r' }
            Invoke-TestRuntimeCompleterCleanup -CommandName 'measureremoved' -CompleterType 'Native'

            $first = @(
                Measure-Completer -CommandName 'measurelazy', 'measurethrow', 'measureremoved' -Native -Verbose 4>&1 |
                    Where-Object { $_ -is [System.Management.Automation.VerboseRecord] -and $_.Message -like 'Measured *' } |
                    ForEach-Object Message
            )
            $second = @(
                Measure-Completer -CommandName 'measurethrow' -Native -Verbose 4>&1 |
                    Where-Object { $_ -is [System.Management.Automation.VerboseRecord] -and $_.Message -like 'Measured *' } |
                    ForEach-Object Message
            )

            $first.Count | Should -Be 3
            $first[0] | Should -Match "^Measured 'measurelazy': Pending, load \d+[.,]\d\d ms, call \d+[.,]\d\d ms, 2 results\.$"
            $first[1] | Should -Match "^Measured 'measurethrow': Pending, load \d+[.,]\d\d ms\.$"
            $first[2] | Should -BeExactly "Measured 'measureremoved': Stale."
            $second.Count | Should -Be 1
            $second[0] | Should -BeExactly "Measured 'measurethrow': Failed."
        }
    }

    Context 'states' {
        It 'calls an Active target once, and calls the live entry for a record piped from before a reset and reload' {
            $null = Register-Completer -LiteralPath $script:SlowFixturePath -Lazy -Trusted -CommandName 'measurelazy' -Native
            $null = Measure-Completer -CommandName 'measurelazy' -Native
            $before = Get-Completer -CommandName 'measurelazy' -Native
            $CompleterMeasureCalls.Clear()

            $active = @(Measure-Completer -CommandName 'measurelazy' -Native)

            $active.Count | Should -Be 1
            $active[0].State | Should -Be 'Active'
            $active[0].LoadMilliseconds | Should -BeNull
            @(Get-TestCall -Target 'measurelazy').Count | Should -Be 1
            Get-TestCall -Target 'measurelazy-load' | Should -BeNullOrEmpty

            Reset-Completer -CommandName 'measurelazy' -Native
            $null = Measure-Completer -CommandName 'measurelazy' -Native
            $reloadMarker = @(Get-TestCall -Target 'measurelazy-load')[-1].Marker
            $CompleterMeasureCalls.Clear()

            $piped = @($before | Measure-Completer)

            $piped.Count | Should -Be 1
            $piped[0].State | Should -Be 'Active'
            @(Get-TestCall -Target 'measurelazy').Marker | Should -Be @($reloadMarker) -Because 'the live entry is the reloaded script''s completer, not the one on the record'
        }

        It 'loads a Pending target, times the load apart from the call, and finds its sibling Active' {
            $null = Register-Completer -LiteralPath $script:SlowFixturePath -Lazy -Trusted -CommandName 'measurelazy', 'measurelazy2' -Native

            $records = @(Measure-Completer -CommandName 'measurelazy', 'measurelazy2' -Native)

            $records.Count | Should -Be 2
            $records[0].State | Should -Be 'Pending'
            $records[0].LoadMilliseconds | Should -BeGreaterOrEqual 120
            $records[0].ElapsedMilliseconds | Should -BeLessThan $records[0].LoadMilliseconds
            $records[0].ResultCount | Should -Be 2
            $records[1].State | Should -Be 'Active'
            $records[1].LoadMilliseconds | Should -BeNull
            $records[1].ResultCount | Should -Be 2
            @(Get-Completer -CommandName 'measurelazy', 'measurelazy2' -Native).State | Should -Be @('Active', 'Active')
            @(Get-TestCall -Target 'measurelazy-load').Count | Should -Be 1
            @(Get-TestCall -Target 'measurelazy').Count | Should -Be 2
        }

        It 'reports the new LoadError of a Pending target whose script throws, and calls nothing' {
            $null = Register-Completer -LiteralPath $script:ThrowingFixturePath -Lazy -Trusted -CommandName 'measurethrow' -Native

            $records = @(Measure-Completer -CommandName 'measurethrow' -Native)
            $failed = Get-Completer -CommandName 'measurethrow' -Native

            $records.Count | Should -Be 1
            $records[0].State | Should -Be 'Pending'
            $records[0].LoadMilliseconds | Should -Not -BeNullOrEmpty
            $records[0].ElapsedMilliseconds | Should -BeNull
            $records[0].ResultCount | Should -BeNull
            $records[0].DiscardedCount | Should -BeNull
            $records[0].ErrorCount | Should -Be 0
            $failed.State | Should -Be 'Failed'
            $records[0].Error | Should -BeExactly $failed.LoadError
            $records[0].Error | Should -Match 'measure fixture load failure'
            @(Get-TestCall -Target 'measurethrow-load').Count | Should -Be 1
        }

        It 'reports a Pending target whose script removes its own target as not activated, and calls nothing' {
            $null = Register-Completer -LiteralPath $script:UnregisteringFixturePath -Lazy -Trusted -CommandName 'measureunregister' -Native

            $records = @(Measure-Completer -CommandName 'measureunregister' -Native)

            $records.Count | Should -Be 1
            $records[0].State | Should -Be 'Pending'
            $records[0].LoadMilliseconds | Should -Not -BeNullOrEmpty
            $records[0].Error | Should -BeExactly 'The load did not activate the target; it is now unregistered.'
            $records[0].ElapsedMilliseconds | Should -BeNull
            $records[0].ResultCount | Should -BeNull
            $records[0].DiscardedCount | Should -BeNull
            Get-TestCall -Target 'measureunregister' | Should -BeNullOrEmpty
            Get-Completer -CommandName 'measureunregister' -Native | Should -BeNullOrEmpty
        }

        It 'reports a Pending target whose script registers its own target again as not activated, and calls nothing' {
            $null = Register-Completer -LiteralPath $script:ReregisteringFixturePath -Lazy -Trusted -CommandName 'measurereregister' -Native

            $records = @(Measure-Completer -CommandName 'measurereregister' -Native)
            $after = Get-Completer -CommandName 'measurereregister' -Native

            $records.Count | Should -Be 1
            $records[0].State | Should -Be 'Pending'
            $records[0].LoadMilliseconds | Should -Not -BeNullOrEmpty
            $records[0].Error | Should -BeExactly 'The load did not activate the target; it is now Active.'
            $records[0].ElapsedMilliseconds | Should -BeNull
            $records[0].ResultCount | Should -BeNull
            $records[0].DiscardedCount | Should -BeNull
            Get-TestCall -Target 'measurereregister' | Should -BeNullOrEmpty
            $after.State | Should -Be 'Active'
            $after.ScriptPath | Should -BeNullOrEmpty -Because 'the script block the load registered owns the target now'
        }

        It 'reports a Failed target with its LoadError unchanged, and loads and calls nothing' {
            $null = Register-Completer -LiteralPath $script:ThrowingFixturePath -Lazy -Trusted -CommandName 'measurethrow' -Native
            $null = Measure-Completer -CommandName 'measurethrow' -Native
            $loadError = (Get-Completer -CommandName 'measurethrow' -Native).LoadError
            $tablesBefore = Get-TestTableSnapshot -CommandName 'measurethrow'
            $CompleterMeasureCalls.Clear()

            $records = @(Measure-Completer -CommandName 'measurethrow' -Native)
            $after = Get-Completer -CommandName 'measurethrow' -Native

            Get-TestTableSnapshot -CommandName 'measurethrow' | Should -BeExactly $tablesBefore -Because 'measuring writes neither the managed table nor the runtime entries'
            $records.Count | Should -Be 1
            $records[0].State | Should -Be 'Failed'
            $records[0].Error | Should -BeExactly $loadError
            $records[0].LoadMilliseconds | Should -BeNull
            $records[0].ElapsedMilliseconds | Should -BeNull
            $records[0].ResultCount | Should -BeNull
            $records[0].DiscardedCount | Should -BeNull
            $after.State | Should -Be 'Failed'
            $after.LoadError | Should -BeExactly $loadError
            @($CompleterMeasureCalls).Count | Should -Be 0
        }

        It 'calls the live entry of a <State> target replaced outside the module and reports Conflicted' -TestCases @(
            @{ State = 'Stale' }
            @{ State = 'Failed' }
        ) {
            param($State)

            if ($State -eq 'Stale')
            {
                $null = Register-Completer -CommandName 'measurereplaced' -Native -ScriptBlock { 'managed' }
            }
            else
            {
                $null = Register-Completer -LiteralPath $script:ThrowingFixturePath -Lazy -Trusted -CommandName 'measurereplaced' -Native
                $null = Measure-Completer -CommandName 'measurereplaced' -Native
            }

            Register-ArgumentCompleter -Native -CommandName 'measurereplaced' -ScriptBlock {
                param($wordToComplete, $commandAst, $cursorPosition)

                $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'replacement'; Word = $wordToComplete; Cursor = $cursorPosition; Command = $commandAst.Extent.Text })
                'r1'
            }
            @(Get-Completer -CommandName 'measurereplaced' -Native | ForEach-Object { "$($_.State)" } | Sort-Object) | Should -Be @('Conflicted', $State)
            $tablesBefore = Get-TestTableSnapshot -CommandName 'measurereplaced'
            $entryBefore = Get-TestRuntimeScriptBlock -CommandName 'measurereplaced'
            $CompleterMeasureCalls.Clear()

            $records = @(Measure-Completer -CommandName 'measurereplaced' -Native)

            Get-TestTableSnapshot -CommandName 'measurereplaced' | Should -BeExactly $tablesBefore -Because 'measuring writes neither the managed table nor the runtime entries'
            [object]::ReferenceEquals((Get-TestRuntimeScriptBlock -CommandName 'measurereplaced'), $entryBefore) | Should -BeTrue
            $records.Count | Should -Be 1
            $records[0].State | Should -Be 'Conflicted'
            $records[0].ResultCount | Should -Be 1
            @(Get-TestCall -Target 'replacement').Count | Should -Be 1
        }

        It 'reports a target removed outside the module as Stale, and calls nothing' {
            $null = Register-Completer -CommandName 'measureremoved' -Native -ScriptBlock {
                param($wordToComplete, $commandAst, $cursorPosition)

                $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'measureremoved'; Word = $wordToComplete; Cursor = $cursorPosition; Command = $commandAst.Extent.Text })
                'r'
            }
            Invoke-TestRuntimeCompleterCleanup -CommandName 'measureremoved' -CompleterType 'Native'
            $tablesBefore = Get-TestTableSnapshot -CommandName 'measureremoved'

            $records = @(Measure-Completer -CommandName 'measureremoved' -Native)

            Get-TestTableSnapshot -CommandName 'measureremoved' | Should -BeExactly $tablesBefore -Because 'measuring writes neither the managed table nor the runtime entries'
            $records.Count | Should -Be 1
            $records[0].State | Should -Be 'Stale'
            $records[0].Error | Should -BeExactly 'The managed registration is stale and nothing is registered in the runtime, so there is no completer to call.'
            $records[0].ElapsedMilliseconds | Should -BeNull
            $records[0].ResultCount | Should -BeNull
            $records[0].DiscardedCount | Should -BeNull
            @($CompleterMeasureCalls).Count | Should -Be 0
        }

        It 'calls a Discovered target' {
            Register-ArgumentCompleter -Native -CommandName 'measurediscovered' -ScriptBlock {
                param($wordToComplete, $commandAst, $cursorPosition)

                $CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'measurediscovered'; Word = $wordToComplete; Cursor = $cursorPosition; Command = $commandAst.Extent.Text })
                'd1'
            }
            $tablesBefore = Get-TestTableSnapshot -CommandName 'measurediscovered'
            $entryBefore = Get-TestRuntimeScriptBlock -CommandName 'measurediscovered'

            $records = @(Measure-Completer -CommandName 'measurediscovered' -Native)

            Get-TestTableSnapshot -CommandName 'measurediscovered' | Should -BeExactly $tablesBefore -Because 'measuring writes neither the managed table nor the runtime entries'
            [object]::ReferenceEquals((Get-TestRuntimeScriptBlock -CommandName 'measurediscovered'), $entryBefore) | Should -BeTrue
            $records.Count | Should -Be 1
            $records[0].State | Should -Be 'Discovered'
            $records[0].ResultCount | Should -Be 1
            @(Get-TestCall -Target 'measurediscovered').Count | Should -Be 1
        }
    }

    Context 'completer output' {
        It 'keeps a completer''s non-terminating error non-terminating under a <Scope> Stop preference in the caller' -TestCases @(
            @{ Scope = 'Script' }
            @{ Scope = 'Global' }
        ) {
            param($Scope)

            $childPath = Join-Path -Path $TestDrive -ChildPath 'measure-stop.ps1'
            Set-Content -LiteralPath $childPath -Encoding utf8 -Value @'
param([string] $ManifestPath, [string] $Scope)

Import-Module -Name $ManifestPath -Force
$null = Register-Completer -CommandName 'measureerror' -Native -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)

    Write-Error 'x'
    'after'
}

if ($Scope -eq 'Global')
{
    Set-Variable -Name 'ErrorActionPreference' -Value 'Stop' -Scope Global
}
else
{
    $ErrorActionPreference = 'Stop'
}

$output = @(Measure-Completer -CommandName 'measureerror' -Native -Verbose 4>&1 2>&1)
$records = @($output | Where-Object { $_ -is [CompleterActions.CompleterMeasurement] })

[pscustomobject] @{
    ModuleBase   = (Get-Module -Name 'CompleterActions').ModuleBase
    Records      = $records.Count
    ErrorRecords = @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }).Count
    ResultCount  = $records[0].ResultCount
    ErrorCount   = $records[0].ErrorCount
    Error        = $records[0].Error
    Verbose      = @($output | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] } | ForEach-Object Message)
} | ConvertTo-Json -Compress
'@

            $output = @(& $script:PwshPath -NoProfile -NoLogo -NonInteractive -File $childPath -ManifestPath $script:ManifestPath -Scope $Scope 2>&1)

            $LASTEXITCODE | Should -Be 0 -Because ($output -join [Environment]::NewLine)
            @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }) | Should -BeNullOrEmpty -Because 'the child writes nothing to its error stream'
            $result = $output[-1] | ConvertFrom-Json
            $result.ModuleBase | Should -Be $script:RepoRoot
            $result.Records | Should -Be 1
            $result.ErrorRecords | Should -Be 0 -Because 'the completer''s error is counted on the record, not written to the caller''s error stream'
            $result.ResultCount | Should -Be 1
            $result.ErrorCount | Should -Be 1
            $result.Error | Should -BeExactly ''
            @($result.Verbose).Count | Should -Be 2
            $result.Verbose[0] | Should -BeExactly "'measureerror' wrote an error: x"
            $result.Verbose[1] | Should -Match "^Measured 'measureerror': Active, call \d+[.,]\d\d ms, 1 results\.$"
        }

        It 'keeps -ErrorAction <ErrorAction> to the command''s own errors, so a completer''s error is counted on the record' -TestCases @(
            @{ ErrorAction = 'Stop' }
            @{ ErrorAction = 'SilentlyContinue' }
            @{ ErrorAction = 'Ignore' }
        ) {
            param($ErrorAction)

            $null = Register-Completer -CommandName 'measureerroraction' -Native -ScriptBlock {
                param($wordToComplete, $commandAst, $cursorPosition)

                Write-Error 'x'
                'after'
            }

            $output = @(Measure-Completer -CommandName 'measureerroraction' -Native -ErrorAction $ErrorAction 2>&1)

            $output.Count | Should -Be 1 -Because 'no error record reaches the caller'
            $output[0] | Should -BeOfType ([CompleterActions.CompleterMeasurement])
            $output[0].ResultCount | Should -Be 1
            $output[0].ErrorCount | Should -Be 1
            $output[0].Error | Should -BeExactly ''
        }

        It 'puts the innermost message of a terminating error, <Message>, on the record and writes nothing to the caller''s error stream' -TestCases @(
            @{ Name = 'measurethrows'; Message = 'boom'; Completer = { param($wordToComplete, $commandAst, $cursorPosition) throw 'boom' } }
            @{ Name = 'measureinner'; Message = 'inner'; Completer = { param($wordToComplete, $commandAst, $cursorPosition) throw [System.InvalidOperationException]::new('outer', [System.FormatException]::new('inner')) } }
            @{ Name = 'measurestopself'; Message = 'stopped'; Completer = { param($wordToComplete, $commandAst, $cursorPosition) 'first'; Write-Error 'stopped' -ErrorAction Stop } }
            @{ Name = 'measurestoppref'; Message = 'stopped by the preference'; Completer = { param($wordToComplete, $commandAst, $cursorPosition) $ErrorActionPreference = 'Stop'; Write-Error 'stopped by the preference' } }
        ) {
            param($Name, $Message, $Completer)

            $null = Register-Completer -CommandName $Name -Native -ScriptBlock $Completer

            $output = @(Measure-Completer -CommandName $Name -Native -ErrorAction Continue -ErrorVariable measureErrors 2>&1)

            $output.Count | Should -Be 1
            $output[0] | Should -BeOfType ([CompleterActions.CompleterMeasurement])
            $output[0].Error | Should -BeExactly $Message
            $output[0].ResultCount | Should -Be 0
            $output[0].DiscardedCount | Should -Be 0
            $output[0].ErrorCount | Should -Be 0
            $output[0].ElapsedMilliseconds | Should -Not -BeNullOrEmpty
            $measureErrors.Count | Should -Be 0
        }

        It 'counts an item whose text cannot be taken as discarded and writes nothing to the caller''s error stream' {
            $null = Register-Completer -CommandName 'measuretostring' -Native -ScriptBlock {
                param($wordToComplete, $commandAst, $cursorPosition)

                'ok'
                [pscustomobject] @{} | Add-Member -MemberType ScriptMethod -Name ToString -Value { throw 'tostring boom' } -Force -PassThru
                $null
            }

            $output = @(Measure-Completer -CommandName 'measuretostring' -Native -ErrorAction Continue -ErrorVariable measureErrors 2>&1)

            $output.Count | Should -Be 1
            $output[0] | Should -BeOfType ([CompleterActions.CompleterMeasurement])
            $output[0].ResultCount | Should -Be 1
            $output[0].DiscardedCount | Should -Be 2
            $output[0].ErrorCount | Should -Be 0
            $output[0].Error | Should -BeExactly ''
            $measureErrors.Count | Should -Be 0
        }

        It 'leaves the errors of the <Case> completer in $Error, and writes none to -ErrorVariable or the caller''s error stream' -TestCases @(
            @{ Case = 'Write-Error'; Message = 'x'; Completer = { param($wordToComplete, $commandAst, $cursorPosition) Write-Error 'x'; 'after' } }
            @{ Case = 'throw'; Message = 'boom'; Completer = { param($wordToComplete, $commandAst, $cursorPosition) throw 'boom' } }
        ) {
            param($Message, $Completer)

            $null = Register-Completer -CommandName 'measureerrorlist' -Native -ScriptBlock $Completer
            # $Error keeps at most $MaximumErrorCount entries, newest first, so the new entries are those before the newest old one.
            $newestBefore = if ($Error.Count -gt 0) { $Error[0] } else { $null }

            $output = @(Measure-Completer -CommandName 'measureerrorlist' -Native -ErrorAction Continue -ErrorVariable measureErrors 2>&1)

            $added = [System.Collections.Generic.List[object]]::new()
            foreach ($entry in $Error)
            {
                if ([object]::ReferenceEquals($entry, $newestBefore))
                {
                    break
                }

                $added.Add($entry)
            }

            $output.Count | Should -Be 1 -Because 'no error record reaches the caller''s error stream'
            $output[0] | Should -BeOfType ([CompleterActions.CompleterMeasurement])
            $measureErrors.Count | Should -Be 0
            $added.Count | Should -BeGreaterThan 0
            @($added | ForEach-Object { $exception = if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.Exception } else { $_ }; $exception.GetBaseException().Message }) |
                Should -Contain $Message
        }

        It 'keeps ErrorCount and Error to the completer''s own errors when it also writes discarded items' {
            $null = Register-Completer -CommandName 'measurecount' -Native -ScriptBlock {
                param($wordToComplete, $commandAst, $cursorPosition)

                Write-Error 'x'
                'aa'
                $null
                ''
            }

            $output = @(Measure-Completer -CommandName 'measurecount' -Native 3>&1 2>&1)

            $output.Count | Should -Be 1 -Because 'Measure-Completer writes no warning and no error for a discarded item'
            $output[0] | Should -BeOfType ([CompleterActions.CompleterMeasurement])
            $output[0].ResultCount | Should -Be 1
            $output[0].DiscardedCount | Should -Be 2
            $output[0].ErrorCount | Should -Be 1
            $output[0].Error | Should -BeExactly ''
        }

        It 'lets host, warning, and information output of the completer reach their streams' {
            $null = Register-Completer -CommandName 'measurestreams' -Native -ScriptBlock {
                param($wordToComplete, $commandAst, $cursorPosition)

                Write-Host 'host text'
                Write-Warning 'warning text'
                Write-Information 'information text'
                's1'
            }

            $output = @(Measure-Completer -CommandName 'measurestreams' -Native 3>&1 6>&1)
            $information = @($output | Where-Object { $_ -is [System.Management.Automation.InformationRecord] })

            @($output | Where-Object { $_ -is [CompleterActions.CompleterMeasurement] }).ResultCount | Should -Be @(1)
            @($output | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }).Message | Should -Be @('warning text')
            @($information | Where-Object { $_.Tags -contains 'PSHOST' } | ForEach-Object { "$($_.MessageData)" }) | Should -Be @('host text')
            @($information | Where-Object { $_.Tags -notcontains 'PSHOST' } | ForEach-Object { "$($_.MessageData)" }) | Should -Be @('information text')
        }

        It 'counts <ResultCount> results and <DiscardedCount> discarded items for <Case>, as PowerShell 7.7 makes matches of them' -TestCases @(
            @{ Case = "'aa', a CompletionResult, 5, `$null"; ResultCount = 3; DiscardedCount = 1; OlderEngineFailure = [System.NullReferenceException]; Completer = { param($wordToComplete, $commandAst, $cursorPosition) 'aa'; [System.Management.Automation.CompletionResult]::new('cc'); 5; $null } }
            @{ Case = "the same list with '' appended"; ResultCount = 3; DiscardedCount = 2; OlderEngineFailure = [System.NullReferenceException]; Completer = { param($wordToComplete, $commandAst, $cursorPosition) 'aa'; [System.Management.Automation.CompletionResult]::new('cc'); 5; $null; '' } }
            @{ Case = "'aa', a CompletionResult, 5, ''"; ResultCount = 3; DiscardedCount = 1; OlderEngineFailure = [System.ArgumentNullException]; Completer = { param($wordToComplete, $commandAst, $cursorPosition) 'aa'; [System.Management.Automation.CompletionResult]::new('cc'); 5; '' } }
            @{ Case = ",@('n1', 'n2')"; ResultCount = 1; DiscardedCount = 0; OlderEngineFailure = $null; Completer = { param($wordToComplete, $commandAst, $cursorPosition) , @('n1', 'n2') } }
            @{ Case = 'a completer that writes nothing'; ResultCount = 0; DiscardedCount = 0; OlderEngineFailure = $null; Completer = { param($wordToComplete, $commandAst, $cursorPosition) } }
            @{ Case = 'throw'; ResultCount = 0; DiscardedCount = 0; OlderEngineFailure = $null; Completer = { param($wordToComplete, $commandAst, $cursorPosition) throw 'boom' } }
            @{ Case = "'aa' and `$null, then throw"; ResultCount = 0; DiscardedCount = 0; OlderEngineFailure = $null; Completer = { param($wordToComplete, $commandAst, $cursorPosition) 'aa'; $null; throw 'boom' } }
            # The engine's test for an empty item is that its PSObject.ToString() is empty, which neither "$item" nor
            # $item.ToString() matches for every item.
            @{ Case = "'zz' and a space"; ResultCount = 2; DiscardedCount = 0; OlderEngineFailure = $null; Completer = { param($wordToComplete, $commandAst, $cursorPosition) 'zz'; ' ' } }
            @{ Case = "'zz' and an empty array"; ResultCount = 1; DiscardedCount = 1; OlderEngineFailure = [System.ArgumentNullException]; Completer = { param($wordToComplete, $commandAst, $cursorPosition) 'zz'; , @() } }
            @{ Case = "'zz' and an object whose ToString() is empty"; ResultCount = 1; DiscardedCount = 1; OlderEngineFailure = [System.ArgumentNullException]; Completer = { param($wordToComplete, $commandAst, $cursorPosition) 'zz'; [System.Text.StringBuilder]::new() } }
            @{ Case = "'zz' and a string whose ToString script method returns ''"; ResultCount = 1; DiscardedCount = 1; OlderEngineFailure = [System.ArgumentNullException]; Completer = { param($wordToComplete, $commandAst, $cursorPosition) 'zz'; 'x' | Add-Member -MemberType ScriptMethod -Name ToString -Value { '' } -Force -PassThru } }
            @{ Case = "'zz' and a CompletionResult whose ToString script method returns ''"; ResultCount = 2; DiscardedCount = 0; OlderEngineFailure = $null; Completer = { param($wordToComplete, $commandAst, $cursorPosition) 'zz'; [System.Management.Automation.CompletionResult]::new('cc') | Add-Member -MemberType ScriptMethod -Name ToString -Value { '' } -Force -PassThru } }
            @{ Case = "'zz' and a custom object with a property"; ResultCount = 2; DiscardedCount = 0; OlderEngineFailure = $null; Completer = { param($wordToComplete, $commandAst, $cursorPosition) 'zz'; [pscustomobject] @{ a = 1 } } }
            @{ Case = "a single ''"; ResultCount = 0; DiscardedCount = 1; Single = $true; OlderEngineFailure = [System.ArgumentNullException]; Completer = { param($wordToComplete, $commandAst, $cursorPosition) '' } }
            @{ Case = 'a single $null'; ResultCount = 0; DiscardedCount = 1; Single = $true; OlderEngineFailure = [System.NullReferenceException]; Completer = { param($wordToComplete, $commandAst, $cursorPosition) $null } }
            @{ Case = "a single [pscustomobject]''"; ResultCount = 0; DiscardedCount = 1; Single = $true; OlderEngineFailure = [System.ArgumentNullException]; Completer = { param($wordToComplete, $commandAst, $cursorPosition) [pscustomobject] '' } }
            @{ Case = "`$null and ''"; ResultCount = 0; DiscardedCount = 2; OlderEngineFailure = [System.NullReferenceException]; Completer = { param($wordToComplete, $commandAst, $cursorPosition) $null; '' } }
            @{ Case = 'a single empty array'; ResultCount = 0; DiscardedCount = 1; OlderEngineFailure = [System.ArgumentNullException]; Completer = { param($wordToComplete, $commandAst, $cursorPosition) , @() } }
            @{ Case = "'zz' and an object whose ToString() throws"; ResultCount = 1; DiscardedCount = 1; EngineFailure = 'tostring boom'; Completer = { param($wordToComplete, $commandAst, $cursorPosition) 'zz'; [pscustomobject] @{} | Add-Member -MemberType ScriptMethod -Name ToString -Value { throw 'tostring boom' } -Force -PassThru } }
        ) {
            param($Case, $ResultCount, $DiscardedCount, $Single, $OlderEngineFailure, $EngineFailure, $Completer)

            $null = Register-Completer -CommandName 'measurecount' -Native -ScriptBlock $Completer

            $records = @(Measure-Completer -CommandName 'measurecount' -Native 3>&1 2>&1)

            $records.Count | Should -Be 1 -Because 'a discarded item makes Measure-Completer write no warning and no error'
            $records[0].ResultCount | Should -Be $ResultCount
            $records[0].DiscardedCount | Should -Be $DiscardedCount
            $records[0].ErrorCount | Should -Be 0

            # A native completer that makes no match falls back to file names, so the engine completes in an empty directory.
            $emptyDirectory = New-Item -ItemType Directory -Path (Join-Path -Path $TestDrive -ChildPath 'measurecount') -Force
            $oneFileDirectory = New-Item -ItemType Directory -Path (Join-Path -Path $TestDrive -ChildPath 'measurecountonefile') -Force
            $null = New-Item -ItemType File -Path (Join-Path -Path $oneFileDirectory.FullName -ChildPath 'onefile.txt') -Force
            $isOlderEngine = [version]::new($PSVersionTable.PSVersion.Major, $PSVersionTable.PSVersion.Minor) -lt [version] '7.7'
            Push-Location -LiteralPath $emptyDirectory.FullName

            try
            {
                if ($EngineFailure)
                {
                    # Every engine takes an item's text without a guard, outside the try around the completer's call.
                    $thrown = { TabExpansion2 -InputScript 'measurecount ' -CursorColumn 13 } | Should -Throw -PassThru
                    $thrown.Exception.GetBaseException().Message | Should -BeExactly $EngineFailure
                }
                # PowerShell 7.4 to 7.6 read each item's BaseObject without a null check and make a CompletionResult, which refuses
                # empty text, of every other item, outside the try of CommandCompletion.CompleteInput, so a $null or an empty item
                # fails the whole completion.
                elseif ($null -ne $OlderEngineFailure -and $isOlderEngine)
                {
                    $thrown = { TabExpansion2 -InputScript 'measurecount ' -CursorColumn 13 } | Should -Throw -PassThru
                    $thrown.Exception.GetBaseException() | Should -BeOfType $OlderEngineFailure
                }
                else
                {
                    @((TabExpansion2 -InputScript 'measurecount ' -CursorColumn 13).CompletionMatches).Count | Should -Be $ResultCount

                    # PowerShell 7.7 falls back to file names when every item is discarded, except for a single $null or a
                    # single item whose base object is '', which it takes as completed with no results.
                    if ($ResultCount -eq 0 -and $DiscardedCount -gt 0)
                    {
                        Set-Location -LiteralPath $oneFileDirectory.FullName
                        $expectedMatch = if ($Single) { '' } else { 'onefile.txt' }
                        (@((TabExpansion2 -InputScript 'measurecount ' -CursorColumn 13).CompletionMatches | ForEach-Object ListItemText) -join '|') | Should -BeExactly $expectedMatch
                    }
                }
            }
            finally
            {
                Pop-Location
            }
        }

        It 'counts a lone item whose base object is '''' as discarded whatever its text, as PowerShell 7.7 makes no match of it' {
            $null = Register-Completer -CommandName 'measurecount' -Native -ScriptBlock {
                param($wordToComplete, $commandAst, $cursorPosition)

                '' | Add-Member -MemberType ScriptMethod -Name ToString -Value { 'x' } -Force -PassThru
            }

            $records = @(Measure-Completer -CommandName 'measurecount' -Native)

            $records.Count | Should -Be 1
            $records[0].ResultCount | Should -Be 0
            $records[0].DiscardedCount | Should -Be 1

            # PowerShell 7.7 takes a lone '' as no results, without a fallback; PowerShell 7.4 to 7.6 make a match of its text.
            $expectedText = if ([version]::new($PSVersionTable.PSVersion.Major, $PSVersionTable.PSVersion.Minor) -lt [version] '7.7') { 'x' } else { '' }
            (@((TabExpansion2 -InputScript 'measurecount ' -CursorColumn 13).CompletionMatches | ForEach-Object CompletionText) -join '|') | Should -BeExactly $expectedText
        }

        It 'times a completer that sleeps 50 ms at 50 ms or more, as a double' {
            $null = Register-Completer -CommandName 'measuresleep' -Native -ScriptBlock {
                param($wordToComplete, $commandAst, $cursorPosition)

                Start-Sleep -Milliseconds 50
                's'
            }

            $record = Measure-Completer -CommandName 'measuresleep' -Native

            $record.ElapsedMilliseconds | Should -BeOfType ([double])
            $record.ElapsedMilliseconds | Should -BeGreaterOrEqual 50
            [System.Diagnostics.Stopwatch]::IsHighResolution | Should -BeTrue -Because 'the help says the timer is high-resolution on every platform'
        }

        It 'keeps a break or continue in a completer inside its own call, with no results, and measures the next target' {
            $null = Register-Completer -CommandName 'measurebreak' -Native -ScriptBlock { param($wordToComplete, $commandAst, $cursorPosition) 'b1'; break }
            $null = Register-Completer -CommandName 'measurecontinue' -Native -ScriptBlock { param($wordToComplete, $commandAst, $cursorPosition) 'c1'; continue }
            Register-TestCaTool

            # The one-pass loop keeps a break or continue that escaped Measure-Completer inside this test.
            do
            {
                $records = @(Measure-Completer -CommandName 'measurebreak', 'measurecontinue', 'catool' -Native)
            }
            while ($false)

            @($records.RuntimeKey) | Should -Be @('measurebreak', 'measurecontinue', 'catool')
            @($records.ResultCount) | Should -Be @(0, 0, 2)
            @($records.Error) | Should -Be @('', '', '')
        }
    }

    Context 'neutrality' {
        It 'leaves the PSReadLine key handlers and the Active entry unchanged around measuring an Active and a Pending target' {
            Import-Module -Name 'PSReadLine' -ErrorAction SilentlyContinue

            if ($null -eq (Get-Module -Name 'PSReadLine'))
            {
                Set-ItResult -Skipped -Because 'PSReadLine is not loaded in this session'
                return
            }

            Register-TestCaTool
            $null = Register-Completer -LiteralPath $script:SlowFixturePath -Lazy -Trusted -CommandName 'measurelazy' -Native
            $entryBefore = Get-TestRuntimeScriptBlock -CommandName 'catool'
            $before = @(Get-PSReadLineKeyHandler -Bound -Unbound | ForEach-Object { '{0}={1}' -f $_.Key, $_.Function })

            $records = @(Measure-Completer -CommandName 'catool', 'measurelazy' -Native)

            $after = @(Get-PSReadLineKeyHandler -Bound -Unbound | ForEach-Object { '{0}={1}' -f $_.Key, $_.Function })
            @($records.State) | Should -Be @('Active', 'Pending')
            $before.Count | Should -BeGreaterThan 0
            $after | Should -Be $before
            [object]::ReferenceEquals((Get-TestRuntimeScriptBlock -CommandName 'catool'), $entryBefore) | Should -BeTrue
        }
    }
}
