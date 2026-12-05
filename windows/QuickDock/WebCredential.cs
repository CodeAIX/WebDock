using System.ComponentModel;
using System.Runtime.InteropServices;

namespace QuickDock;

internal static partial class WebCredential
{
    private const uint Generic = 1;
    private const uint Persistent = 2;
    private const int NotFound = 1168;

    internal static string Read(string address, string user)
    {
        if (!CredRead(Key(address, user), Generic, 0, out var pointer))
        {
            int error = Marshal.GetLastPInvokeError();
            if (error == NotFound)
                return "";
            throw new Win32Exception(error);
        }
        try
        {
            var data = Marshal.PtrToStructure<Credential>(pointer);
            return data.Size == 0 ? "" : Marshal.PtrToStringUni(data.Blob, checked((int)data.Size / 2))!;
        }
        finally { CredFree(pointer); }
    }

    internal static void Save(string address, string user, string password)
    {
        string key = Key(address, user);
        if (password.Length == 0)
        {
            if (!CredDelete(key, Generic, 0) && Marshal.GetLastPInvokeError() != NotFound)
                throw new Win32Exception(Marshal.GetLastPInvokeError());
            return;
        }

        nint target = Marshal.StringToCoTaskMemUni(key);
        nint username = Marshal.StringToCoTaskMemUni(user);
        nint secret = Marshal.StringToCoTaskMemUni(password);
        try
        {
            var data = new Credential { Type = Generic, Target = target, Size = checked((uint)password.Length * 2),
                Blob = secret, Persist = Persistent, User = username };
            if (!CredWrite(in data, 0))
                throw new Win32Exception(Marshal.GetLastPInvokeError());
        }
        finally
        {
            Marshal.FreeCoTaskMem(target);
            Marshal.FreeCoTaskMem(username);
            Marshal.ZeroFreeCoTaskMemUnicode(secret);
        }
    }

    private static string Key(string address, string user) => "QuickDock.WebDAV|" + address.TrimEnd('/') + "|" + user;

    [StructLayout(LayoutKind.Sequential)]
    private struct Credential
    {
        public uint Flags, Type;
        public nint Target, Comment;
        public long LastWritten;
        public uint Size;
        public nint Blob;
        public uint Persist, AttributeCount;
        public nint Attributes, Alias, User;
    }

    [LibraryImport("advapi32.dll", EntryPoint = "CredReadW", StringMarshalling = StringMarshalling.Utf16, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool CredRead(string target, uint type, uint flags, out nint buffer);

    [LibraryImport("advapi32.dll", EntryPoint = "CredWriteW", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool CredWrite(in Credential credential, uint flags);

    [LibraryImport("advapi32.dll", EntryPoint = "CredDeleteW", StringMarshalling = StringMarshalling.Utf16, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool CredDelete(string target, uint type, uint flags);

    [LibraryImport("advapi32.dll")]
    private static partial void CredFree(nint pointer);
}
