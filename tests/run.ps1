#!/usr/bin/env pwsh
# Checks the package of pack.ps1: NuGet unpacks the very files of build.ps1, and the SDK in it builds programs in C#, Visual Basic and F#.
# Needs a 64-bit ARM machine: the assemblies that had precompiled code name that processor.
. "$PSScriptRoot/../files.ps1"
$dotnet = $env:DOTNET ? $env:DOTNET : 'dotnet'
$artifacts = Get-FullPath "$PSScriptRoot/../artifacts"
$package = [IO.Directory]::GetFiles("$artifacts/packages", 'LeXtudio.PortableSdk.*.nupkg')[0]
$version = [IO.Path]::GetFileNameWithoutExtension($package).Substring('LeXtudio.PortableSdk.'.Length)
$work = "$artifacts/tests"
if ([IO.Directory]::Exists($work)) { [IO.Directory]::Delete($work, $true) }
[void][IO.Directory]::CreateDirectory($work)

function Invoke-Dotnet { & $dotnet @args; if ($LASTEXITCODE -ne 0) { throw "dotnet $args failed." } }

$empty = '<Project />'
foreach ($name in 'Directory.Build.props', 'Directory.Build.targets', 'Directory.Packages.props') { [IO.File]::WriteAllText("$work/$name", $empty) }
[IO.File]::WriteAllText("$work/NuGet.config", @"
<configuration>
  <config><add key="globalPackagesFolder" value="packages" /></config>
  <packageSources><clear /><add key="packed" value="$artifacts/packages" /></packageSources>
</configuration>
"@)
[void][IO.Directory]::CreateDirectory("$work/restore")
[IO.File]::WriteAllText("$work/restore/restore.csproj", @"
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup><TargetFramework>net11.0</TargetFramework></PropertyGroup>
  <ItemGroup><PackageReference Include="LeXtudio.PortableSdk" Version="[$version]" ExcludeAssets="all" /></ItemGroup>
</Project>
"@)
Invoke-Dotnet restore "$work/restore/restore.csproj" '-v:q' -nologo
$unpacked = "$work/packages/lextudio.portablesdk/$version"
$files = Get-RelativeFiles "$artifacts/package"
if (($files -join "`n") -cne ((Get-RelativeFiles $unpacked).Where({ $_ -cin $files }) -join "`n")) {
    throw "NuGet did not unpack $((Compare-Object $files (Get-RelativeFiles $unpacked)).Where({ $_.SideIndicator -ceq '<=' }).InputObject -join ', ')."
}
foreach ($file in $files) {
    if ((Get-FileHash "$artifacts/package/$file").Hash -cne (Get-FileHash "$unpacked/$file").Hash) { throw "NuGet changed $file." }
}
"NuGet unpacks all $($files.Count) files unchanged"

$env:MSBuildEnableWorkloadResolver = 'false'  # it is not in the package, see README.md
$env:DOTNET_HOST_PATH = (Get-Command $dotnet).Source  # what runs fsc.dll; the command dotnet sets this for a build
$sdk = "$unpacked/dotnet/sdk/$(([IO.File]::ReadAllText("$unpacked/manifest.json") | ConvertFrom-Json).sdk)"
$programs = @{
    csproj = 'Program.cs', 'System.Console.WriteLine("Built with C#");'
    vbproj = 'Program.vb', "Module Program`nSub Main()`nSystem.Console.WriteLine(`"Built with VB`")`nEnd Sub`nEnd Module"
    fsproj = 'Program.fs', 'printfn "Built with F#"'
}
foreach ($kind in 'csproj', 'vbproj', 'fsproj') {
    $folder = "$work/$kind"
    [void][IO.Directory]::CreateDirectory($folder)
    [IO.File]::WriteAllText("$folder/$($programs[$kind][0])", $programs[$kind][1])
    [IO.File]::WriteAllText("$folder/program.$kind", @"
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>net11.0</TargetFramework>
    <UseAppHost>false</UseAppHost>
    <UseSharedCompilation>false</UseSharedCompilation>
    <SatelliteResourceLanguages>en</SatelliteResourceLanguages>
    <RestoreAdditionalProjectSources>$sdk/FSharp/library-packs</RestoreAdditionalProjectSources>
  </PropertyGroup>
  <ItemGroup Condition="'`$(MSBuildProjectExtension)' == '.fsproj'"><Compile Include="Program.fs" /></ItemGroup>
</Project>
"@)
    # Of the SDK that runs this script, only the runtime takes part.
    Invoke-Dotnet exec "$sdk/MSBuild.dll" "$folder/program.$kind" -restore '-v:q' -nologo '-nodeReuse:false' "-p:NetCoreTargetingPackRoot=$unpacked/dotnet/packs"
    $said = Invoke-Dotnet "$folder/bin/Debug/net11.0/program.dll"
    if ($said -cnotlike 'Built with *') { throw "The program of $kind said: $said" }
    $said
}
