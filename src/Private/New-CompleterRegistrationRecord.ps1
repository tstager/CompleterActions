<#
.SYNOPSIS
Creates an internal completer registration record object.

.DESCRIPTION
Builds the CompleterRegistration instance stored in the managed registration table. The helper
copies the required target metadata, derives convenience properties such as
CompleterType and IsManaged, and captures both the script block and its text so
module internals can inspect the registered completer later.

.PARAMETER Target
The resolved completer target metadata object. It must expose the Key,
RuntimeKey, CommandName, ParameterName, IsNative, and TargetType properties.

.PARAMETER ScriptBlock
The script block that was or will be registered for the completer target.

.PARAMETER Source
Indicates whether the record originated from module-managed registration or from
runtime discovery.

.PARAMETER ImportModule
Preserves a reference to an imported helper module when a registration originated
from Import-CompleterScript.

.PARAMETER State
Describes how the record relates to the live runtime. 'Active' records describe
a managed registration whose value PowerShell is currently using. 'Discovered'
marks a runtime value that no managed record describes. 'Pending' marks a lazy
registration whose runtime value is still the stub that loads the script on
first use.
'Failed' marks a lazy registration whose script failed to load; its runtime
entry was removed and LoadError holds the reason. 'Stale' marks a managed
record whose stored script no longer matches the runtime because the target
was replaced or removed outside this module. 'Conflicted' marks a discovered
runtime value that shadows a stale managed record for the same target.

.PARAMETER ScriptPath
The completer script the registration came from: the file a lazy registration
loads on first use, or the source of an Import-CompleterScript record.

.PARAMETER Trusted
Indicates that the script is imported through the trusted tier, which
dot-sources it without validating it against the strict import grammar.

.PARAMETER LoadError
The error message from the failed lazy load of a 'Failed' record.

.PARAMETER Generator
The -FromGenerator string a registration was made from, as given. Omitted for
every registration that did not come from a generator, whose Generator stays
empty.

.OUTPUTS
CompleterActions.CompleterRegistration
Returns a CompleterRegistration instance suitable for internal storage.

.EXAMPLE
PS> $record = New-CompleterRegistrationRecord -Target $target -ScriptBlock $scriptBlock

Creates a managed registration record from previously resolved target metadata
before adding it to the in-memory registration table.
#>
function New-CompleterRegistrationRecord
{
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'This private helper only creates an in-memory registration object.')]
    [OutputType('CompleterActions.CompleterRegistration')]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [psobject] $Target,

        [Parameter(Mandatory)]
        [ValidateNotNull()]
        [scriptblock] $ScriptBlock,

        [Parameter()]
        [ValidateSet('Managed', 'Discovered')]
        [string] $Source = 'Managed',

        [Parameter()]
        [System.Management.Automation.PSModuleInfo] $ImportModule,

        [Parameter()]
        [CompleterActions.CompleterState] $State = 'Active',

        [Parameter()]
        [string] $ScriptPath,

        [Parameter()]
        [switch] $Trusted,

        [Parameter()]
        [string] $LoadError,

        [Parameter()]
        [string] $Generator
    )

    foreach ($requiredProperty in 'Key', 'RuntimeKey', 'CommandName', 'ParameterName', 'IsNative', 'TargetType')
    {
        if ($null -eq $Target.PSObject.Properties[$requiredProperty])
        {
            throw "Target is missing required property '$requiredProperty'."
        }
    }

    $registration = [CompleterActions.CompleterRegistration]::new()
    $registration.Key = [string] $Target.Key
    $registration.RegistrationKey = [string] $Target.Key
    $registration.RuntimeKey = [string] $Target.RuntimeKey
    $registration.CommandName = [string] $Target.CommandName
    $registration.ParameterName = if ($Target.IsNative) { $null } else { [string] $Target.ParameterName }
    $registration.IsNative = [bool] $Target.IsNative
    $registration.CompleterType = if ($Target.IsNative) { 'Native' } else { 'Parameter' }
    $registration.TargetType = [string] $Target.TargetType
    $registration.Source = $Source
    $registration.State = $State
    $registration.IsManaged = $Source -eq 'Managed'
    $registration.IsRuntimeRegistered = $State -notin 'Stale', 'Failed'
    $registration.ScriptPath = if ([string]::IsNullOrWhiteSpace($ScriptPath)) { $null } else { $ScriptPath }
    $registration.Trusted = [bool] $Trusted
    $registration.LoadError = if ([string]::IsNullOrWhiteSpace($LoadError)) { $null } else { $LoadError }
    $registration.ImportModule = $ImportModule
    $registration.ScriptBlock = $ScriptBlock
    $registration.ScriptText = $ScriptBlock.ToString()
    $registration.Generator = $Generator

    return $registration
}
