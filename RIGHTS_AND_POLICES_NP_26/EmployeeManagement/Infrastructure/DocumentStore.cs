using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Extensions.Options;

namespace Employee_Management.Infrastructure
{
    /// <summary>
    /// Secure storage for passport / VISA scans.
    ///  • Extension whitelist per document kind + declared MIME check + 500 KB limit (as in the existing page)
    ///  • Content check: file signature AND a full image decode (rejects renamed executables / polyglots)
    ///  • Server-side re-encode strips EXIF/GPS metadata and anything appended to the image
    ///  • Random file names; stored OUTSIDE wwwroot, so files are never served as static content
    ///  • Temp uploads are bound to the uploading user and expire after 24 hours
    /// Re-encoding uses System.Drawing, which is Windows-only (IIS / Windows hosting). On other OSes uploads
    /// are refused rather than stored unchecked. Production: add an antivirus scan in <see cref="Scan"/>.
    /// </summary>
    public sealed partial class DocumentStore
    {
        public const int MaxBytes = 512000;
        [GeneratedRegex("^[a-f0-9]{32}$")] private static partial Regex TokenRx();
        readonly string _root;

        public DocumentStore(IOptions<EmployeeProfileOptions> options, IWebHostEnvironment env)
        {
            var cfg = options.Value.DocumentRoot;
            _root = Path.GetFullPath(string.IsNullOrWhiteSpace(cfg) ? Path.Combine(env.ContentRootPath, "App_Data", "EmployeeDocuments") : cfg);
            if (_root.StartsWith(Path.GetFullPath(env.WebRootPath), StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("EmployeeProfile:DocumentRoot must be outside wwwroot.");
            Directory.CreateDirectory(Path.Combine(_root, "temp"));
            Directory.CreateDirectory(Path.Combine(_root, "employees"));
        }

        public sealed record UploadResult(bool Ok, string? Error = null, string? Token = null, string? Name = null, long Size = 0);
        static UploadResult Fail(string msg) => new(false, msg);

        public async Task<UploadResult> SaveTempAsync(IFormFile? file, string? kind, string userId, CancellationToken ct)
        {
            if (file == null || file.Length == 0) return Fail("Please choose a file.");
            if (file.Length > MaxBytes) return Fail("Maximum allowed size is 500 KB.");
            string[]? exts = kind == "passport" ? [".jpg", ".jpeg", ".png"] : kind == "visa" ? [".jpg", ".jpeg"] : null;
            if (exts == null) return Fail("Unknown document type.");
            var ext = (Path.GetExtension(file.FileName) ?? "").ToLowerInvariant();
            if (!exts.Contains(ext)) return Fail("Only " + string.Join(", ", exts.Select(x => x.TrimStart('.').ToUpperInvariant())) + " files are allowed.");
            var mime = (file.ContentType ?? "").ToLowerInvariant();
            if (mime is not ("image/jpeg" or "image/png" or "image/pjpeg")) return Fail("This file type is not allowed.");
            if (!OperatingSystem.IsWindowsVersionAtLeast(6, 1)) return Fail("Document upload is not available on this server.");

            byte[] data;
            using (var ms = new MemoryStream()) { await file.CopyToAsync(ms, ct); data = ms.ToArray(); }
            bool isPng = data.Length > 8 && data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4E && data[3] == 0x47;
            bool isJpg = data.Length > 3 && data[0] == 0xFF && data[1] == 0xD8 && data[2] == 0xFF;
            if (!(isJpg && (ext is ".jpg" or ".jpeg")) && !(isPng && ext == ".png")) return Fail("The file content does not match its extension.");
            if (!Scan(data)) return Fail("The file was rejected by the security scan.");

            byte[] clean;
            try
            {
                using var src = new MemoryStream(data);
                using var img = Image.FromStream(src, useEmbeddedColorManagement: false, validateImageData: true);
                if (img.Width < 50 || img.Height < 50 || img.Width > 8000 || img.Height > 8000) return Fail("Image dimensions are not supported.");
                using var bmp = new Bitmap(img.Width, img.Height);
                using (var g = Graphics.FromImage(bmp)) { g.Clear(Color.White); g.DrawImage(img, 0, 0, img.Width, img.Height); }
                using var dst = new MemoryStream();
                bmp.Save(dst, isPng ? ImageFormat.Png : ImageFormat.Jpeg);   // drops metadata + trailing bytes
                clean = dst.ToArray();
            }
            catch (Exception ex) when (ex is ArgumentException or OutOfMemoryException or ExternalException) { return Fail("The file is not a valid image."); }

            var token = Guid.NewGuid().ToString("N");
            var dir = TempDir(userId);
            Directory.CreateDirectory(dir);
            await File.WriteAllBytesAsync(Path.Combine(dir, token + (isPng ? ".png" : ".jpg")), clean, ct);
            return new UploadResult(true, Token: token, Name: SafeName(file.FileName), Size: clean.Length);
        }

        /// <summary>Copies a temp upload into a permanent random folder; returns the relative path. Temp is kept until <see cref="DeleteTemp"/>.</summary>
        public string? Promote(string token, string userId, string folder, string kind)
        {
            var temp = FindTemp(token, userId);
            if (temp == null || !TokenRx().IsMatch(folder)) return null;
            var rel = Path.Combine("employees", folder, kind + "-" + Guid.NewGuid().ToString("N") + Path.GetExtension(temp));
            var full = Path.Combine(_root, rel);
            Directory.CreateDirectory(Path.GetDirectoryName(full)!);
            File.Copy(temp, full);
            return rel;
        }

        public bool OwnsTemp(string? token, string userId) => FindTemp(token, userId) != null;

        public void DeleteTemp(string? token, string userId)
        {
            var temp = FindTemp(token, userId);
            if (temp != null) { try { File.Delete(temp); } catch (IOException) { } }
        }

        public void DeleteFolder(string folder)
        {
            if (!TokenRx().IsMatch(folder)) return;
            var dir = Path.Combine(_root, "employees", folder);
            if (Directory.Exists(dir)) { try { Directory.Delete(dir, true); } catch (IOException) { } }
        }

        /// <summary>Deletes a stored document that was replaced or removed by an update. Paths outside the document root are ignored.</summary>
        public void DeleteFile(string? relativePath)
        {
            if (string.IsNullOrEmpty(relativePath)) return;
            var full = Path.GetFullPath(Path.Combine(_root, relativePath));
            if (!full.StartsWith(Path.Combine(_root, "employees") + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase)) return;
            try { if (File.Exists(full)) File.Delete(full); } catch (IOException) { } catch (UnauthorizedAccessException) { }
        }

        /// <summary>Opens a stored document. The caller MUST have authorised access first.</summary>
        public Stream Open(string relativePath, out string contentType)
        {
            contentType = relativePath.EndsWith(".png", StringComparison.OrdinalIgnoreCase) ? "image/png" : "image/jpeg";
            var full = Path.GetFullPath(Path.Combine(_root, relativePath));
            if (!full.StartsWith(_root + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase)) throw new UnauthorizedAccessException();
            return File.OpenRead(full);
        }

        /// <summary>Deletes temp uploads older than 24 hours.</summary>
        public void PurgeExpired()
        {
            foreach (var f in Directory.EnumerateFiles(Path.Combine(_root, "temp"), "*", SearchOption.AllDirectories))
                if (File.GetCreationTimeUtc(f) < DateTime.UtcNow.AddHours(-24)) { try { File.Delete(f); } catch (IOException) { } }
        }

        // user folder name is a hash, never the raw login id
        string TempDir(string userId) => Path.Combine(_root, "temp", Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(userId)))[..32]);

        string? FindTemp(string? token, string userId)
        {
            if (string.IsNullOrEmpty(token) || !TokenRx().IsMatch(token)) return null;
            var dir = TempDir(userId);
            if (!Directory.Exists(dir)) return null;
            var f = Directory.EnumerateFiles(dir, token + ".*").FirstOrDefault();
            return f == null || File.GetCreationTimeUtc(f) < DateTime.UtcNow.AddHours(-24) ? null : f;
        }

        static bool Scan(byte[] data) => true;   // hook: call your antivirus engine (AMSI / ICAP) here

        static string SafeName(string? name)
        {
            var n = Path.GetFileName(name ?? "document");
            n = Regex.Replace(n, @"[^\w.\- ]", "_");
            return n.Length > 80 ? n[^80..] : n;
        }
    }
}
