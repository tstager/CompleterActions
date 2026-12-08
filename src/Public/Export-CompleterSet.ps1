<#
.SYNOPSIS
Writes a completer set file from registrations that came from scripts.

.DESCRIPTION
Groups registration records by the completer script they came from and writes
a completer set: a .psd1 data file that lists each script once with its trust
tier and the targets it registers. Import-CompleterSet reads the file back and
registers everything in it, so a profile that imports a completer repository
becomes one Import-CompleterSet call. Script paths that differ only by letter
case name one script on Windows and macOS and two scripts on Linux, where they
can name two files, so each gets an entry of its own there.

Records arrive through -InputObject or the pipeline, typically from
Get-Completer or Import-CompleterScript. When the command comes after a pipe
or is given -InputObject, it exports only the records that arrive that way,
even when none do. A Get-Completer filter that matches nothing selects nothing,
whether it is piped to the command or passed to -InputObject, and so do an
empty array and $null; the command then warns that no registrations were
selected, writes nothing, and leaves an existing file unchanged. Only a call
with no pipe before it and no -InputObject, such as the command on its own or
as the first command of a pipeline, exports every managed registration that
records a ScriptPath. The command cannot see a pipe in front of a function or
script block that calls it, so a wrapper must pass its input on, for example as
$input | Export-CompleterSet; otherwise the inner call has no pipe before it
and exports every managed registration. A registration made with
Register-Completer -FromGenerator has no script file, so that call leaves it
out with one warning each, which names the generator; a registration made from
a script block is left out without one.

Script paths are written relative to the set file when both share a root, so a
repository can carry its set file alongside its scripts; paths on another drive
stay absolute. The Trusted flag of each entry is taken from the records, and
records for the same script must agree on it. A record without a Trusted
property is strict.

A strict entry must list every target its script registers, because
Import-CompleterSet compares a strict entry's Targets with the targets derived
from the parsed script and rejects a mismatch. The command derives those
targets the same way before writing and refuses, naming the missing targets
and leaving the output untouched, when the records for a strict script cover
only some of them, as they do after Register-Completer -Lazy
-CommandName selected a subset. A strict entry's targets are written in the
order the script registers them, with the script's casing. Trusted entries are
written with the targets the records carry, in record order, so a subset of a
trusted script's targets exports and imports as given.

Every entry also records a Hash of its script: 'SHA256:' followed by the
SHA-256 of the script's text with CR LF and lone CR line endings normalised to
LF, so the same script hashes to the same value on a Windows and a Linux
checkout. The hash is a cache key for the entry's targets, not a signature, and
readers that do not know the key ignore it. A strict script is read once for
both its targets and its hash. When a trusted script cannot be read, its entry
is written without a Hash, a warning names the script, and the export still
succeeds.

A set file can be at most 128 KB (131072 bytes), roughly 400 entries of one
target each as this command writes them, with a Hash, fewer when their paths
are long or they list several targets, because Import-CompleterSet and
Test-CompleterSet refuse a larger file. The command measures the set it would
write, under -WhatIf too, and refuses a larger one with an error that names
its size and the limit, writing nothing, so an existing file is left
unchanged; export the registrations as several sets instead. The limit also
bounds the time a set takes to parse: a valid set at the limit parses in
milliseconds, and a malformed one, which the command never writes, can take
minutes to refuse, because the parser's time grows with the square of the
syntax errors and a file can hold about one per byte.

.PARAMETER Path
The path of the .psd1 file to write. The parent directory must exist.

.PARAMETER InputObject
Registration records to export. Each record must describe a target and expose
the script it came from through a ScriptPath or SourcePath property. Records
without a script path cannot be expressed in a set and are rejected. A record
registered with Register-Completer -FromGenerator is rejected with an error
that names its generator: save the generator's output to a file and register
that file to put the completer in a set. A script path that is not fully
qualified is resolved against the current PowerShell
location, as Push-Location sets it, and a path that resolves outside the file
system is rejected. A provider-qualified path, such as FileSystem::Native.ps1,
is rejected unless it is fully qualified. A null carries no record and is
skipped, so -InputObject $null, like the output of a Get-Completer filter that
matches nothing, selects nothing. Trusted, IsNative and Native take a Boolean
or switch value, a number, where zero is False, or the text 'True' or 'False'
in any letter case, with or without white space around it, as Export-Csv
writes a Boolean, so rows read back with Import-Csv export with the tier and
kind they were written with. A null value, or text that is empty or only white
space, counts as False. Any other text, a collection such as an array, even
one that holds a single value, and any other kind of object are rejected.
CommandName, or RuntimeKey, names the target exactly. Key and
RegistrationKey are folded to lowercase, so an object that has only one of
them names the target whose runtime key is that key, apart from letter case,
whether or not it is registered. Such an object is rejected while a
registered target of its kind has the key under a name that the lowercasing
merged into it, such as a name spelled with the Kelvin sign (U+212A) for a
key spelled with the letter k.

.PARAMETER PassThru
Returns the written file.

.OUTPUTS
System.IO.FileInfo
When -PassThru is used, returns the written set file.

.EXAMPLE
PS> Export-CompleterSet -Path ~\Completers\completers.psd1

Writes every managed registration that came from a script into a set file next
to the scripts.

.EXAMPLE
PS> Get-ChildItem ~\Completers -Recurse -Filter *_completer.ps1 | Import-CompleterScript | Export-CompleterSet -Path ~\Completers\completers.psd1

Builds a set from a completer repository without registering anything in the
current session.
#>
function Export-CompleterSet
{
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Low')]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string] $Path,

        [Parameter(ValueFromPipeline)]
        [object[]] $InputObject,

        [Parameter()]
        [switch] $PassThru
    )

    begin
    {
        # The output path follows the two rules of a script path in the records.
        # The engine hands the part after a provider qualifier to the provider
        # unchanged, so a relative one would be written under the PowerShell
        # location while every entry Path is computed against the process working
        # directory.
        $provider = $null
        $outputPath = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path, [ref] $provider, [ref] $null)

        if ($provider.ImplementingType -ne [Microsoft.PowerShell.Commands.FileSystemProvider])
        {
            throw "The output path '$Path' resolves to '$outputPath' on the $($provider.Name) provider, not to a file system path."
        }

        if ($PSCmdlet.SessionState.Path.IsProviderQualified($Path) -and
            -not [System.IO.Path]::IsPathFullyQualified($Path.Substring($Path.IndexOf('::') + 2)))
        {
            throw "The output path '$Path' is provider-qualified but not fully qualified, so PowerShell would resolve it against the process working directory rather than the PowerShell location. Drop the provider qualifier or give a fully qualified path."
        }

        if ([System.IO.Path]::GetExtension($outputPath) -ne '.psd1')
        {
            throw "Completer sets must be .psd1 files. Received '$outputPath'."
        }

        $outputDirectory = Split-Path -Path $outputPath -Parent

        if (-not (Test-Path -LiteralPath $outputDirectory -PathType Container))
        {
            throw "The directory '$outputDirectory' does not exist."
        }

        $records = [System.Collections.Generic.List[psobject]]::new()

        # A pipeline or -InputObject chooses the records to export even when it
        # delivers none, and ExpectingInput is already true here for a pipeline
        # that never sends a record. Only a call with neither falls back to every
        # managed registration.
        $inputRequested = $PSCmdlet.MyInvocation.ExpectingInput -or $PSBoundParameters.ContainsKey('InputObject')
    }

    process
    {
        # A null carries no record, so a Get-Completer filter that matches nothing
        # selects nothing whether it is piped or passed to -InputObject.
        foreach ($item in $InputObject)
        {
            if ($null -ne $item)
            {
                $records.Add($item)
            }
        }
    }

    end
    {
        try
        {
            if (-not $inputRequested)
            {
                $managedRecords = @(Get-Completer -State Active, Pending, Failed, Stale)

                foreach ($managedRecord in $managedRecords)
                {
                    if (-not [string]::IsNullOrEmpty($managedRecord.Generator))
                    {
                        Write-Warning -Message "The completer '$($managedRecord.RuntimeKey)' was registered from the generator '$($managedRecord.Generator)' and has no script file, so it is not in the set."
                    }
                }

                $records.AddRange([psobject[]] @($managedRecords | Where-Object { $_.PSObject.Properties['ScriptPath'] -and -not [string]::IsNullOrWhiteSpace([string] $_.ScriptPath) }))
            }
            elseif ($records.Count -eq 0)
            {
                Write-Warning -Message "No registrations were selected for export, so nothing was written to '$outputPath'."
                return
            }

            # Group by script path the way the file system compares paths, so two
            # scripts whose names differ only by case stay two entries on Linux.
            $pathComparer = if ($IsWindows -or $IsMacOS) { [System.StringComparer]::OrdinalIgnoreCase } else { [System.StringComparer]::Ordinal }
            $entriesByPath = [System.Collections.Specialized.OrderedDictionary]::new($pathComparer)

            foreach ($record in $records)
            {
                $scriptPath = $null

                foreach ($propertyName in 'ScriptPath', 'SourcePath')
                {
                    $property = $record.PSObject.Properties[$propertyName]

                    if ($null -ne $property -and -not [string]::IsNullOrWhiteSpace([string] $property.Value))
                    {
                        $declaredPath = [string] $property.Value

                        if ([System.IO.Path]::IsPathFullyQualified($declaredPath))
                        {
                            $scriptPath = [System.IO.Path]::GetFullPath($declaredPath)
                            break
                        }

                        # Any other path is relative to the caller's PowerShell
                        # location, which Push-Location moves without changing the
                        # process working directory that GetFullPath would use.
                        $provider = $null
                        $scriptPath = $PSCmdlet.SessionState.Path.GetUnresolvedProviderPathFromPSPath($declaredPath, [ref] $provider, [ref] $null)

                        if ($provider.ImplementingType -ne [Microsoft.PowerShell.Commands.FileSystemProvider])
                        {
                            throw "The script path '$declaredPath' resolves to '$scriptPath' on the $($provider.Name) provider, not to a file system path."
                        }

                        # The engine hands the part after a provider qualifier to the
                        # provider unchanged, so a relative one resolves against the
                        # process working directory instead of the PowerShell location.
                        if ($PSCmdlet.SessionState.Path.IsProviderQualified($declaredPath) -and
                            -not [System.IO.Path]::IsPathFullyQualified($declaredPath.Substring($declaredPath.IndexOf('::') + 2)))
                        {
                            throw "The script path '$declaredPath' is provider-qualified but not fully qualified, so PowerShell would resolve it against the process working directory rather than the PowerShell location. Drop the provider qualifier or give a fully qualified path."
                        }

                        break
                    }
                }

                if ($null -eq $scriptPath)
                {
                    $generatorProperty = $record.PSObject.Properties['Generator']

                    if ($null -ne $generatorProperty -and -not [string]::IsNullOrEmpty([string] $generatorProperty.Value))
                    {
                        throw "The completer '$($record.RuntimeKey)' was registered from the generator '$($generatorProperty.Value)'. A completer set holds script files; save the generator's output to a file and register that file to put it in a set."
                    }

                    throw 'InputObject must expose the script it came from through a ScriptPath or SourcePath property; registrations created from an in-memory script block cannot be exported to a set.'
                }

                $resolvedInput = $record | Resolve-CompleterInputObject
                $target = $resolvedInput.Target
                $trusted = $resolvedInput.Trusted

                if (-not $entriesByPath.Contains($scriptPath))
                {
                    $entriesByPath[$scriptPath] = [pscustomobject] [ordered] @{
                        Path    = $scriptPath
                        Trusted = $trusted
                        Hash    = $null
                        Targets = [ordered] @{}
                    }
                }

                $entry = $entriesByPath[$scriptPath]

                if ($entry.Trusted -ne $trusted)
                {
                    throw "The records for '$scriptPath' disagree on Trusted, so the entry's trust tier cannot be written."
                }

                $entry.Targets[(Get-CompleterTargetIdentity -Target $target)] = $target
            }

            if ($entriesByPath.Count -eq 0)
            {
                throw 'No registrations with a script path were found to export.'
            }

            # Import-CompleterSet holds a strict entry's Targets to the script's full
            # derived target list, so a strict group that covers only some of those
            # targets would write a set that cannot be imported. Check it here,
            # before anything is written, with the same derivation the import uses.
            foreach ($entry in $entriesByPath.Values)
            {
                if ($entry.Trusted)
                {
                    continue
                }

                # One read serves both the target check and the Hash, so an edit
                # between two reads cannot give a Hash that does not describe the
                # checked targets.
                $parseResult = Get-CompleterScriptParseResult -LiteralPath $entry.Path
                $derivedTargets = @(Get-CompleterScriptTarget -LiteralPath $entry.Path -ParseResult $parseResult)
                $derivedTargetsByIdentity = [ordered] @{}

                foreach ($derivedTarget in $derivedTargets)
                {
                    $derivedTargetsByIdentity[(Get-CompleterTargetIdentity -Target $derivedTarget)] = $derivedTarget
                }

                $missingTargets = @($derivedTargetsByIdentity.Keys | Where-Object { -not $entry.Targets.Contains($_) } | ForEach-Object { $derivedTargetsByIdentity[$_] })
                $unknownTargets = @($entry.Targets.Keys | Where-Object { -not $derivedTargetsByIdentity.Contains($_) })

                if ($missingTargets.Count -eq 0 -and $unknownTargets.Count -eq 0)
                {
                    # The targets match, so only order and casing can differ. Writing
                    # the derived targets puts them in script order and script casing,
                    # which is what the import fast path reproduces.
                    $entry.Targets = $derivedTargetsByIdentity
                    $entry.Hash = Get-CompleterScriptHash -Text $parseResult.Ast.Extent.Text
                    continue
                }

                $problem = "The strict entry for '$($entry.Path)' cannot be imported as a set entry because its targets do not match the script."

                if ($missingTargets.Count -gt 0)
                {
                    $problem += " Missing: $(@($missingTargets | ForEach-Object { "'$($_.Key)'" }) -join ', ')."
                }

                if ($unknownTargets.Count -gt 0)
                {
                    $problem += " Not registered by the script: $(@($unknownTargets | ForEach-Object { "'$($entry.Targets[$_].RuntimeKey)'" }) -join ', ')."
                }

                throw "$problem Export the registrations for every target the script registers, or register the script with -Trusted, whose entries take their targets as given. Nothing was written."
            }

            $lines = [System.Collections.Generic.List[string]]::new()
            $lines.Add('@{')
            $lines.Add('    Version = 1')
            $lines.Add('    Entries = @(')

            foreach ($entry in $entriesByPath.Values)
            {
                # A trusted script is never parsed here, and 2.0.0 exported a trusted
                # entry whose file is missing, so an unreadable trusted script is
                # written without a Hash rather than failing the export.
                if ($entry.Trusted)
                {
                    try
                    {
                        $entry.Hash = Get-CompleterScriptHash -LiteralPath $entry.Path
                    }
                    catch
                    {
                        Write-Warning -Message "The script '$($entry.Path)' could not be read, so its entry was written without a Hash. $($_.Exception.GetBaseException().Message)"
                    }
                }

                $relativePath = [System.IO.Path]::GetRelativePath($outputDirectory, $entry.Path)
                $writtenPath = if ([System.IO.Path]::IsPathRooted($relativePath)) { $entry.Path } else { $relativePath.Replace('\', '/') }

                $lines.Add('        @{')
                $lines.Add("            Path    = '$(ConvertTo-CompleterSingleQuotedText -Value $writtenPath)'")
                $lines.Add("            Trusted = `$$($entry.Trusted.ToString().ToLowerInvariant())")

                if ($null -ne $entry.Hash)
                {
                    $lines.Add("            Hash    = '$($entry.Hash)'")
                }

                $lines.Add('            Targets = @(')

                foreach ($target in $entry.Targets.Values)
                {
                    $commandName = ConvertTo-CompleterSingleQuotedText -Value ([string] $target.CommandName)

                    if ($target.IsNative)
                    {
                        $lines.Add("                @{ CommandName = '$commandName'; Native = `$true }")
                    }
                    else
                    {
                        $lines.Add("                @{ CommandName = '$commandName'; ParameterName = '$(ConvertTo-CompleterSingleQuotedText -Value ([string] $target.ParameterName))' }")
                    }
                }

                $lines.Add('            )')
                $lines.Add('        }')
            }

            $lines.Add('    )')
            $lines.Add('}')

            # Import-CompleterSetDefinition refuses a file over this size, so a set
            # that would be larger is refused here, before anything is written.
            # Set-Content writes every line followed by a newline, in UTF-8.
            $byteCount = [System.Text.Encoding]::UTF8.GetByteCount(($lines -join [Environment]::NewLine) + [Environment]::NewLine)

            if ($byteCount -gt $script:CompleterSetMaxFileBytes)
            {
                throw "The set would be $byteCount bytes, larger than the $script:CompleterSetMaxFileBytes-byte limit for completer set files, so Import-CompleterSet could not read it. Export the registrations as several sets. Nothing was written."
            }

            if (-not $PSCmdlet.ShouldProcess($outputPath, 'Export completer set'))
            {
                return
            }

            Set-Content -LiteralPath $outputPath -Value $lines -Encoding utf8

            if ($PassThru)
            {
                Get-Item -LiteralPath $outputPath
            }
        }
        catch
        {
            throw "Failed to export completer set. $($_.Exception.Message)"
        }
    }
}
