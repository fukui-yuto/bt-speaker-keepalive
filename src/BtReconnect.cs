// Asks Windows to connect / disconnect a Bluetooth audio output, the same way the
// "Connect" button in Sound settings does (IKsControl + KSPROPSETID_BtAudio). No admin needed.
// Loaded from PowerShell with Add-Type. Keep this file ASCII only (C# 5 syntax).
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class BtkReconnect
{
    [StructLayout(LayoutKind.Sequential)]
    struct PROPERTYKEY { public Guid fmtid; public uint pid; }

    [StructLayout(LayoutKind.Explicit)]
    struct PROPVARIANT
    {
        [FieldOffset(0)] public ushort vt;
        [FieldOffset(8)] public IntPtr p;
        [FieldOffset(16)] public IntPtr p2;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct KSPROPERTY { public Guid Set; public uint Id; public uint Flags; }

    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDeviceEnumerator
    {
        [PreserveSig] int EnumAudioEndpoints(int dataFlow, uint stateMask, out IMMDeviceCollection devices);
        [PreserveSig] int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice device);
        [PreserveSig] int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string id, out IMMDevice device);
    }

    [ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDeviceCollection
    {
        [PreserveSig] int GetCount(out uint count);
        [PreserveSig] int Item(uint index, out IMMDevice device);
    }

    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDevice
    {
        [PreserveSig] int Activate(ref Guid iid, uint clsCtx, IntPtr activationParams, [MarshalAs(UnmanagedType.IUnknown)] out object obj);
        [PreserveSig] int OpenPropertyStore(uint access, out IPropertyStore store);
        [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
        [PreserveSig] int GetState(out uint state);
    }

    [ComImport, Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IPropertyStore
    {
        [PreserveSig] int GetCount(out uint count);
        [PreserveSig] int GetAt(uint index, out PROPERTYKEY key);
        [PreserveSig] int GetValue(ref PROPERTYKEY key, out PROPVARIANT value);
    }

    [ComImport, Guid("2A07407E-6497-4A18-9787-32F79BD0D98F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IDeviceTopology
    {
        [PreserveSig] int GetConnectorCount(out uint count);
        [PreserveSig] int GetConnector(uint index, out IConnector connector);
    }

    [ComImport, Guid("9c2c4058-23f5-41de-877a-df3af236a09e"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IConnector
    {
        [PreserveSig] int GetType(out int type);
        [PreserveSig] int GetDataFlow(out int flow);
        [PreserveSig] int ConnectTo(IConnector other);
        [PreserveSig] int Disconnect();
        [PreserveSig] int IsConnected(out bool connected);
        [PreserveSig] int GetConnectedTo(out IConnector other);
        [PreserveSig] int GetConnectorIdConnectedTo([MarshalAs(UnmanagedType.LPWStr)] out string id);
        [PreserveSig] int GetDeviceIdConnectedTo([MarshalAs(UnmanagedType.LPWStr)] out string id);
    }

    [ComImport, Guid("28F54685-06FD-11D2-B27A-00A0C9223196"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IKsControl
    {
        [PreserveSig] int KsProperty(ref KSPROPERTY prop, uint propLen, IntPtr data, uint dataLen, out uint returned);
    }

    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
    class MMDeviceEnumeratorCom { }

    [DllImport("ole32.dll")] static extern int PropVariantClear(ref PROPVARIANT pv);

    static readonly Guid BtAudioSet = new Guid("7FA06C40-B8F6-4C7E-8556-E8C33A12E54D");
    const uint ONESHOT_RECONNECT = 0, ONESHOT_DISCONNECT = 1, KSPROPERTY_TYPE_GET = 1;
    const uint DEVICE_STATE_ALL = 0xF, CLSCTX_ALL = 23;
    const int eRender = 0;

    static string FriendlyName(IMMDevice dev)
    {
        IPropertyStore store;
        if (dev.OpenPropertyStore(0, out store) != 0 || store == null) return "";
        var key = new PROPERTYKEY { fmtid = new Guid("a45c254e-df1c-4efd-8020-67d146a850e0"), pid = 14 };
        PROPVARIANT v;
        if (store.GetValue(ref key, out v) != 0) return "";
        string s = (v.vt == 31 && v.p != IntPtr.Zero) ? Marshal.PtrToStringUni(v.p) : "";
        PropVariantClear(ref v);
        return s ?? "";
    }

    static IMMDevice FindEndpoint(IMMDeviceEnumerator en, string name)
    {
        IMMDeviceCollection col;
        if (en.EnumAudioEndpoints(eRender, DEVICE_STATE_ALL, out col) != 0) return null;
        uint n; col.GetCount(out n);
        IMMDevice prefix = null;
        for (uint i = 0; i < n; i++)
        {
            IMMDevice d;
            if (col.Item(i, out d) != 0 || d == null) continue;
            string f = FriendlyName(d);
            if (string.Equals(f, name, StringComparison.OrdinalIgnoreCase)) return d;
            if (prefix == null && f.Length > 0 && (f.StartsWith(name, StringComparison.OrdinalIgnoreCase)
                                                   || name.StartsWith(f, StringComparison.OrdinalIgnoreCase))) prefix = d;
        }
        return prefix;
    }

    // Lists render endpoints (all states) as "name|state". state: 1 active, 4 not present, 8 unplugged.
    public static string[] ListEndpoints()
    {
        var list = new List<string>();
        var en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCom();
        IMMDeviceCollection col;
        if (en.EnumAudioEndpoints(eRender, DEVICE_STATE_ALL, out col) != 0) return list.ToArray();
        uint n; col.GetCount(out n);
        for (uint i = 0; i < n; i++)
        {
            IMMDevice d; uint st;
            if (col.Item(i, out d) != 0 || d == null) continue;
            d.GetState(out st);
            list.Add(FriendlyName(d) + "|" + st);
        }
        return list.ToArray();
    }

    // Returns "ok", or a short error text. connect=false disconnects.
    public static string Send(string endpointName, bool connect)
    {
        if (string.IsNullOrEmpty(endpointName)) return "no device name";
        try
        {
            var en = (IMMDeviceEnumerator)new MMDeviceEnumeratorCom();
            IMMDevice ep = FindEndpoint(en, endpointName);
            if (ep == null) return "endpoint not found";

            Guid iidTopo = typeof(IDeviceTopology).GUID;
            object o;
            int hr = ep.Activate(ref iidTopo, CLSCTX_ALL, IntPtr.Zero, out o);
            if (hr != 0) return "topology 0x" + hr.ToString("X8");
            var topo = (IDeviceTopology)o;
            IConnector con;
            hr = topo.GetConnector(0, out con);
            if (hr != 0) return "connector 0x" + hr.ToString("X8");
            string filterId;
            hr = con.GetDeviceIdConnectedTo(out filterId);
            if (hr != 0) return "filter id 0x" + hr.ToString("X8");
            IMMDevice filter;
            hr = en.GetDevice(filterId, out filter);
            if (hr != 0) return "filter 0x" + hr.ToString("X8");

            Guid iidKs = typeof(IKsControl).GUID;
            hr = filter.Activate(ref iidKs, CLSCTX_ALL, IntPtr.Zero, out o);
            if (hr != 0) return "kscontrol 0x" + hr.ToString("X8");
            var ks = (IKsControl)o;
            var prop = new KSPROPERTY { Set = BtAudioSet, Id = connect ? ONESHOT_RECONNECT : ONESHOT_DISCONNECT, Flags = KSPROPERTY_TYPE_GET };
            uint ret;
            hr = ks.KsProperty(ref prop, (uint)Marshal.SizeOf(typeof(KSPROPERTY)), IntPtr.Zero, 0, out ret);
            if (hr != 0) return "not a bluetooth audio device or refused (0x" + hr.ToString("X8") + ")";
            return "ok";
        }
        catch (Exception e) { return e.GetType().Name + ": " + e.Message; }
    }
}
