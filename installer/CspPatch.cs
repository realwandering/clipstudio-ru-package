// Core of the Clip Studio Russian patch. Loaded by clipstudio-ru.ps1 through Add-Type,
// so it must compile as C# 5 (Windows PowerShell 5.1) and on .NET (PowerShell 7).
using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

namespace CspRu
{
    // A flat JSON object of string -> string, parsed ordinally (keys differ by case).
    public static class FlatJson
    {
        public static Dictionary<string, string> Parse(string s)
        {
            var d = new Dictionary<string, string>(StringComparer.Ordinal);
            int i = 0;
            Ws(s, ref i);
            Expect(s, ref i, '{');
            Ws(s, ref i);
            if (i < s.Length && s[i] == '}') return d;
            while (true)
            {
                Ws(s, ref i);
                string k = Str(s, ref i);
                Ws(s, ref i);
                Expect(s, ref i, ':');
                Ws(s, ref i);
                string v = Str(s, ref i);
                d[k] = v;
                Ws(s, ref i);
                if (i < s.Length && s[i] == ',') { i++; continue; }
                Expect(s, ref i, '}');
                return d;
            }
        }

        static void Ws(string s, ref int i)
        {
            while (i < s.Length && (s[i] == ' ' || s[i] == '\t' || s[i] == '\r' || s[i] == '\n' || s[i] == '\uFEFF')) i++;
        }

        static void Expect(string s, ref int i, char c)
        {
            if (i >= s.Length || s[i] != c) throw new FormatException("JSON: expected '" + c + "' at " + i);
            i++;
        }

        static string Str(string s, ref int i)
        {
            Expect(s, ref i, '"');
            var sb = new StringBuilder();
            while (true)
            {
                if (i >= s.Length) throw new FormatException("JSON: unterminated string");
                char c = s[i++];
                if (c == '"') return sb.ToString();
                if (c != '\\') { sb.Append(c); continue; }
                char e = s[i++];
                switch (e)
                {
                    case '"': sb.Append('"'); break;
                    case '\\': sb.Append('\\'); break;
                    case '/': sb.Append('/'); break;
                    case 'b': sb.Append('\b'); break;
                    case 'f': sb.Append('\f'); break;
                    case 'n': sb.Append('\n'); break;
                    case 'r': sb.Append('\r'); break;
                    case 't': sb.Append('\t'); break;
                    case 'u': sb.Append((char)Convert.ToInt32(s.Substring(i, 4), 16)); i += 4; break;
                    default: throw new FormatException("JSON: bad escape at " + i);
                }
            }
        }
    }

    public class PatchResult
    {
        public byte[] Data;      // patched file, or null when nothing changed / structure check failed
        public int Strings;      // strings with Latin letters (candidates for translation)
        public int Replaced;     // strings replaced
        public int Cyrillic;     // strings that already contain Cyrillic
        public string Error;
    }

    // Clip Studio language resource files (resource/<language>/<GUID>):
    // header { u32 count; { u32 id, u32 offset, u32 length } * count } then sections, all big-endian.
    // Section 1 is a tree: a table node is { u32 count; { u32 id, u32 offset, u32 length } * count }
    // with contiguous children and absolute offsets; a string leaf is { u32 length; UTF-8 bytes };
    // anything else (layouts, images) is an opaque blob. Only strings change; other sections are copied.
    public static class CspRes
    {
        class Node
        {
            public int Kind;          // 0 table, 1 string, 2 blob
            public int Off, Len;      // position in the source data (string: whole leaf incl. length)
            public uint[] Ids;
            public Node[] Kids;
            public byte[] NewText;    // replacement UTF-8 bytes for a string
            public int Size;
        }

        static uint U32(byte[] d, int o)
        {
            return ((uint)d[o] << 24) | ((uint)d[o + 1] << 16) | ((uint)d[o + 2] << 8) | d[o + 3];
        }

        static Node ParseNode(byte[] d, int o, int ln)
        {
            if (ln >= 4)
            {
                uint c = U32(d, o);
                if (c > 0 && 4L + 12L * c <= ln)
                {
                    int n = (int)c;
                    long pos = o + 4 + 12L * n;
                    bool ok = true;
                    for (int k = 0; k < n; k++)
                    {
                        uint eo = U32(d, o + 4 + 12 * k + 4), el = U32(d, o + 4 + 12 * k + 8);
                        if (eo != pos) { ok = false; break; }
                        pos += el;
                    }
                    if (ok && pos == o + ln)
                    {
                        var t = new Node { Kind = 0, Off = o, Len = ln, Ids = new uint[n], Kids = new Node[n] };
                        for (int k = 0; k < n; k++)
                        {
                            int b = o + 4 + 12 * k;
                            t.Ids[k] = U32(d, b);
                            t.Kids[k] = ParseNode(d, (int)U32(d, b + 4), (int)U32(d, b + 8));
                        }
                        return t;
                    }
                }
                if (c == (uint)(ln - 4)) return new Node { Kind = 1, Off = o, Len = ln };
            }
            return new Node { Kind = 2, Off = o, Len = ln };
        }

        static void Visit(byte[] d, Node n, Dictionary<string, string> tr, PatchResult r)
        {
            if (n.Kind == 0) { foreach (var k in n.Kids) Visit(d, k, tr, r); return; }
            if (n.Kind != 1) return;
            string s = Encoding.UTF8.GetString(d, n.Off + 4, n.Len - 4);
            bool latin = false, cyr = false;
            foreach (char ch in s)
            {
                if ((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z')) latin = true;
                else if (ch >= '\u0400' && ch <= '\u04FF') cyr = true;
            }
            if (cyr) r.Cyrillic++;
            if (latin) r.Strings++;
            string t;
            if (tr != null && tr.TryGetValue(s, out t) && t != s)
            {
                n.NewText = Encoding.UTF8.GetBytes(t);
                r.Replaced++;
            }
        }

        static int Measure(Node n)
        {
            if (n.Kind == 1) n.Size = n.NewText != null ? 4 + n.NewText.Length : n.Len;
            else if (n.Kind == 2) n.Size = n.Len;
            else
            {
                int s = 4 + 12 * n.Kids.Length;
                foreach (var k in n.Kids) s += Measure(k);
                n.Size = s;
            }
            return n.Size;
        }

        static void W32(Stream w, uint v)
        {
            w.WriteByte((byte)(v >> 24)); w.WriteByte((byte)(v >> 16)); w.WriteByte((byte)(v >> 8)); w.WriteByte((byte)v);
        }

        static void Write(Stream w, byte[] d, Node n, int at)
        {
            if (n.Kind == 1 && n.NewText != null) { W32(w, (uint)n.NewText.Length); w.Write(n.NewText, 0, n.NewText.Length); return; }
            if (n.Kind != 0) { w.Write(d, n.Off, n.Len); return; }
            W32(w, (uint)n.Kids.Length);
            int pos = at + 4 + 12 * n.Kids.Length;
            for (int k = 0; k < n.Kids.Length; k++)
            {
                W32(w, n.Ids[k]); W32(w, (uint)pos); W32(w, (uint)n.Kids[k].Size);
                pos += n.Kids[k].Size;
            }
            pos = at + 4 + 12 * n.Kids.Length;
            for (int k = 0; k < n.Kids.Length; k++) { Write(w, d, n.Kids[k], pos); pos += n.Kids[k].Size; }
        }

        static int CountStrings(Node n)
        {
            if (n.Kind == 1) return 1;
            if (n.Kind == 2) return 0;
            int c = 0; foreach (var k in n.Kids) c += CountStrings(k); return c;
        }

        // Parse a file, translate its strings and return the rebuilt bytes.
        public static PatchResult Patch(byte[] d, Dictionary<string, string> tr)
        {
            var r = new PatchResult();
            try
            {
                int count = (int)U32(d, 0);
                if (count < 1 || count > 64 || 4 + 12 * count > d.Length) { r.Error = "not a resource file"; return r; }
                var ids = new uint[count]; var offs = new int[count]; var lens = new int[count];
                for (int i = 0; i < count; i++)
                {
                    ids[i] = U32(d, 4 + 12 * i); offs[i] = (int)U32(d, 8 + 12 * i); lens[i] = (int)U32(d, 12 + 12 * i);
                    if ((long)offs[i] + lens[i] > d.Length) { r.Error = "section out of range"; return r; }
                }
                Node root = ParseNode(d, offs[0], lens[0]);
                int before = CountStrings(root);
                Visit(d, root, tr, r);
                if (r.Replaced == 0) return r;

                int hdr = 4 + 12 * count;
                Measure(root);
                var ms = new MemoryStream(d.Length + 65536);
                W32(ms, (uint)count);
                int pos = hdr;
                for (int i = 0; i < count; i++)
                {
                    int len = i == 0 ? root.Size : lens[i];
                    W32(ms, ids[i]); W32(ms, (uint)pos); W32(ms, (uint)len);
                    pos += len;
                }
                Write(ms, d, root, hdr);
                for (int i = 1; i < count; i++) ms.Write(d, offs[i], lens[i]);
                byte[] outp = ms.ToArray();

                // The rebuilt tree must read back with the same shape.
                Node again = ParseNode(outp, hdr, root.Size);
                if (CountStrings(again) != before) { r.Error = "structure check failed"; return r; }
                r.Data = outp;
            }
            catch (Exception e) { r.Error = e.Message; }
            return r;
        }
    }

    // RT_STRING tables of one language inside a PE file (filter plug-ins keep their names there).
    public static class PeStrings
    {
        const uint LOAD_LIBRARY_AS_DATAFILE = 0x2, LOAD_LIBRARY_AS_IMAGE_RESOURCE = 0x20;
        static readonly IntPtr RT_STRING = (IntPtr)6;

        delegate bool EnumNameProc(IntPtr hModule, IntPtr type, IntPtr name, IntPtr param);

        [DllImport("kernel32", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern IntPtr LoadLibraryExW(string path, IntPtr file, uint flags);
        [DllImport("kernel32", SetLastError = true)]
        static extern bool FreeLibrary(IntPtr h);
        [DllImport("kernel32", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern bool EnumResourceNamesW(IntPtr h, IntPtr type, EnumNameProc proc, IntPtr param);
        [DllImport("kernel32", SetLastError = true)]
        static extern IntPtr FindResourceExW(IntPtr h, IntPtr type, IntPtr name, ushort lang);
        [DllImport("kernel32", SetLastError = true)]
        static extern IntPtr LoadResource(IntPtr h, IntPtr res);
        [DllImport("kernel32", SetLastError = true)]
        static extern IntPtr LockResource(IntPtr h);
        [DllImport("kernel32", SetLastError = true)]
        static extern uint SizeofResource(IntPtr h, IntPtr res);
        [DllImport("kernel32", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern IntPtr BeginUpdateResourceW(string path, bool deleteExisting);
        [DllImport("kernel32", SetLastError = true)]
        static extern bool UpdateResourceW(IntPtr h, IntPtr type, IntPtr name, ushort lang, byte[] data, uint size);
        [DllImport("kernel32", SetLastError = true)]
        static extern bool EndUpdateResourceW(IntPtr h, bool discard);

        // Block id -> 16 strings, for blocks that exist in the given language.
        public static Dictionary<int, string[]> Read(string path, ushort lang)
        {
            var blocks = new Dictionary<int, string[]>();
            IntPtr h = LoadLibraryExW(path, IntPtr.Zero, LOAD_LIBRARY_AS_DATAFILE | LOAD_LIBRARY_AS_IMAGE_RESOURCE);
            if (h == IntPtr.Zero) return blocks;
            try
            {
                var names = new List<int>();
                EnumResourceNamesW(h, RT_STRING, delegate (IntPtr m, IntPtr t, IntPtr name, IntPtr p)
                {
                    long v = name.ToInt64();
                    if (v > 0 && v < 0x10000) names.Add((int)v);
                    return true;
                }, IntPtr.Zero);
                foreach (int id in names)
                {
                    IntPtr res = FindResourceExW(h, RT_STRING, (IntPtr)id, lang);
                    if (res == IntPtr.Zero) continue;
                    uint size = SizeofResource(h, res);
                    IntPtr ptr = LockResource(LoadResource(h, res));
                    if (ptr == IntPtr.Zero) continue;
                    var raw = new byte[size];
                    Marshal.Copy(ptr, raw, 0, (int)size);
                    var strs = new string[16];
                    int o = 0;
                    for (int k = 0; k < 16; k++)
                    {
                        if (o + 2 > raw.Length) { strs[k] = ""; continue; }
                        int n = raw[o] | (raw[o + 1] << 8); o += 2;
                        strs[k] = Encoding.Unicode.GetString(raw, o, Math.Min(2 * n, raw.Length - o)); o += 2 * n;
                    }
                    blocks[id] = strs;
                }
            }
            finally { FreeLibrary(h); }
            return blocks;
        }

        static byte[] Pack(string[] strs)
        {
            var ms = new MemoryStream();
            foreach (var s in strs)
            {
                byte[] b = Encoding.Unicode.GetBytes(s ?? "");
                int n = b.Length / 2;
                ms.WriteByte((byte)n); ms.WriteByte((byte)(n >> 8));
                ms.Write(b, 0, b.Length);
            }
            return ms.ToArray();
        }

        // Count strings in the language (Latin ones, Cyrillic ones) without changing anything.
        public static PatchResult Inspect(string path, ushort lang, Dictionary<string, string> tr)
        {
            var r = new PatchResult();
            foreach (var kv in Read(path, lang))
                foreach (var s in kv.Value)
                {
                    if (string.IsNullOrEmpty(s)) continue;
                    bool latin = false, cyr = false;
                    foreach (char ch in s)
                    {
                        if ((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z')) latin = true;
                        else if (ch >= '\u0400' && ch <= '\u04FF') cyr = true;
                    }
                    if (cyr) r.Cyrillic++;
                    if (latin) r.Strings++;
                    string t;
                    if (tr != null && tr.TryGetValue(s, out t) && t != s) r.Replaced++;
                }
            return r;
        }

        // Translate the file in place. Returns how many strings changed.
        public static PatchResult Translate(string path, ushort lang, Dictionary<string, string> tr)
        {
            var r = Inspect(path, lang, tr);
            if (r.Replaced == 0) return r;
            var blocks = Read(path, lang);
            IntPtr h = BeginUpdateResourceW(path, false);
            if (h == IntPtr.Zero) { r.Error = "BeginUpdateResource: " + Marshal.GetLastWin32Error(); r.Replaced = 0; return r; }
            foreach (var kv in blocks)
            {
                var strs = (string[])kv.Value.Clone();
                bool changed = false;
                for (int k = 0; k < 16; k++)
                {
                    string t;
                    if (!string.IsNullOrEmpty(strs[k]) && tr.TryGetValue(strs[k], out t) && t != strs[k]) { strs[k] = t; changed = true; }
                }
                if (!changed) continue;
                byte[] data = Pack(strs);
                if (!UpdateResourceW(h, RT_STRING, (IntPtr)kv.Key, lang, data, (uint)data.Length))
                {
                    r.Error = "UpdateResource: " + Marshal.GetLastWin32Error();
                    EndUpdateResourceW(h, true); r.Replaced = 0; return r;
                }
            }
            if (!EndUpdateResourceW(h, false)) { r.Error = "EndUpdateResource: " + Marshal.GetLastWin32Error(); r.Replaced = 0; }
            return r;
        }
    }
}
