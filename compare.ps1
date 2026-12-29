#!/usr/bin/env pwsh
# Compares a folder made by build.ps1 with another selection of the same SDK: what the other has and this one lacks, and what differs.
#
#   compare.ps1 <folder> <other folder>
#
# Assemblies are the same if they come from the same compilation (their module version id): precompiled code differs between systems. Files that
# only the first folder has are counted, no more. Exit code 1: something is missing or differs.
param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$Other)

. "$PSScriptRoot/files.ps1"
$Folder = Get-FullPath $Folder
$Other = Get-FullPath $Other

<# What tells the content of a file. #>
function Get-Identity([string]$file) {
    if ($file -clike '*.dll' -and ($assembly = Open-Assembly $file)) {
        try {
            $metadata = [Reflection.Metadata.PEReaderExtensions]::GetMetadataReader($assembly)
            return $metadata.GetGuid($metadata.GetModuleDefinition().Mvid)
        }
        finally { $assembly.Dispose() }
    }
    return (Get-FileHash $file).Hash
}

$here = [Collections.Generic.HashSet[string]]::new([string[]](Get-RelativeFiles $Folder), [StringComparer]::Ordinal)
$there = Get-RelativeFiles $Other
$missing = $there.Where({ -not $here.Contains($_) })
$common = $there.Where({ $here.Contains($_) })
$different = $common.Where({ (Get-Identity "$Folder/$_") -ne (Get-Identity "$Other/$_") })
$missing.ForEach({ "missing    $_" })
$different.ForEach({ "different  $_" })
"$($common.Count) files in both, $($different.Count) of them different; $($missing.Count) missing; $($here.Count - $common.Count) only in $Folder"
exit ($missing.Count + $different.Count -gt 0 ? 1 : 0)
