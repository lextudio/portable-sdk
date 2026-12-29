using System.Collections.Immutable;
using System.Reflection;
using System.Reflection.Metadata;
using System.Reflection.Metadata.Ecma335;
using System.Reflection.PortableExecutable;

/// <summary>Checks that an assembly without precompiled code is otherwise the same. It reads both files anew and knows nothing of how the second was made.</summary>
static class Comparison
{
    public static void Check(PEReader original, byte[] changed)
    {
        using var other = new PEReader(new MemoryStream(changed));
        PEHeaders headers = original.PEHeaders, otherHeaders = other.PEHeaders;
        CorHeader header = headers.CorHeader!, otherHeader = otherHeaders.CorHeader!;

        Require(otherHeader.ManagedNativeHeaderDirectory.Size == 0, "it still has precompiled code");
        Require(otherHeader.Flags == (header.Flags & ~CorFlags.ILLibrary | CorFlags.ILOnly), "the flags differ");
        Require(header.EntryPointTokenOrRelativeVirtualAddress == otherHeader.EntryPointTokenOrRelativeVirtualAddress, "the entry point differs");
        Require(headers.IsDll == otherHeaders.IsDll && headers.PEHeader!.Subsystem == otherHeaders.PEHeader!.Subsystem, "the kind of program differs");
        Require(Read(original, header.ResourcesDirectory).SequenceEqual(Read(other, otherHeader.ResourcesDirectory)), "the resources differ");
        Require(Read(original, header.StrongNameSignatureDirectory).SequenceEqual(Read(other, otherHeader.StrongNameSignatureDirectory)), "the signature differs");
        Require(GetNativeResources(original).SequenceEqual(GetNativeResources(other)), "the version resources differ");
        Require(GetDebugEntries(original).SequenceEqual(GetDebugEntries(other)), "the debug information differs");
        CheckMetadata(original, other);
    }

    static void CheckMetadata(PEReader original, PEReader other)
    {
        MetadataReader metadata = original.GetMetadataReader(), otherMetadata = other.GetMetadataReader();
        // MVID, tables, names, signatures and custom attributes: all bytes but the addresses.
        Require(WithoutAddresses(original).SequenceEqual(WithoutAddresses(other)), "the metadata differs");

        foreach (var handle in metadata.MethodDefinitions)
        {
            int address = metadata.GetMethodDefinition(handle).RelativeVirtualAddress, otherAddress = otherMetadata.GetMethodDefinition(handle).RelativeVirtualAddress;
            Require((address == 0) == (otherAddress == 0), "a method lost its body");
            if (address == 0)
                continue;
            MethodBodyBlock body = original.GetMethodBody(address), otherBody = other.GetMethodBody(otherAddress);
            Require(body.Size == otherBody.Size && original.GetSectionData(address).GetContent(0, body.Size).AsSpan()
                .SequenceEqual(other.GetSectionData(otherAddress).GetContent(0, body.Size).AsSpan()), "the body of a method differs");
        }

        foreach (var handle in metadata.FieldDefinitions)
        {
            var field = metadata.GetFieldDefinition(handle);
            int address = field.GetRelativeVirtualAddress(), otherAddress = otherMetadata.GetFieldDefinition(handle).GetRelativeVirtualAddress();
            Require((address == 0) == (otherAddress == 0), "a field lost its data");
            if (address == 0)
                continue;
            int size = field.DecodeSignature(new SizeProvider(), null);
            Require(size > 0, "the size of a field is unknown");
            Require(original.GetSectionData(address).GetContent(0, size).AsSpan().SequenceEqual(other.GetSectionData(otherAddress).GetContent(0, size).AsSpan()), "the data of a field differs");
            Require(otherAddress % Math.Min(address & -address, 16) == 0, "the data of a field lost its alignment");
        }
    }

    static byte[] WithoutAddresses(PEReader image)
    {
        var metadata = image.GetMetadataReader();
        var bytes = image.GetMetadata().GetContent().ToArray();
        foreach (var table in new[] { TableIndex.MethodDef, TableIndex.FieldRva })
            for (int i = 0; i < metadata.GetTableRowCount(table); i++)
                bytes.AsSpan(metadata.GetTableMetadataOffset(table) + i * metadata.GetTableRowSize(table), 4).Clear();
        return bytes;
    }

    static ReadOnlySpan<byte> Read(PEReader image, DirectoryEntry directory) =>
        directory.Size == 0 ? [] : image.GetSectionData(directory.RelativeVirtualAddress).GetContent(0, directory.Size).AsSpan();

    /// <summary>The kinds and the data, without what belongs to the precompiled code: its map, and the processor's features that it may use.</summary>
    static IEnumerable<string> GetDebugEntries(PEReader image) =>
        from entry in image.ReadDebugDirectory()
        where (int)entry.Type is not (20 or 21)
        select $"{entry.Type} {entry.Stamp} {entry.MajorVersion} {entry.MinorVersion} "
            + (entry.DataSize == 0 ? "" : Convert.ToHexString(image.GetEntireImage().GetContent(entry.DataPointer, entry.DataSize).AsSpan()));

    /// <summary>The path, the code page and the data of each native resource.</summary>
    static List<string> GetNativeResources(PEReader image)
    {
        var directory = image.PEHeaders.PEHeader!.ResourceTableDirectory;
        var resources = new List<string>();
        if (directory.Size != 0)
            AddTable(image.GetSectionData(directory.RelativeVirtualAddress).GetContent(), 0, "");
        return resources;

        void AddTable(ImmutableArray<byte> bytes, int offset, string path)
        {
            int count = Number(offset + 12) + Number(offset + 14);
            for (int entry = offset + 16; count-- > 0; entry += 8)
            {
                uint id = BitConverter.ToUInt32(bytes.AsSpan()[entry..]), child = BitConverter.ToUInt32(bytes.AsSpan()[(entry + 4)..]);
                int position = (int)(child & int.MaxValue);
                if (position != child)
                    AddTable(bytes, position, $"{path}/{id}");
                else
                {
                    var data = image.GetSectionData(BitConverter.ToInt32(bytes.AsSpan()[position..])).GetContent(0, BitConverter.ToInt32(bytes.AsSpan()[(position + 4)..]));
                    resources.Add($"{path}/{id} {BitConverter.ToUInt32(bytes.AsSpan()[(position + 8)..])} {Convert.ToHexString(data.AsSpan())}");
                }
            }

            int Number(int at) => BitConverter.ToUInt16(bytes.AsSpan()[at..]);
        }
    }

    static void Require(bool condition, string failure)
    {
        if (!condition)
            throw new InvalidDataException(failure);
    }

    /// <summary>The number of bytes of a field's data; 0 stands for unknown.</summary>
    sealed class SizeProvider : ISignatureTypeProvider<int, object?>
    {
        public int GetPrimitiveType(PrimitiveTypeCode code) => code switch
        {
            PrimitiveTypeCode.Boolean or PrimitiveTypeCode.Byte or PrimitiveTypeCode.SByte => 1,
            PrimitiveTypeCode.Char or PrimitiveTypeCode.Int16 or PrimitiveTypeCode.UInt16 => 2,
            PrimitiveTypeCode.Int32 or PrimitiveTypeCode.UInt32 or PrimitiveTypeCode.Single => 4,
            PrimitiveTypeCode.Int64 or PrimitiveTypeCode.UInt64 or PrimitiveTypeCode.Double => 8,
            _ => 0,
        };
        public int GetTypeFromDefinition(MetadataReader reader, TypeDefinitionHandle handle, byte rawTypeKind) => reader.GetTypeDefinition(handle).GetLayout().Size;
        public int GetTypeFromReference(MetadataReader reader, TypeReferenceHandle handle, byte rawTypeKind) => 0;
        public int GetTypeFromSpecification(MetadataReader reader, object? context, TypeSpecificationHandle handle, byte rawTypeKind) => 0;
        public int GetArrayType(int elementType, ArrayShape shape) => 0;
        public int GetByReferenceType(int elementType) => 0;
        public int GetFunctionPointerType(MethodSignature<int> signature) => 0;
        public int GetGenericInstantiation(int genericType, ImmutableArray<int> typeArguments) => 0;
        public int GetGenericMethodParameter(object? context, int index) => 0;
        public int GetGenericTypeParameter(object? context, int index) => 0;
        public int GetModifiedType(int modifier, int unmodifiedType, bool isRequired) => unmodifiedType;
        public int GetPinnedType(int elementType) => 0;
        public int GetPointerType(int elementType) => 0;
        public int GetSZArrayType(int elementType) => 0;
    }
}
