# What the scripts share. Dot-source it.
$ErrorActionPreference = 'Stop'

<# The full path of an argument: .NET does not know PowerShell's current folder. #>
function Get-FullPath([string]$path) {
    return [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($path)))
}

<# Whether a text matches one of the patterns; * also stands for slashes. #>
function Test-Pattern([string]$text, [string[]]$patterns) {
    foreach ($pattern in $patterns) {
        if ($text -clike $pattern) { return $true }
    }
    return $false
}

<# The files below a folder, with slashes, sorted alike on every system. #>
function Get-RelativeFiles([string]$folder) {
    [string[]]$files = [IO.Directory]::GetFiles($folder, '*', [IO.SearchOption]::AllDirectories).ForEach({ [IO.Path]::GetRelativePath($folder, $_).Replace('\', '/') })
    [Array]::Sort($files, [StringComparer]::Ordinal)
    return $files
}

<# The reader of a .NET assembly, or nothing if the file is none. Dispose it. #>
function Open-Assembly([string]$file) {
    $reader = [Reflection.PortableExecutable.PEReader]::new([IO.File]::OpenRead($file))
    try { if ($reader.HasMetadata) { return $reader } } catch [BadImageFormatException] { }
    $reader.Dispose()
}
