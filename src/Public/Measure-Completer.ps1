<#
.SYNOPSIS
Calls the registered completer of each target once, the way the engine does, and reports how long it took, what it returned, and any error it raised.

.DESCRIPTION
Calls the completer script block in each target's live runtime entry directly,
not through TabExpansion2, with the arguments the completion engine would pass
for the command line, and writes one CompleterActions.CompleterMeasurement
record per target as soon as the target is measured. TabExpansion2 swallows a
completer's exception, cannot attribute a match to one target or time one, and
cannot separate a lazy load from the call.

The targets are every registration Get-Completer returns for a command name,
or the native, command-parameter, or piped targets Reset-Completer takes.
Targets are measured in the order they resolve, and a target already measured
in the call is skipped, so a Stale or Failed record and its Conflicted twin
give one measurement.

The line is -InputText, or for each target '<CommandName> ' or
'<CommandName> -<ParameterName> ', with the cursor at the end. It is parsed as
PowerShell and turned into the word, command, and cursor the engine passes.
The command is the innermost one around the cursor, alone: in
'echo 1; git sta' it is 'git sta'. The word is what the engine passes for the
element under the cursor: a bare word's value with its escapes and quotes
removed, a quoted string's value between plain quotes of its kind, which also
closes a quote left open, a number or parameter token as typed, and the
argument of -x:val when the cursor is in it; between elements it is empty. A
line where the engine calls no completer fails the call before any target is
measured: no command at the cursor, the cursor on the command name, on a
variable, a splat, a parenthesised expression, a script block, or a
redirection target, and the cursor on a string that holds a variable, which
the engine evaluates first, so give the evaluated text instead. A line runs a
native target when its command is a word or quoted string whose value, file
name, or file name without extension equals the target's CommandName,
ignoring case, so git.exe and a full path to it run the git target; an alias
of a native command does not. It runs a parameter target when its command
equals the CommandName, ignoring case, or is an alias that resolves to it from
the global scope, and the completer gets the target's CommandName and
ParameterName, as the engine passes them for an alias, other casing, or an
abbreviated parameter. A line that does not run a target fails that target
only. For a parameter target, three more lines fail that target only, where
the engine as a rule calls no completer for it: a cursor on a parameter name,
such as -Na, --, or a lone - that is an element of the command, where the
engine completes parameter names; a cursor on a lone dash written as a string,
spaces around it aside: quoted ("-" or " -"), escaped (`-), or attached
(-Name:-), but not a bare or escaped dash that is an item of an array (a,- or
a,`-), which the engine passes as the word; and a cursor on an element after
--, which ends the parameters, as in -- a or -Name -- b. The exception is --
written as the argument of the target's own parameter, directly after it
(-Name --) or attached to it (-Name:--): the engine passes -- to the completer,
and so does Measure-Completer. After another parameter (-Other --) it fails.
With no element under the cursor, the line is measured with the empty word,
after -- too (-Name -- ). Lines the engine does not complete that are measured
anyway: a line with a binding error, such as -Name a -Name b; a cursor in
another parameter's argument or parameter part, such as -Other x or -Flag: for
the -Name target; the empty word after a -- that is not the target parameter's
argument; a quoted item of an array, such as a,"b", for which the engine
completes file names instead; and, for a native target, a word after -- that
is written as a parameter, a dash and a name (probetool -- -x), and a word that
names a static member, such as [int]::MaxValue, where the engine completes the
member instead. Around a parse error at the cursor, such as a comma with
nothing before it or a parenthesis left open, a line the engine does not
complete can be measured, and one it completes can be refused. The three dash
rules look at the tokens around the cursor, not at how the engine binds the
whole line, so on a longer line the engine can call the completer where they
refuse it: for -- or a lone dash written as a string that it binds to a
positional parameter, such as -Other a -- or -Flag -- for the -Name target and
-Name "-" for the -Other target; for an element after a -- attached to another
parameter (-Other:-- -Name a); and for an element two or more places after --
(-- a b, -- -Name a). A parameter completer gets the fake bound parameters
whose arguments evaluate without running code; the engine also evaluates
variables and arithmetic, which are left out. A line the static binder cannot
bind, such as one with two parameters given no argument or one positional
argument given twice, gives an empty table, where the engine passes what it
bound.

The completer runs with $ErrorActionPreference 'Continue' whatever the caller's
preference, so a non-terminating error is counted on the record rather than
stopping the call; under a global 'Stop' the engine would return no matches. A
terminating error ends the call and its message is the record's Error. Neither
reaches the caller's error stream or -ErrorVariable, but the errors the
completer raises, and those raised while an item's text is taken, are added to
$Error and left there; a completer ended by throw, or by an error a Stop
preference made terminating, adds two entries, where TabExpansion2 adds one.
-Verbose writes each non-terminating error as '<RuntimeKey>' wrote an error:
<message>, and one Measured line per target. Host, warning, information, and
verbose output from the completer reach their streams, as at the prompt.
-ErrorAction applies to the command's own errors only.

ResultCount is the number of items the completer wrote that PowerShell 7.7 turns
into matches, an item that is itself a collection counting once. DiscardedCount
is the number of items PowerShell 7.7 discards: $null; when the completer writes
a single item, an item whose base object is '', whatever its text; an item that
is not a CompletionResult and whose text is empty, such as '' or an empty array;
and an item whose text cannot be taken because its ToString() throws, on which
every engine fails the completion, so it is never a match. Both counts are the
same on every engine. A DiscardedCount above 0 means the completer writes items
PowerShell 7.7 ignores and PowerShell 7.4 to 7.6 fail on, a $null or an empty
item, or an item whose ToString() throws, which every engine fails on; an engine
that fails on an item offers nothing from that completer when Tab is pressed.
The one exception is a single item whose base object is '' but whose text is not
empty, which PowerShell 7.4 to 7.6 complete with its text; the counts follow
7.7. When every item is discarded, PowerShell 7.7 falls back as it does for a
completer that writes nothing, for example to file names, unless the completer
writes a single $null or a single item whose base object is '', which 7.7 takes
as completed with no results. A completer that ends in a terminating error has
both counts 0, and one that is not called has both $null. The matches are not on
the record; Test-CompleterRegistration -TargetOnly shows them.
ElapsedMilliseconds times the call alone with a high-resolution timer. Each
target is called once, so the first call of a completer includes the compilation
the first tab press pays. A completer that blocks, for example on Read-Host,
blocks the command as it blocks the prompt.

The state is read just before each target is measured, as Get-Completer
reports it, and is the record's State:

- Active and Discovered: the completer is called.
- Conflicted: a Stale or Failed record whose runtime entry was replaced
  outside the module. The live entry is called, as the prompt runs it.
- Stale with nothing in the runtime: nothing is called, and Error says there
  is no completer to call.
- Failed with nothing in the runtime: nothing is loaded or called, and Error
  is the record's LoadError, which stays unchanged.
- Pending: the script is loaded, as the first tab press would load it, and
  LoadMilliseconds times the load alone. The target and every Pending sibling
  of the same script become Active, and the target is then called. When the
  load fails, the target becomes Failed, nothing is called, and Error is the
  new LoadError. When a trusted script registered or removed its own target
  while it loaded, nothing is called and Error says the load did not activate
  the target. A sibling measured later in the same call is Active by then.

PowerShell's native fallback completer, which Get-Completer lists as a
Discovered native record on 7.6 and later, is not measured. A target that
cannot be measured, one with no registration included, is written as a
non-terminating CompleterMeasureFailed error, Failed to measure the completer
'<RuntimeKey>'. <reason>, and the command goes on with the next target.
Measuring is not a change, so the command has no -WhatIf, but measuring a
Pending target loads it. The command writes neither the runtime completer
dictionaries nor the managed table itself, and it never touches PSReadLine.

.PARAMETER InputObject
Supplies one or more objects that describe the targets to measure, such as
records returned by Get-Completer. Every piped object binds here. Input objects
expose CommandName with IsNative/Native or ParameterName, or a Key,
RegistrationKey, or RuntimeKey together with IsNative/Native. Each object is
resolved on its own, so an object that cannot be resolved is reported and the
rest are still measured.

.PARAMETER CommandName
Specifies one or more command names. Alone, each name selects every
registration Get-Completer returns for the command, ignoring case; with -Native
or -ParameterName it names those targets.

.PARAMETER ParameterName
Specifies one or more parameter names for command-parameter targets.

.PARAMETER Native
Targets native completer registrations instead of command parameter completers.

.PARAMETER InputText
The command line to measure, as typed. One line applies to every target. The
default is '<CommandName> ' for a native target and
'<CommandName> -<ParameterName> ' for a parameter target.

.PARAMETER CursorPosition
The zero-based cursor position within InputText. The default is the end of the
line. It needs -InputText.

.OUTPUTS
CompleterActions.CompleterMeasurement
Returns one CompleterActions.CompleterMeasurement record per measured target,
with the State before the call, the line, cursor, and word used, the load and
call times in milliseconds, the number of results and of discarded items, the
number of errors written, and the terminating, load, or not-called error.

.EXAMPLE
PS> Measure-Completer -CommandName git | Sort-Object ElapsedMilliseconds -Descending

Measures every completer registered for git and lists the slowest first.

.EXAMPLE
PS> Get-Completer -State Pending | Measure-Completer

Loads every lazy registration that has not loaded yet and reports how long
each load and first call took.

.EXAMPLE
PS> Measure-Completer -CommandName Invoke-Build -ParameterName Task -InputText 'Invoke-Build -Task bu -File ./x.build.ps1' -CursorPosition 21

Measures the Task completer for the word under the cursor, 'bu', rather than
the end of the line.
#>
function Measure-Completer
{
    [CmdletBinding(DefaultParameterSetName = 'Command')]
    [OutputType('CompleterActions.CompleterMeasurement')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'InputObject', ValueFromPipeline)]
        [ValidateNotNull()]
        [object[]] $InputObject,

        [Parameter(Mandatory, Position = 0, ParameterSetName = 'Command')]
        [Parameter(Mandatory, ParameterSetName = 'Native')]
        [Parameter(Mandatory, ParameterSetName = 'CommandParameter')]
        [ValidateNotNullOrEmpty()]
        [string[]] $CommandName,

        [Parameter(Mandatory, ParameterSetName = 'CommandParameter')]
        [ValidateNotNullOrEmpty()]
        [string[]] $ParameterName,

        [Parameter(Mandatory, ParameterSetName = 'Native')]
        [Alias('IsNative')]
        [switch] $Native,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string] $InputText,

        [Parameter()]
        [ValidateRange(0, [int]::MaxValue)]
        [int] $CursorPosition
    )

    begin
    {
        $measuredTargets = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $invocations = [System.Collections.Generic.Dictionary[string, psobject]]::new([System.StringComparer]::Ordinal)
        $hasInputText = $PSBoundParameters.ContainsKey('InputText')
        # The tokenizer takes any two of PowerShell's dash characters (hyphen-minus, en dash, em dash, horizontal
        # bar) for the '--' token.
        $dashDashPattern = '^[-{0}{1}{2}]{{2}}$' -f [char] 0x2013, [char] 0x2014, [char] 0x2015

        # A plain function, not an advanced one, so the error is written by
        # Measure-Completer itself: it names Measure-Completer and sets $? to false.
        function Write-CompleterMeasureError
        {
            param(
                [string] $Message,
                [System.Exception] $Exception,
                [object] $TargetObject
            )

            $PSCmdlet.WriteError(
                [System.Management.Automation.ErrorRecord]::new(
                    [System.InvalidOperationException]::new($Message, $Exception),
                    'CompleterMeasureFailed',
                    [System.Management.Automation.ErrorCategory]::InvalidOperation,
                    $TargetObject
                )
            )
        }

        try
        {
            if ($PSBoundParameters.ContainsKey('CursorPosition') -and -not $hasInputText)
            {
                throw '-CursorPosition needs -InputText, because the default line differs for each target.'
            }

            if ($hasInputText)
            {
                $lineCursorPosition = if ($PSBoundParameters.ContainsKey('CursorPosition')) { $CursorPosition } else { $InputText.Length }

                if ($lineCursorPosition -gt $InputText.Length)
                {
                    throw "CursorPosition $lineCursorPosition is past the end of InputText, which has $($InputText.Length) characters."
                }

                $invocations[$InputText] = ConvertTo-CompleterInvocation -InputText $InputText -CursorPosition $lineCursorPosition
            }
        }
        catch
        {
            # ThrowTerminatingError, unlike throw, is not silenced by -ErrorAction SilentlyContinue or Ignore, so a
            # refused line never lets process measure the end of the line instead.
            $exception = [System.InvalidOperationException]::new("Failed to measure the completer. $($_.Exception.Message)", $_.Exception)
            $PSCmdlet.ThrowTerminatingError([System.Management.Automation.ErrorRecord]::new($exception, 'CompleterMeasureFailed', [System.Management.Automation.ErrorCategory]::InvalidOperation, $null))
        }
    }

    process
    {
        $targets = [System.Collections.Generic.List[psobject]]::new()

        if ($PSCmdlet.ParameterSetName -eq 'InputObject')
        {
            foreach ($inputItem in $InputObject)
            {
                try
                {
                    $targets.Add((Resolve-CompleterInputObject -InputObject $inputItem).Target)
                }
                catch
                {
                    Write-CompleterMeasureError -Message "Failed to measure the completer. $($_.Exception.Message)" -Exception $_.Exception -TargetObject $inputItem
                }
            }
        }
        elseif ($PSCmdlet.ParameterSetName -eq 'Command')
        {
            $registrations = @(Get-Completer -Verbose:$false)

            foreach ($commandNameItem in $CommandName)
            {
                $selected = @($registrations | Where-Object { [string]::Equals($_.CommandName, $commandNameItem, [System.StringComparison]::OrdinalIgnoreCase) })

                if ($selected.Count -eq 0)
                {
                    Write-CompleterMeasureError -Message "Failed to measure the completer. No completer registration was found for the command '$commandNameItem'." -TargetObject $commandNameItem
                }

                foreach ($registration in $selected)
                {
                    $targets.Add($registration)
                }
            }
        }
        else
        {
            $targetParameters = @{ CommandName = $CommandName }

            if ($PSCmdlet.ParameterSetName -eq 'Native')
            {
                $targetParameters['Native'] = $true
            }
            else
            {
                $targetParameters['ParameterName'] = $ParameterName
            }

            try
            {
                foreach ($target in @(Resolve-CompleterTargetList @targetParameters))
                {
                    $targets.Add($target)
                }
            }
            catch
            {
                Write-CompleterMeasureError -Message "Failed to measure the completer. $($_.Exception.Message)" -Exception $_.Exception
            }
        }

        foreach ($target in $targets)
        {
            if (-not $measuredTargets.Add((Get-CompleterTargetIdentity -Target $target)))
            {
                continue
            }

            # Every target that cannot be measured sets a reason instead of
            # throwing, so -ErrorVariable collects exactly one error per target.
            $reason = $null
            $failure = $null
            $measurement = $null
            $verboseParts = $null

            try
            {
                $registrationState = Resolve-CompleterRegistrationState -Target $target
                $managedRegistration = $registrationState.ManagedRegistration
                $runtimeRegistration = $registrationState.RuntimeRegistration
                $state = $registrationState.ManagedState
                $registration = $managedRegistration

                # A live entry the managed record does not own is what the prompt runs.
                if ($null -ne $runtimeRegistration -and $state -in 'None', 'Stale', 'Failed')
                {
                    $state = if ($state -eq 'None') { 'Discovered' } else { 'Conflicted' }
                    $registration = $runtimeRegistration
                }

                if ($null -eq $registration)
                {
                    $reason = 'No completer registration was found for the requested target.'
                }
                elseif ($registration.IsNative -and [string]::Equals($registration.RuntimeKey, '___ps::<native_fallback_key>@@___', [System.StringComparison]::Ordinal))
                {
                    $reason = "The target is PowerShell's native fallback completer, which Measure-Completer does not measure."
                }
                else
                {
                    $line = if ($hasInputText) { $InputText } elseif ($registration.IsNative) { "$($registration.CommandName) " } else { "$($registration.CommandName) -$($registration.ParameterName) " }

                    if (-not $invocations.ContainsKey($line))
                    {
                        $invocations[$line] = ConvertTo-CompleterInvocation -InputText $line -CursorPosition $line.Length
                    }

                    $invocation = $invocations[$line]
                    $commandValue = $invocation.CommandElementValue
                    $runNames = if ($registration.IsNative)
                    {
                        $commandValue, [System.IO.Path]::GetFileName($commandValue), [System.IO.Path]::GetFileNameWithoutExtension($commandValue)
                    }
                    elseif ($commandValue -ne '')
                    {
                        $commandValue, (Get-Alias -Name ([System.Management.Automation.WildcardPattern]::Escape($commandValue)) -Scope Global -ErrorAction Ignore).ResolvedCommandName
                    }

                    $element = $invocation.Element
                    $commandElements = $invocation.CommandAst.CommandElements

                    # Names compare as the runtime compares its keys, ordinally ignoring case.
                    if (-not [System.Collections.Generic.HashSet[string]]::new([string[]] @($runNames), [System.StringComparer]::OrdinalIgnoreCase).Contains($registration.CommandName))
                    {
                        $reason = "The input text runs '$commandValue', not '$($registration.CommandName)'."
                    }
                    elseif (-not $registration.IsNative -and $null -ne $element)
                    {
                        # A lone dash that is an element of the command itself is completed as a parameter name, as a parameter
                        # token is. '--' names no parameter, so the engine binds it as the argument of a parameter given none
                        # just before it, and passes it to that parameter's completer.
                        $isParameterName = $element -is [System.Management.Automation.Language.CommandParameterAst] -or
                            ($element -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $element.StringConstantType -eq 'BareWord' -and [string]::Equals($element.Extent.Text, '-', [System.StringComparison]::Ordinal) -and $element.Parent -is [System.Management.Automation.Language.CommandAst])

                        if ($isParameterName -and $element.Extent.Text -match $dashDashPattern)
                        {
                            $previous = $commandElements[$commandElements.IndexOf($element) - 1]

                            if ($previous -is [System.Management.Automation.Language.CommandParameterAst] -and $null -eq $previous.Argument)
                            {
                                # The engine's binder resolves the parameter to the one whose name or alias it is, ignoring
                                # case, or else to the one whose name or alias it begins, a parameter of the command preferred
                                # over a common one; anything else it leaves unbound. Resolved here without an exception, which
                                # would reach $Error and the caller's -ErrorVariable.
                                $previousName = $previous.ParameterName
                                $command = Get-Command -Name ([System.Management.Automation.WildcardPattern]::Escape($registration.CommandName)) -ErrorAction Ignore | Select-Object -First 1
                                # An application has no parameter metadata, so it has no parameter to resolve.
                                $parameters = if ($null -ne $command -and $null -ne $command.Parameters) { @($command.Parameters.Values) } else { @() }
                                $resolved = @($parameters | Where-Object { @($_.Name; $_.Aliases).Where({ [string]::Equals($_, $previousName, [System.StringComparison]::OrdinalIgnoreCase) }).Count -gt 0 })

                                if ($resolved.Count -eq 0)
                                {
                                    $resolved = @($parameters | Where-Object { @($_.Name; $_.Aliases).Where({ $_.StartsWith($previousName, [System.StringComparison]::InvariantCultureIgnoreCase) }).Count -gt 0 })

                                    if ($resolved.Count -gt 1)
                                    {
                                        $resolved = @($resolved | Where-Object { -not ([System.Management.Automation.Cmdlet]::CommonParameters.Contains($_.Name) -or [System.Management.Automation.Cmdlet]::OptionalCommonParameters.Contains($_.Name)) })
                                    }
                                }

                                $isParameterName = -not ($resolved.Count -eq 1 -and [string]::Equals($resolved[0].Name, $registration.ParameterName, [System.StringComparison]::OrdinalIgnoreCase))
                            }
                        }

                        if ($isParameterName)
                        {
                            $reason = "The cursor at position $($invocation.CursorPosition) is on a parameter name, where PowerShell calls no argument completer."
                        }
                        # '--' ends the parameters, and the engine calls no completer for the element after it ('-- a', '-Name -- b').
                        elseif (@($commandElements | Where-Object { $_ -is [System.Management.Automation.Language.CommandParameterAst] -and $_.Extent.Text -match $dashDashPattern -and $_.Extent.EndOffset -le $element.Extent.StartOffset }).Count -gt 0)
                        {
                            $reason = "The cursor at position $($invocation.CursorPosition) is after '--', where PowerShell calls no argument completer."
                        }
                        # The engine takes a string whose value is a dash, spaces around it aside, for a parameter name being typed,
                        # except a bare item of an array, which it passes as the word. A quoted item of an array it never passes.
                        # It compares ordinally, so a dash beside a character a culture ignores, such as U+00AD, is a word.
                        elseif ($element -is [System.Management.Automation.Language.StringConstantExpressionAst] -and [string]::Equals($element.Value.Trim(), '-', [System.StringComparison]::Ordinal) -and
                            -not ($element.Parent -is [System.Management.Automation.Language.ArrayLiteralAst] -and $element.StringConstantType -eq 'BareWord'))
                        {
                            $reason = "The cursor at position $($invocation.CursorPosition) is on '$($element.Extent.Text)', a lone dash, where PowerShell calls no argument completer."
                        }
                    }

                    if ($null -eq $reason)
                    {
                        $loadMilliseconds = $null
                        $scriptBlock = $null
                        $call = $null
                        $errorText = ''

                        switch ($state)
                        {
                            'Stale'
                            {
                                $errorText = 'The managed registration is stale and nothing is registered in the runtime, so there is no completer to call.'
                            }

                            'Failed'
                            {
                                $errorText = $managedRegistration.LoadError
                            }

                            'Pending'
                            {
                                $loadStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
                                $null = Invoke-CompleterLazyStub -Key $managedRegistration.RuntimeKey -Native:$managedRegistration.IsNative -LoadOnly
                                $loadStopwatch.Stop()
                                $loadMilliseconds = $loadStopwatch.Elapsed.TotalMilliseconds
                                $loadedState = Resolve-CompleterRegistrationState -Target $target

                                if ($loadedState.ManagedState -eq 'Active' -and [string]::Equals($loadedState.ManagedRegistration.ScriptPath, $managedRegistration.ScriptPath, [System.StringComparison]::Ordinal))
                                {
                                    $scriptBlock = $loadedState.RuntimeRegistration.ScriptBlock
                                }
                                elseif ($loadedState.ManagedState -eq 'Failed')
                                {
                                    $errorText = $loadedState.ManagedRegistration.LoadError
                                }
                                else
                                {
                                    $loadedStateName = if ($loadedState.ManagedState -ne 'None') { $loadedState.ManagedState } elseif ($null -ne $loadedState.RuntimeRegistration) { 'Discovered' } else { 'unregistered' }
                                    $errorText = "The load did not activate the target; it is now $loadedStateName."
                                }
                            }

                            default
                            {
                                $scriptBlock = $runtimeRegistration.ScriptBlock
                            }
                        }

                        $resultCount = 0
                        $discardedCount = 0

                        if ($null -ne $scriptBlock)
                        {
                            $argumentList = if ($registration.IsNative)
                            {
                                @($invocation.WordToComplete, $invocation.CommandAst, $invocation.CursorPosition)
                            }
                            else
                            {
                                # Each call gets its own table, as the engine builds one per completer.
                                @($registration.CommandName, $registration.ParameterName, $invocation.WordToComplete, $invocation.CommandAst, (Get-CompleterFakeBoundParameter -CommandAst $invocation.CommandAst))
                            }

                            $call = Invoke-CompleterMeasuredCall -ScriptBlock $scriptBlock -ArgumentList $argumentList
                            $errorText = $call.TerminatingError

                            foreach ($errorRecord in $call.Errors)
                            {
                                Write-Verbose -Message "'$($registration.RuntimeKey)' wrote an error: $errorRecord"
                            }

                            # PowerShell 7.7 discards $null, a lone item whose base object is '' whatever its text, and an item
                            # that is not a CompletionResult and whose PSObject.ToString() is empty; it makes one match of every
                            # other item, a collection included. An item whose text cannot be taken is never a match, as every
                            # engine fails the completion on it, so it is discarded too. The loop is the first of two commands in
                            # a pipeline, as Invoke-CompleterMeasuredCall runs the call, so the error of such an item, caught here,
                            # is not added to the caller's -ErrorVariable.
                            . {
                                $isLoneItem = $call.Output.Count -eq 1

                                foreach ($item in $call.Output)
                                {
                                    $isDiscarded = $null -eq $item -or ($isLoneItem -and [object]::Equals($item.psobject.BaseObject, ''))

                                    if (-not $isDiscarded -and $item -isnot [System.Management.Automation.CompletionResult])
                                    {
                                        try
                                        {
                                            $isDiscarded = [string]::IsNullOrEmpty($item.psobject.ToString())
                                        }
                                        catch
                                        {
                                            $isDiscarded = $true
                                        }
                                    }

                                    if ($isDiscarded)
                                    {
                                        $discardedCount++
                                    }
                                    else
                                    {
                                        $resultCount++
                                    }
                                }
                            } | Out-Null
                        }

                        $measurement = [CompleterActions.CompleterMeasurement] @{
                            Key                 = $registration.Key
                            RuntimeKey          = $registration.RuntimeKey
                            CommandName         = $registration.CommandName
                            ParameterName       = if ($registration.IsNative) { '' } else { $registration.ParameterName }
                            IsNative            = [bool] $registration.IsNative
                            CompleterType       = $registration.CompleterType
                            State               = $state
                            InputText           = $invocation.InputText
                            CursorPosition      = $invocation.CursorPosition
                            WordToComplete      = $invocation.WordToComplete
                            LoadMilliseconds    = $loadMilliseconds
                            ElapsedMilliseconds = if ($null -ne $call) { $call.ElapsedMilliseconds } else { $null }
                            ResultCount         = if ($null -ne $call) { $resultCount } else { $null }
                            DiscardedCount      = if ($null -ne $call) { $discardedCount } else { $null }
                            ErrorCount          = if ($null -ne $call) { $call.Errors.Count } else { 0 }
                            Error               = $errorText
                        }
                        $verboseParts = @(
                            $state
                            if ($null -ne $loadMilliseconds) { 'load {0:0.00} ms' -f $loadMilliseconds }
                            if ($null -ne $call) { 'call {0:0.00} ms' -f $call.ElapsedMilliseconds; "$resultCount results" }
                        )
                    }
                }
            }
            catch
            {
                $failure = $_.Exception
                $reason = $_.Exception.Message
            }

            if ($null -ne $reason)
            {
                Write-CompleterMeasureError -Message "Failed to measure the completer '$($target.RuntimeKey)'. $reason" -Exception $failure -TargetObject $target.RuntimeKey
                continue
            }

            Write-Verbose -Message "Measured '$($measurement.RuntimeKey)': $($verboseParts -join ', ')."
            $PSCmdlet.WriteObject($measurement)
        }
    }
}
