#!/usr/bin/env pwsh
# Makes the package from artifacts/package: pack.ps1 [-Tag v11.0.101] [-Version <another version, to try it>]
param([string]$Tag, [string]$Version)

. "$PSScriptRoot/files.ps1"
$project = "$PSScriptRoot/LeXtudio.PortableSdk.csproj"
$dotnet = $env:DOTNET ? $env:DOTNET : 'dotnet'
if (-not $Version) { $Version = ([xml][IO.File]::ReadAllText($project)).SelectSingleNode('//Version').InnerText }
if ($Tag -and $Tag -cne "v$Version") { throw "The tag $Tag is not that of version $Version." }
$manifest = [IO.File]::ReadAllText("$PSScriptRoot/artifacts/package/manifest.json") | ConvertFrom-Json
if ($Version -cnotmatch "^$([regex]::Escape($manifest.sdk))(\.\d+)?(-.+)?`$") { throw "Version $Version is not one of the SDK $($manifest.sdk)." }
if (-not $manifest.sha512 -and -not $Version.Contains('-')) { throw 'A package from an installed SDK is only for a trial: give it a version like 11.0.101-trial.1.' }

$output = "$PSScriptRoot/artifacts/packages"
if ([IO.Directory]::Exists($output)) { [IO.Directory]::Delete($output, $true) }
& $dotnet pack $project -c Release -o $output --nologo -v:q "-p:Version=$Version"
if ($LASTEXITCODE -ne 0) { throw 'Not packed.' }

$limit = 250MB  # nuget.org's
$size = [IO.FileInfo]::new("$output/LeXtudio.PortableSdk.$Version.nupkg").Length
if ($size -gt $limit) { throw "The package has $size bytes, more than nuget.org takes." }
"$output/LeXtudio.PortableSdk.$Version.nupkg: $([Math]::Round($size / 1MB, 1)) MB"
