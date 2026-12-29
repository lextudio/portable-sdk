#!/usr/bin/env pwsh
# Makes artifacts/package/dotnet: the managed part of the .NET SDK that sources.json names, from Microsoft's archive.
#
#   build.ps1 [-Installed <dotnet folder>]
#
# -Installed takes an installed SDK of the same version in place of the archive, for a trial. pack.ps1 gives that no version for a release.
param([string]$Installed)

. "$PSScriptRoot/files.ps1"

# What a host without processes never uses: files and folders by name, and paths below the SDK's folder.
$skippedNames = 'net472', '*.resources.dll', '*.pdb', '*.so', '*.dylib', '*.a', '*.exe'
$skippedPaths = 'DotnetTools', 'Containers', 'TestHost*', 'Sdks/*WebAssembly*', 'SdkResolvers/*Workload*'

<# Whether a file is a program or library for one system. #>
function Test-Native([string]$file) {
    $stream = [IO.File]::OpenRead($file)
    try {
        $head = [byte[]]::new(4)
        if ($stream.ReadAtLeast($head, 4, $false) -lt 4) { return $false }
    }
    finally { $stream.Dispose() }
    $magic = [Convert]::ToHexString($head)
    if ($magic -cin '7F454C46', 'CFFAEDFE', 'CAFEBABE') { return $true }  # Linux; macOS, for one processor and for several
    if (-not $magic.StartsWith('4D5A', 'Ordinal')) { return $false }
    $assembly = Open-Assembly $file
    if (-not $assembly) { return $true }
    $assembly.Dispose()
    return $false
}

$removed = [Collections.Generic.List[string]]::new()

<# Copies what no rule leaves out. $below is the path of the folder in the SDK, and $root the path that the rules start from. #>
function Copy-Selection([string]$below, [string]$root, [string[]]$names, [string[]]$paths) {
    foreach ($entry in [IO.DirectoryInfo]::new("$source/$below").EnumerateFileSystemInfos()) {
        $path = "$below/$($entry.Name)"
        $isFolder = $entry -is [IO.DirectoryInfo]
        if ((Test-Pattern $entry.Name $names) -or (Test-Pattern $path.Substring($root.Length + 1) $paths) -or (-not $isFolder -and (Test-Native $entry.FullName))) {
            $removed.Add($isFolder ? "$path/" : $path)
        }
        elseif ($isFolder) { Copy-Selection $path $root $names $paths }
        else {
            [void][IO.Directory]::CreateDirectory("$target/$below")
            [void]$entry.CopyTo("$target/$path")
        }
    }
}

$sources = [IO.File]::ReadAllText("$PSScriptRoot/sources.json") | ConvertFrom-Json
$version = $sources.sdk
$artifacts = "$PSScriptRoot/artifacts"
if ($Installed) { $source = Get-FullPath $Installed }
else {
    $source = "$artifacts/dotnet"
    $archive = "$artifacts/$([IO.Path]::GetFileName($sources.url))"
    [void][IO.Directory]::CreateDirectory($artifacts)
    if (-not [IO.File]::Exists($archive)) { Invoke-WebRequest $sources.url -OutFile $archive }
    if ((Get-FileHash $archive -Algorithm SHA512).Hash -ne $sources.sha512) { throw "$archive has not the hash of sources.json." }
    if ([IO.Directory]::Exists($source)) { [IO.Directory]::Delete($source, $true) }
    [void][IO.Directory]::CreateDirectory($source)
    $stream = [IO.Compression.GZipStream]::new([IO.File]::OpenRead($archive), [IO.Compression.CompressionMode]::Decompress)
    try { [Formats.Tar.TarFile]::ExtractToDirectory($stream, $source, $false) } finally { $stream.Dispose() }
}

$sdk = "sdk/$version"
if (-not [IO.File]::Exists("$source/$sdk/dotnet.dll")) { throw "$source has no SDK $version." }
if ([IO.File]::ReadAllText("$source/$sdk/Microsoft.NETCoreSdk.BundledVersions.props") -cnotmatch '<BundledNETCoreAppPackageVersion>(.+?)<') { throw 'The SDK does not name its runtime.' }
$runtime = $Matches[1]

$package = "$artifacts/package"
$target = "$package/dotnet"
if ([IO.Directory]::Exists($package)) { [IO.Directory]::Delete($package, $true) }
Copy-Selection $sdk $sdk $skippedNames $skippedPaths
foreach ($references in "packs/Microsoft.NETCore.App.Ref/$runtime", "packs/Microsoft.AspNetCore.App.Ref/$runtime") {
    Copy-Selection $references $references $skippedNames 'ref/*.xml'  # the documentation, which is as large as the rest
}
$framework = "shared/Microsoft.AspNetCore.App/$runtime"
Copy-Selection $framework $framework $skippedNames @()
$templates = "templates/$runtime"
Copy-Selection $templates $templates @('*.winforms.*', '*.wpf.*', 'microsoft.mcpserver.*') @()
foreach ($file in 'LICENSE.txt', 'ThirdPartyNotices.txt') { [IO.File]::Copy("$source/$file", "$target/$file") }

# Everything else of the archive: the program dotnet, its runtimes and the tools for them.
$kept = @($sdk, $framework, $templates; "packs/Microsoft.NETCore.App.Ref/$runtime"; "packs/Microsoft.AspNetCore.App.Ref/$runtime"; 'LICENSE.txt'; 'ThirdPartyNotices.txt')
function Add-Rest([string]$below) {
    foreach ($entry in [IO.DirectoryInfo]::new("$source/$below").EnumerateFileSystemInfos()) {
        $path = "$below$($entry.Name)"
        if ($path -cin $kept) { continue }
        if ($kept.Where({ $_.StartsWith("$path/", 'Ordinal') }, 'First')) { Add-Rest "$path/" }
        else { $removed.Add($entry -is [IO.DirectoryInfo] ? "$path/" : $path) }
    }
}
Add-Rest ''

# Precompiled code is for one system, and a runtime for another refuses such a file.
$dotnet = $env:DOTNET ? $env:DOTNET : 'dotnet'
$said = & $dotnet run --project "$PSScriptRoot/IlOnly" -c Release -- $target
if ($LASTEXITCODE -ne 0) { throw 'The precompiled code was not taken out.' }
[string[]]$changed = $said.Where({ $_.StartsWith('changed ', 'Ordinal') }).ForEach({ $_.Substring('changed '.Length) })
[string[]]$native = $said.Where({ $_.StartsWith('kept ', 'Ordinal') }).ForEach({ $_.Substring('kept '.Length) })
$removed.Sort([StringComparer]::Ordinal)
[IO.File]::WriteAllLines("$package/removed-files.txt", $removed)
[IO.File]::WriteAllLines("$package/changed-files.txt", $changed)
[ordered]@{
    sdk = $version
    runtime = $runtime
    source = $Installed ? 'an installed SDK, for a trial' : $sources.url
    sha512 = $Installed ? '' : $sources.sha512
    changes = 'Files were left out (removed-files.txt). Precompiled code was taken out of assemblies, which leaves their metadata, IL and resources as Microsoft made them (changed-files.txt).'
    assembliesWithNativeCode = $native  # still in the package, as Microsoft made them
} | ConvertTo-Json | Set-Content "$package/manifest.json"

$files = [IO.DirectoryInfo]::new($target).GetFiles('*', [IO.SearchOption]::AllDirectories)
"$($files.Count) files with $([Math]::Round(($files | Measure-Object Length -Sum).Sum / 1MB, 1)) MB; $($changed.Count) assemblies changed, $($native.Count) left with native code; $($removed.Count) files and folders left out"
