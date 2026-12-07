# Trusted lazy fixture for Measure-Completer whose load fails. It records the
# load and throws before it registers anything; its targets are named at
# registration. The test supplies $CompleterMeasureCalls.

$CompleterMeasureCalls.Add([pscustomobject] @{ Target = 'measurethrow-load' })

throw 'measure fixture load failure'
