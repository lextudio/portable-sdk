# portable-sdk

A selection of the [.NET SDK](https://github.com/dotnet/sdk) for hosts that can start no processes: the versions of
[OpenDevelop](https://github.com/lextudio/OpenDevelop) for the browser, Android and iPad. It is not made or supported by Microsoft.

The package `LeXtudio.PortableSdk` has the version of the SDK in it. A fourth number counts the packages of the same SDK.

## What is in the package

| Path | Content |
|---|---|
| `dotnet/sdk/<version>` | MSBuild, NuGet, the C#, Visual Basic and F# compilers, and the SDKs for libraries, programs, Razor and the web |
| `dotnet/packs` | the reference assemblies of .NET and ASP.NET Core |
| `dotnet/shared/Microsoft.AspNetCore.App` | the framework ASP.NET Core |
| `dotnet/templates` | the templates of programs, libraries, tests and the web |
| `dotnet/LICENSE.txt`, `dotnet/ThirdPartyNotices.txt` | the license and the notices of the SDK |
| `manifest.json` | the address and the SHA-512 of Microsoft's archive that all of this comes from |
| `removed-files.txt`, `changed-files.txt` | every file and folder of the archive that was left out, and every assembly that was changed |

Left out are native programs and libraries, the .NET runtime, translations, tools that a build in one process does not use, workloads, the SDKs for
WebAssembly, what is for the .NET Framework's MSBuild, and the documentation of the reference assemblies.

Changed are the assemblies with precompiled code (ReadyToRun): it is for one system, and a runtime for another refuses such a file. `IlOnly` takes that code
out with [LeXtudio.Metadata.Mutable](https://github.com/lextudio/AssemblyTools), and compares each new file with the old one: metadata, MVID, IL, data of
fields, resources and strong name are the same bytes. The files are for any processor then, and their signatures are not valid any more. An assembly that
needs its native code would stay as it is, and `manifest.json` would name it.

## How to use it

The package has no assemblies for a project to refer to. Restore it, for example with `ExcludeAssets="all" GeneratePathProperty="true"`, and copy its folder
`dotnet`. A host must

- have a .NET runtime of its own, of the version in `manifest.json`;
- set `MSBuildEnableWorkloadResolver` to `false`, because the resolver of workloads is not there;
- set `UseAppHost` to `false` for projects, because there is no native program to copy;
- run the compilers in its process if it can start none. OpenDevelop's tasks for that are in its own repository.

## How to make it

With PowerShell 7 and the .NET SDK 11:

```
./build.ps1        # downloads the archive that sources.json names, checks its hash, and selects the files into artifacts/package
./pack.ps1         # makes artifacts/packages/LeXtudio.PortableSdk.<version>.nupkg
./tests/run.ps1    # restores the package and builds programs in three languages with the SDK in it
```

`update.ps1 <version>` moves `sources.json` to another SDK, with the hash from Microsoft's list of releases. The version of the package is in
`LeXtudio.PortableSdk.csproj`. A tag with that version, like `v11.0.101.1`, publishes the package to lextudio's GitHub Packages. `compare.ps1`
compares two selections. The archive is the one for Linux, because some files of the one for Windows have another license.

## License

The scripts of this repository have the [MIT license](LICENSE). The .NET SDK for Linux has the
[MIT license](https://github.com/dotnet/core/blob/main/license-information.md) too; its license and its third-party notices are in the package.
