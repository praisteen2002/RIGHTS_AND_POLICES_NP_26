# Rights & Policies: migration to Visual Studio 2026 / .NET 10

Migrated from `D:\PRAISTEEN\Rights_And_Polices`, which used ASP.NET MVC 5 on .NET Framework 4.5.2 with Visual Studio 2015
and IIS Express. The new project uses ASP.NET Core MVC on .NET 10 with Visual Studio 2026 and Kestrel or IIS.

The screens, the `/Data/*` JSON API, the stored procedures, the database and the business logic are unchanged.

## Open and run

1. Open `RIGHTS_AND_POLICES_NP_26.slnx` in Visual Studio 2026.
2. Press F5 with the **http** profile. The app starts on **http://localhost:53208**, the same port as before.
3. To let other computers on the LAN open it, use the **http (LAN)** profile and run `publish-lan.ps1` once as Administrator.

From a terminal:

```powershell
dotnet run --project RIGHTS_AND_POLICES_NP_26 --launch-profile http
```

## What changed, and why

| Before (VS 2015, .NET Framework 4.5.2) | Now (VS 2026, .NET 10) |
|---|---|
| `Rights_And_Polices.sln` + old-style `.csproj` + `packages.config` (MVC 5.2.3, Razor 3.2.3, Microsoft.Net.Compilers 1.0.0) | `RIGHTS_AND_POLICES_NP_26.slnx` + SDK-style `.csproj`; ASP.NET Core MVC is part of .NET 10, so those packages are no longer needed |
| `Global.asax` + `App_Start/RouteConfig.cs` | `Program.cs`, with the same `{controller}/{action}/{id}` route and `Home/Index` as the default |
| `Web.config` `<appSettings>` `ConnectionStringApp` | Setting `AppSettings:ConnectionStringApp`, read through `Models/AppConfig.cs`. The value (with the password) is **not** in `appsettings.json`. Development reads it from `appsettings.Development.json`, which is never published; a server reads it from the environment variable `AppSettings__ConnectionStringApp` (see below) |
| `System.Data.SqlClient` | `Microsoft.Data.SqlClient` 8.0.0, with the same stored procedures and table-valued parameter (`dbo.RP_RIGHTS_ROW_V2`) |
| `System.Web.Script.Serialization.JavaScriptSerializer` | `Models/JavaScriptSerializer.cs`: a drop-in replacement with the same output and the same type mapping, so the API JSON and the JSON stored in SQL Server are byte-for-byte the same |
| `Content/`, `Scripts/` | `wwwroot/Content/`, `wwwroot/Scripts/`, served at the same URLs (`/Content/rp.css`, `/Scripts/rp-app.js`) |
| `Properties/AssemblyInfo.cs` | Assembly attributes in the `.csproj` |

Other details:

* **SQL encryption.** Microsoft.Data.SqlClient encrypts connections by default; the old client did not. When the connection string doesn't mention `Encrypt`, the app keeps the old behaviour, so the same SQL Server accepts it (`SqlSource.ConnectionString`). Add `Encrypt=True;TrustServerCertificate=...` to the setting to turn encryption on.
* **Security package.** `Microsoft.Bcl.Cryptography` is pinned to 10.0.16. Microsoft.Data.SqlClient otherwise pulls in 10.0.15, which has a high-severity advisory (GHSA-jhxf-6qff-p2jg).
* **Namespaces** stay `Rights_And_Polices.*`.
* **Template files removed.** The template's sample pages (Privacy, bootstrap/jquery under `wwwroot/lib`, `site.css`/`site.js`) were removed. The app never used them.
* **Error page.** `Home/Error` is the error page outside Development.
* **Not migrated.** The stray files `D` and `r` (3 bytes each, created by a mistyped command), `bin`/`obj`, and `.vs` were not copied.
* **App_Data.** The JSON files of the earlier file-based versions are not part of the new project; the app never read them.
  Identical copies are still in `D:\PRAISTEEN\Rights_And_Polices\Rights_And_Polices\App_Data`.

## The SQL Server connection string

The connection string holds the database password, so it is kept out of `appsettings.json` and out of the published site.

* **Development** (Visual Studio 2026 F5, `dotnet run`). It is in `appsettings.Development.json`, so F5 works with no
  extra step. The launch profiles set `ASPNETCORE_ENVIRONMENT=Development`, which makes the app read that file. The
  `.csproj` marks the file `CopyToPublishDirectory="Never"`, so a published site never contains it.
  To use a different database on one PC only, without editing the file, User Secrets override it: right-click the
  project and choose **Manage User Secrets**.
* **Server** (IIS or another published copy). Set the environment variable `AppSettings__ConnectionStringApp`, for
  example in the site's `web.config` under `<aspNetCore><environmentVariables>`, or in the application pool.

If the value is missing, the first data request fails with a message that says where to set it.

## Changes after the migration

* **JSON compatibility.** `Models/JavaScriptSerializer.cs` was checked against the real .NET Framework serializer with a
  101-case test, and corrected to match it:
  * large numbers are written as `1E+20`, not `1e+20`;
  * `1e3` is read as a double;
  * empty text is read as null;
  * a plain `"/Date(...)/"` string stays text;
  * `1.7` or `1.0` for a whole number, or `1` for true/false, are refused rather than rounded;
  * `""` for an optional number means "not set".

  The remaining differences are acceptable:
  * non-standard JSON (single quotes, `01`, `NaN`) is refused (the old one accepted it); browsers and SQL Server's `ISJSON` never produce it;
  * a different kind of error is raised internally where both versions already refuse the input;
  * a number-keyed dictionary can be written (the old one threw); the app never writes one.
* **Request bodies** are read asynchronously before each action runs (`DataController.OnActionExecutionAsync`), so a
  slow upload no longer holds a server thread.
* **`publish-lan.ps1`** no longer adds an IIS Express URL reservation (Kestrel doesn't need one) and removes the old one;
  it only opens port 53208 to the local subnet.

## How it was checked

* The build has 0 errors and 0 warnings. `dotnet list package --vulnerable` reports nothing.
* **Read-only API comparison on RBT_APP_BETA.** 33 requests went to the old app and to the new one. 31 returned byte-identical responses, including the 1.9 MB `/Data/Bootstrap`, the directory searches, rights, approvers, and the POSTs that are rejected before anything is saved: the 403 without `X-RP-Client`, 400s for bad bodies, and malformed JSON. The other 2 differ only harmlessly:
  * The home page: the old one had Visual Studio's Browser Link debug script injected.
  * `rp-app.js` is now labelled `text/javascript` rather than `application/javascript`; the bytes are the same.
* **Save paths on test copies.** The old and new apps each ran on their own LocalDB copy built from `Database/*.sql`. Both received the same 25 save and read requests:
  * rights through the TVP bulk save, settings, exceptions, hierarchy combinations;
  * policies, including `< > & ' "`, `₹` and newlines in the text;
  * assignments, approver save and delete, mapping clear, corporate reset, policy delete.

  Every response, and every row written to `T_M_CORPORATE_RIGHTS_V2`, `T_M_RP_POLICY_V2` and `T_M_RP_ACTIVITY_V2`, was identical.
* **Browser.** Overview, Assignments, General Rights and Approvers were checked against RBT_APP_BETA, with no console errors and no failed requests.
