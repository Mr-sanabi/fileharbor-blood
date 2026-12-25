// Creates the disk images and fills the test volumes. Only make-volumes.ps1 calls it, with the path of
// an image that does not exist yet or the letter of a volume it just formatted.
using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

public static class Fixture
{
    [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern SafeFileHandle CreateFileW(string path, uint access, uint share, IntPtr security, uint disposition, uint flags, IntPtr template);
    [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CreateHardLinkW(string link, string existing, IntPtr security);
    [DllImport("kernel32", SetLastError = true)]
    static extern bool DeviceIoControl(SafeFileHandle handle, uint code, byte[] input, int inputLength, IntPtr output, int outputLength, out int returned, IntPtr overlapped);

    [StructLayout(LayoutKind.Sequential)]
    struct StorageType { public uint Device; public Guid Vendor; }
    // CREATE_VIRTUAL_DISK_PARAMETERS, version 1.
    [StructLayout(LayoutKind.Sequential)]
    struct DiskParameters { public int Version, Padding; public Guid Id; public ulong Size; public uint Block, Sector; public IntPtr Parent, Source; }
    [DllImport("virtdisk", CharSet = CharSet.Unicode)]
    static extern int CreateVirtualDisk(ref StorageType type, string path, uint access, IntPtr security, uint flags, uint providerFlags, ref DiskParameters parameters, IntPtr overlapped, out SafeFileHandle handle);

    const uint SetCompression = 0x9C040, SetSparse = 0x900C4;

    // An expandable .vhdx with 512-byte sectors. diskpart cannot do this: it reads its script in the ANSI code page.
    public static void Disk(string path, long size)
    {
        StorageType type = new StorageType { Device = 3, Vendor = new Guid("EC984AEC-A0F9-47E9-901F-71415A66345B") };
        DiskParameters parameters = new DiskParameters { Version = 1, Size = (ulong)size, Sector = 512 };
        SafeFileHandle handle;
        int code = CreateVirtualDisk(ref type, path, 0x003F0000, IntPtr.Zero, 0, 0, ref parameters, IntPtr.Zero, out handle);
        if (code != 0) throw new Win32Exception(code, path);
        handle.Dispose();
    }

    static void Check(bool ok, string what) { if (!ok) throw new Win32Exception(Marshal.GetLastWin32Error(), what); }

    static FileStream Create(string path)
    {
        SafeFileHandle handle = CreateFileW(@"\\?\" + path, 0xC0000000, 0, IntPtr.Zero, 1, 0x80, IntPtr.Zero);
        Check(!handle.IsInvalid, path);
        return new FileStream(handle, FileAccess.ReadWrite);
    }

    static void Write(string path, int size, int seed)
    {
        using (FileStream file = Create(path)) { byte[] data = Noise(size, seed); file.Write(data, 0, data.Length); }
    }

    static byte[] Noise(int size, int seed) { byte[] data = new byte[size]; new Random(seed).NextBytes(data); return data; }

    static void Link(string link, string existing) { Check(CreateHardLinkW(@"\\?\" + link, @"\\?\" + existing, IntPtr.Zero), link); }

    static void Control(FileStream file, uint code, byte[] input)
    {
        int returned;
        Check(DeviceIoControl(file.SafeFileHandle, code, input, input.Length, IntPtr.Zero, 0, out returned, IntPtr.Zero), "FSCTL");
    }

    static void Compressed(string path, byte[] data)
    {
        using (FileStream file = Create(path)) { Control(file, SetCompression, new byte[] { 1, 0 }); file.Write(data, 0, data.Length); }
    }

    // `ranges` blocks of 64 KiB with a hole of the same size before each one.
    static void Sparse(string path, long length, int ranges)
    {
        using (FileStream file = Create(path))
        {
            Control(file, SetSparse, new byte[0]);
            file.SetLength(length);
            byte[] block = Noise(65536, ranges);
            for (int i = 0; i < ranges; i++) { file.Position = 131072L * i + 65536; file.Write(block, 0, block.Length); }
        }
    }

    public static void Small(string root)
    {
        string plain = Dir(root, "plain"), links = Dir(root, "links"), names = Dir(root, "unicode"), odd = Dir(root, "storage");
        foreach (int size in new[] { 1, 7, 8, 100, 500, 700, 4095, 4096, 4097, 100000 }) Write(plain + "size-" + size + ".bin", size, size);
        for (int i = 0; i < 5; i++) Write(plain + "empty-" + i, 0, 0);
        Dir(plain, "empty folder");
        string deep = plain;
        for (int i = 0; i < 40; i++) deep = Dir(deep, "level-" + i);
        Write(deep + "bottom.txt", 5000, 1);
        Write(plain + "with-stream.txt", 20, 2);
        Write(plain + "with-stream.txt:extra", 9000, 3);

        Write(links + "b-original.bin", 20000, 4);
        Link(links + "A-link.bin", links + "b-original.bin");
        Link(names + "\u017b\u00f3\u0142\u0107-\ud83d\udcbe.bin", links + "b-original.bin");
        Write(links + "resident.bin", 30, 5);
        Link(links + "resident-2.bin", links + "resident.bin");
        // Enough names to move most of them into extension records.
        string many = Dir(links, "many");
        Write(many + "first.bin", 9000, 6);
        for (int i = 0; i < 300; i++) Link(many + "a rather long hard link name " + i + ".bin", many + "first.bin");

        string[] unusual = { "\u043f\u0440\u0438\u0432\u0435\u0442.txt", "\u65e5\u672c\u8a9e.txt", "e\u0301 and \u00e9.txt", "\ud83d\ude80\ud83d\ude00.txt",
            "\ud800 unpaired high.txt", "\udc00 unpaired low.txt", "\u0130stanbul \u00df.txt", "quote's & 100%.txt", new string('n', 251) + ".txt" };
        for (int i = 0; i < unusual.Length; i++) Write(names + unusual[i], 100 * i + 1, i);
        Write(Dir(names, "\u041f\u0430\u043f\u043a\u0430") + "\u0444\u0430\u0439\u043b.txt", 6000, 7);

        Sparse(odd + "sparse-empty.bin", 10485760, 0);
        Sparse(odd + "sparse-few.bin", 10485760, 3);
        // Its mapping needs several records and an attribute list.
        Sparse(odd + "sparse-many.bin", 131072L * 1500, 1500);
        Compressed(odd + "compressed-text.txt", Encoding.ASCII.GetBytes(new string('x', 300000)));
        Compressed(odd + "compressed-noise.bin", Noise(300000, 8));
        Compressed(odd + "compressed-resident.txt", Encoding.ASCII.GetBytes("small"));
        Compressed(odd + "compressed-empty.txt", new byte[0]);
        Link(odd + "compressed-link.txt", odd + "compressed-text.txt");
        using (FileStream file = Create(odd + "wof.txt")) { byte[] text = Encoding.ASCII.GetBytes(new string('w', 400000)); file.Write(text, 0, text.Length); }
    }

    // 400 folders of 300 files: 120 000 files, most of them small.
    public static void Large(string root)
    {
        byte[] data = Noise(65536, 9);
        for (int folder = 0; folder < 400; folder++)
        {
            string path = Dir(Dir(root, "group-" + folder / 20), "folder-" + folder);
            for (int i = 0; i < 300; i++)
            {
                int size = i % 50 == 0 ? 20000 + folder : i % 10 == 0 ? 0 : i % 5 == 0 ? 3000 + i : 20 + i;
                using (FileStream file = new FileStream(path + "document number " + i + (i % 3 == 0 ? " \u043e\u0442\u0447\u0451\u0442.txt" : ".txt"), FileMode.CreateNew, FileAccess.Write, FileShare.None, 1))
                    if (size != 0) file.Write(data, 0, size);
            }
        }
    }

    static string Dir(string parent, string name) { string path = parent + name; Directory.CreateDirectory(@"\\?\" + path); return path + "\\"; }
}
