<#
.SYNOPSIS
Executes a completer script, or the text a generator printed, in a controlled capture module.

.DESCRIPTION
Creates a temporary dynamic module that shadows Register-ArgumentCompleter so the
target script can run without mutating the live runtime completer tables. The
recorder declares the cmdlet's three forms: -CommandName with or without
-Native records a native registration per name, -ParameterName records parameter
registrations, or an every-command one without -CommandName, and -ScriptBlock
alone or with -NativeFallback records a native fallback. Each captured script
block is the script's own block rebound to the capture module, so helper
functions and script state remain available later and the block keeps its
source file: $PSScriptRoot and $PSCommandPath inside the completer name the
script's directory and path, as they do when the script is dot-sourced. Nothing
the script defines is imported out of the capture module: New-Module would
otherwise import its functions and exported aliases into this module, where a
helper could replace a private command or the Register-ArgumentCompleter cmdlet.

A script file is refused when it registers an every-command parameter completer
or a native fallback completer, which the module does not manage.

Generator text runs as one script block with $ErrorActionPreference Stop, which the
text cannot change, so any error fails the capture. A break or continue at its
top level ends the text, as exit does. While it runs,
Set-PSReadLineKeyHandler, Remove-PSReadLineKeyHandler, Set-PSReadLineOption,
Import-Module, and Set-Alias or New-Alias with -Scope Global do nothing, and each
one called gives one warning. Afterwards the Stop preference, the recorder, those
commands, and the capture's own variables are removed from the module, so what
remains is what the text defined, a function it defined under one of those names
included. When the capture fails, because the text failed or registered no
completer, or a labeled break or continue leaves it, the process environment
variables the text set or removed are put back as they were before it ran.

.PARAMETER LiteralPath
The literal path to the completer script file.

.PARAMETER Script
The script's command information. It is dot-sourced as it is, so the contents it
has already read are what runs, under the same execution policy and #requires
checks as dot-sourcing LiteralPath; the file is not read again.

.PARAMETER Text
The PowerShell text a generator printed.

.PARAMETER Generator
The generator string, as the warnings name it.

.OUTPUTS
CompleterActions.CompleterScriptImportSession
#>
function Import-CompleterScriptDefinition
{
    [CmdletBinding(DefaultParameterSetName = 'Script')]
    [OutputType([pscustomobject])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'The capture module''s stand-ins for the PSReadLine and alias commands change nothing themselves, and the alias proxy passes -WhatIf and -Confirm on to the cmdlet it calls.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'The alias proxy passes -WhatIf and -Confirm on to the cmdlet it calls, which asks.')]
    param(
        [Parameter(Mandatory, ParameterSetName = 'Script')]
        [ValidateNotNullOrEmpty()]
        [string] $LiteralPath,

        [Parameter(Mandatory, ParameterSetName = 'Script')]
        [ValidateNotNull()]
        [System.Management.Automation.ExternalScriptInfo] $Script,

        [Parameter(Mandatory, ParameterSetName = 'Text')]
        [ValidateNotNullOrEmpty()]
        [string] $Text,

        [Parameter(Mandatory, ParameterSetName = 'Text')]
        [ValidateNotNullOrEmpty()]
        [string] $Generator
    )

    $neutralizedCommands = [System.Collections.Generic.List[string]]::new()

    # The script or text is dot-sourced into this module's scope, so the variables the
    # module keeps there carry the reserved __CompleterActions prefix and cannot shadow
    # the script's own state. Generator text and the list of neutralised commands follow
    # the script information, which is null for them, in $args.
    $newModuleParameters = @{
        Name         = 'CompleterActions.ScriptImport.{0}' -f ([guid]::NewGuid().ToString('N'))
        Function     = @()
        ArgumentList = if ($Script) { $Script } else { $null, $Text, $neutralizedCommands }
        ScriptBlock  = {
            param(
                [System.Management.Automation.ExternalScriptInfo] $__CompleterActionsScriptInfo
            )

            $script:__CompleterActionsCapturedDefinitions = [System.Collections.Generic.List[object]]::new()

            function Register-ArgumentCompleter
            {
                [CmdletBinding()]
                param(
                    [Parameter(Mandatory, ParameterSetName = 'NativeCommandSet')]
                    [Parameter(ParameterSetName = 'PowerShellSet')]
                    [ValidateNotNullOrEmpty()]
                    [string[]] $CommandName = @(),

                    [Parameter(Mandatory, ParameterSetName = 'PowerShellSet')]
                    [ValidateNotNullOrEmpty()]
                    [string[]] $ParameterName = @(),

                    [Parameter(ParameterSetName = 'NativeCommandSet')]
                    [switch] $Native,

                    [Parameter(ParameterSetName = 'NativeFallbackSet')]
                    [switch] $NativeFallback,

                    [Parameter(Mandatory)]
                    [ValidateNotNull()]
                    [scriptblock] $ScriptBlock
                )

                process
                {
                    # The engine stores -CommandName without -Native as native, so this
                    # form records native registrations whether or not -Native is given.
                    $kind = switch ($PSCmdlet.ParameterSetName)
                    {
                        'NativeCommandSet' { 'Native' }
                        'PowerShellSet' { if ($PSBoundParameters.ContainsKey('CommandName')) { 'Parameter' } else { 'EveryCommandParameter' } }
                        default { 'NativeFallback' }
                    }

                    # Rebinding the original block to this module keeps its source file, so
                    # $PSScriptRoot and $PSCommandPath inside the completer still name the
                    # script; rebuilding it from text would drop that association.
                    $capturedScriptBlock = $ExecutionContext.SessionState.Module.NewBoundScriptBlock($ScriptBlock)

                    $script:__CompleterActionsCapturedDefinitions.Add(
                        [pscustomobject] [ordered] @{
                            Kind          = $kind
                            CommandName   = $CommandName
                            ParameterName = $ParameterName
                            IsNative      = $kind -eq 'Native'
                            ScriptBlock   = $capturedScriptBlock
                        }
                    )
                }
            }

            if ($__CompleterActionsScriptInfo)
            {
                $null = @(. $__CompleterActionsScriptInfo)
                return
            }

            $__CompleterActionsText, $__CompleterActionsNeutralizedCommands = $args

            function Set-PSReadLineKeyHandler { $script:__CompleterActionsNeutralizedCommands.Add($MyInvocation.MyCommand.Name) }
            function Remove-PSReadLineKeyHandler { $script:__CompleterActionsNeutralizedCommands.Add($MyInvocation.MyCommand.Name) }
            function Set-PSReadLineOption { $script:__CompleterActionsNeutralizedCommands.Add($MyInvocation.MyCommand.Name) }
            function Import-Module { $script:__CompleterActionsNeutralizedCommands.Add($MyInvocation.MyCommand.Name) }

            function Set-Alias
            {
                [CmdletBinding(SupportsShouldProcess)]
                param(
                    [Parameter(Position = 0, ValueFromPipelineByPropertyName)]
                    [string] $Name,

                    [Parameter(Position = 1, ValueFromPipelineByPropertyName)]
                    [string] $Value,

                    [string] $Description,

                    [System.Management.Automation.ScopedItemOptions] $Option,

                    [switch] $PassThru,

                    [string] $Scope,

                    [switch] $Force
                )

                process
                {
                    if ($Scope -eq 'Global')
                    {
                        $script:__CompleterActionsNeutralizedCommands.Add($MyInvocation.MyCommand.Name)
                        return
                    }

                    # This proxy is a scope of its own, so the scope the caller named is one
                    # level further out from here. Script names the capture module from both.
                    if (-not $Scope -or $Scope -eq 'Local')
                    {
                        $PSBoundParameters['Scope'] = '1'
                    }
                    elseif ($Scope -eq 'Private')
                    {
                        $PSBoundParameters['Scope'] = '1'
                        $PSBoundParameters['Option'] = $Option -bor [System.Management.Automation.ScopedItemOptions]::Private
                    }
                    elseif ($Scope -match '^[0-9]+$')
                    {
                        $PSBoundParameters['Scope'] = [string] ([int] $Scope + 1)
                    }

                    # New-Alias is this same proxy; it calls the cmdlet it was called as.
                    & "Microsoft.PowerShell.Utility\$($MyInvocation.MyCommand.Name)" @PSBoundParameters
                }
            }

            ${function:New-Alias} = ${function:Set-Alias}

            # The clean-up removes a stand-in only while its name still holds the stand-in's
            # own block, so a function the text defines under the same name stays.
            $script:__CompleterActionsStandIns = Get-Item -LiteralPath 'Function:\Register-ArgumentCompleter', 'Function:\Set-PSReadLineKeyHandler', 'Function:\Remove-PSReadLineKeyHandler', 'Function:\Set-PSReadLineOption', 'Function:\Import-Module', 'Function:\Set-Alias', 'Function:\New-Alias' |
                Select-Object -Property Name, ScriptBlock

            # Read-only, so the text cannot turn the preference off and hide its errors.
            Set-Variable -Name 'ErrorActionPreference' -Value 'Stop' -Option ReadOnly

            # The one-pass loop keeps a break or continue at the text's top level inside the
            # capture, where it ends the text as exit does, instead of the caller's loop.
            do
            {
                $null = @(. ([scriptblock]::Create($__CompleterActionsText)))
            }
            while ($false)
        }
    }

    if ($PSCmdlet.ParameterSetName -eq 'Script')
    {
        try
        {
            $importModule = New-Module @newModuleParameters

            $capturedDefinitions = @(& $importModule {
                    @($script:__CompleterActionsCapturedDefinitions)
                })

            if ($capturedDefinitions.Count -eq 0)
            {
                throw 'The script executed successfully but did not register any completers at script scope.'
            }

            foreach ($definition in $capturedDefinitions)
            {
                switch ($definition.Kind)
                {
                    'EveryCommandParameter' { throw "The script registers a completer for the parameter '$($definition.ParameterName[0])' of every command, which CompleterActions does not manage. Name the command with -CommandName." }
                    'NativeFallback' { throw 'The script registers a native fallback completer, which CompleterActions does not manage.' }
                }
            }

            return [pscustomobject] [ordered] @{
                PSTypeName  = 'CompleterActions.CompleterScriptImportSession'
                Path        = $LiteralPath
                Module      = $importModule
                Definitions = $capturedDefinitions
            }
        }
        catch
        {
            throw "Failed to execute completer script '$LiteralPath' in the import scope. $($_.Exception.Message)"
        }
    }

    $environment = [System.Environment]::GetEnvironmentVariables()
    $succeeded = $false

    try
    {
        try
        {
            $importModule = New-Module @newModuleParameters -ErrorAction Stop
        }
        catch
        {
            # An error the Stop preference raised from a statement arrives wrapped; its
            # record holds the error the text met.
            $failure = if ($_.Exception -is [System.Management.Automation.ActionPreferenceStopException]) { $_.Exception.ErrorRecord.Exception } else { $_.Exception }
            throw "The script the generator printed failed: $($failure.Message)"
        }
        finally
        {
            foreach ($name in @($neutralizedCommands | Select-Object -Unique))
            {
                Write-Warning -Message "The script the generator '$Generator' printed called $name, which CompleterActions did not run: a generated script may not change PSReadLine, import modules, or define global aliases."
            }
        }

        $capturedDefinitions = @(& $importModule {
                @($script:__CompleterActionsCapturedDefinitions)
            })

        if ($capturedDefinitions.Count -eq 0)
        {
            throw 'The script the generator printed registered no completer.'
        }

        $succeeded = $true
    }
    finally
    {
        # A finally block, not a catch block, so the restore also runs when a labeled break
        # or continue in the text leaves the capture.
        if (-not $succeeded)
        {
            foreach ($name in @([System.Environment]::GetEnvironmentVariables().Keys))
            {
                if (-not $environment.Contains($name))
                {
                    # $null would reach .NET as an empty string, which leaves an empty variable.
                    [System.Environment]::SetEnvironmentVariable($name, [NullString]::Value)
                }
            }

            foreach ($entry in $environment.GetEnumerator())
            {
                if ([System.Environment]::GetEnvironmentVariable($entry.Key) -cne $entry.Value)
                {
                    [System.Environment]::SetEnvironmentVariable($entry.Key, $entry.Value)
                }
            }
        }
    }

    & $importModule {
        foreach ($standIn in $script:__CompleterActionsStandIns)
        {
            if ([object]::ReferenceEquals((Get-Item -LiteralPath "Function:\$($standIn.Name)" -ErrorAction Ignore).ScriptBlock, $standIn.ScriptBlock))
            {
                Remove-Item -LiteralPath "Function:\$($standIn.Name)"
            }
        }

        Remove-Variable -Name 'ErrorActionPreference', '__CompleterActionsScriptInfo', '__CompleterActionsCapturedDefinitions', '__CompleterActionsText', '__CompleterActionsNeutralizedCommands', '__CompleterActionsStandIns' -Scope Script -Force

        # The module's $args held the text and the neutralised names; it cannot be removed.
        Set-Variable -Name 'args' -Value @() -Scope Script
    }

    [pscustomobject] [ordered] @{
        PSTypeName  = 'CompleterActions.CompleterScriptImportSession'
        Module      = $importModule
        Definitions = $capturedDefinitions
        Neutralized = @($neutralizedCommands | Select-Object -Unique)
    }
}
