# A fake generator, run as & '<pwsh>' -NoProfile -File '<this file>' '<settings.json>' <arguments>.
# The settings file may name Marker (where to write the marker), Output and Error (files whose bytes
# go to standard output and standard error), HoldIdPath (start a child that keeps standard output
# open and write its process id there), SleepSeconds, and ExitCode. The marker records the arguments
# after the settings path, the working directory, NO_COLOR, and what standard input held.
$settings = Get-Content -LiteralPath $args[0] -Raw | ConvertFrom-Json

if ($settings.Marker)
{
    [ordered] @{
        Arguments        = @($args | Select-Object -Skip 1)
        WorkingDirectory = (Get-Location).ProviderPath
        NoColor          = $env:NO_COLOR
        StandardInput    = [Console]::In.ReadToEnd()
    } | ConvertTo-Json | Set-Content -LiteralPath $settings.Marker -Encoding utf8
}

if ($settings.Output)
{
    $bytes = [System.IO.File]::ReadAllBytes($settings.Output)
    $stdout = [Console]::OpenStandardOutput()
    $stdout.Write($bytes, 0, $bytes.Length)
    $stdout.Flush()
}

if ($settings.Error)
{
    $bytes = [System.IO.File]::ReadAllBytes($settings.Error)
    $stderr = [Console]::OpenStandardError()
    $stderr.Write($bytes, 0, $bytes.Length)
    $stderr.Flush()
}

if ($settings.HoldIdPath)
{
    $child = if ($IsWindows)
    {
        Start-Process -FilePath 'ping.exe' -ArgumentList '-n', '15', '127.0.0.1' -NoNewWindow -PassThru
    }
    else
    {
        Start-Process -FilePath 'sleep' -ArgumentList '15' -NoNewWindow -PassThru
    }

    Set-Content -LiteralPath $settings.HoldIdPath -Value $child.Id
}

if ($settings.SleepSeconds)
{
    Start-Sleep -Seconds $settings.SleepSeconds
}

exit ([int] $settings.ExitCode)
