#!/usr/bin/env pwsh
# Moves sources.json to another version of the SDK, with the address and the hash that Microsoft publishes: update.ps1 11.0.102
param([Parameter(Mandatory)][string]$Version)

$ErrorActionPreference = 'Stop'
$channel = $Version.Split('.')[0..1] -join '.'
$releases = (Invoke-RestMethod "https://builds.dotnet.microsoft.com/dotnet/release-metadata/$channel/releases.json").releases
$sdk = $releases.sdks.Where({ $_.version -ceq $Version }, 'First')
if (-not $sdk) { throw "Microsoft lists no SDK $Version." }
# The one for Linux: some files of the Windows archive have another license.
$archive = $sdk[0].files.Where({ $_.name -ceq 'dotnet-sdk-linux-arm64.tar.gz' }, 'First')[0]
[ordered]@{ sdk = $Version; url = $archive.url; sha512 = $archive.hash } | ConvertTo-Json | Set-Content "$PSScriptRoot/sources.json"
"sources.json names the SDK $Version. The version of the package is in LeXtudio.PortableSdk.csproj."
