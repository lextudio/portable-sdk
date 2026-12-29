using System.Reflection.PortableExecutable;
using LeXtudio.Metadata.Mutable;

// IlOnly <folder>: takes the precompiled code (ReadyToRun) out of the assemblies below a folder. It writes "changed <path>" for each, and
// "kept <path>: <reason>" for one that needs its native code.
if (args is not [var folder])
{
    Console.Error.WriteLine("IlOnly <folder>");
    return 2;
}
folder = Path.GetFullPath(folder);
var files = Directory.GetFiles(folder, "*.dll", SearchOption.AllDirectories);
Array.Sort(files, StringComparer.Ordinal);
foreach (var file in files)
{
    using var original = new PEReader(new MemoryStream(File.ReadAllBytes(file)));
    if (!PrecompiledCode.Exists(original))
        continue;
    var path = Path.GetRelativePath(folder, file).Replace('\\', '/');
    try
    {
        var changed = PrecompiledCode.Remove(original);
        Comparison.Check(original, changed);
        File.WriteAllBytes(file, changed);
        Console.WriteLine($"changed {path}");
    }
    catch (NotSupportedException e)
    {
        Console.WriteLine($"kept {path}: {e.Message}");
    }
    catch (Exception e)
    {
        Console.Error.WriteLine($"{path}: {e.Message}");
        return 1;
    }
}
return 0;
