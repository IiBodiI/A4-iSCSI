function New-LabIso {
    param([string]$Source, [string]$Destination, [string]$Label)
    if (-not ('LabIsoWriter' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;

public static class LabIsoWriter
{
    public static void Save(object imageStream, string destination)
    {
        var stream = (IStream)imageStream;
        byte[] buffer = new byte[64 * 1024];
        IntPtr bytesRead = Marshal.AllocHGlobal(sizeof(int));
        try
        {
            using (var image = File.Create(destination))
            {
                while (true)
                {
                    stream.Read(buffer, buffer.Length, bytesRead);
                    int count = Marshal.ReadInt32(bytesRead);
                    if (count == 0) break;
                    image.Write(buffer, 0, count);
                }
            }
        }
        finally { Marshal.FreeHGlobal(bytesRead); }
    }
}
'@
    }
    $filesystem = New-Object -ComObject IMAPI2FS.MsftFileSystemImage
    $filesystem.FileSystemsToCreate = 3
    $filesystem.VolumeName = $Label
    $filesystem.Root.AddTree($Source, $false)
    $image = $filesystem.CreateResultImage()
    [LabIsoWriter]::Save($image.ImageStream, $Destination)
}
