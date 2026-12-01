using System;
using System.IO;
using System.Net.Http;
using System.Net.Security;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;

public static class PairedAdmissionSmokeInterop
{
    public static HttpClient CreatePinnedClient(X509Certificate2 server, X509Certificate2 client)
    {
        var handler = new HttpClientHandler { UseProxy = false, AllowAutoRedirect = false };
        handler.ClientCertificates.Add(client);
        byte[] pin = SHA256.HashData(server.RawData);
        handler.ServerCertificateCustomValidationCallback = (_, cert, __, errors) =>
            cert != null && (errors & SslPolicyErrors.RemoteCertificateNameMismatch) == 0 &&
            CryptographicOperations.FixedTimeEquals(pin, SHA256.HashData(cert.RawData));
        return new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(8) };
    }

    public static string Fingerprint()
    {
        const uint onlyActivePaths = 2;
        uint paths, modes;
        int status = GetDisplayConfigBufferSizes(onlyActivePaths, out paths, out modes);
        if (status != 0 || paths == 0 || modes == 0 || paths > 256 || modes > 512)
            throw new InvalidOperationException("Active CCD sizing: Win32 " + status + ", paths " + paths + ", modes " + modes);
        byte[] pathBytes = new byte[(int)paths * 72];
        byte[] modeBytes = new byte[(int)modes * 64];
        status = QueryDisplayConfig(onlyActivePaths, ref paths, pathBytes, ref modes, modeBytes, IntPtr.Zero);
        if (status != 0 || paths == 0 || modes == 0)
            throw new InvalidOperationException("Active CCD query: Win32 " + status);
        using (var data = new MemoryStream())
        {
            byte[] count = BitConverter.GetBytes(paths);
            data.Write(count, 0, count.Length);
            data.Write(pathBytes, 0, (int)paths * 72);
            data.Write(modeBytes, 0, (int)modes * 64);
            return Convert.ToHexString(SHA256.HashData(data.ToArray()));
        }
    }

    [DllImport("user32.dll")]
    private static extern int GetDisplayConfigBufferSizes(uint flags, out uint paths, out uint modes);
    [DllImport("user32.dll")]
    private static extern int QueryDisplayConfig(uint flags, ref uint pathCount, [In, Out] byte[] paths,
        ref uint modeCount, [In, Out] byte[] modes, IntPtr topology);
}
