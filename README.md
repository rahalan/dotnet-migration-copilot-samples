# DotNet Migration Copilot Samples

## Samples:

- [ContosoUniversity](https://github.com/Azure-Samples/dotnet-migration-copilot-samples/tree/main/ContosoUniversity): This is a university management application built on .NET Framework 4.8 with traditional Windows infrastructure dependencies and runs on on-premises Windows-based hosting. After migration, the app will run on Azure Container Apps and leverage Azure SQL Database for data persistence, Azure Service Bus for reliable messaging and notifications, and Azure Blob Storage for teaching material file uploads, replacing the current MSMQ and local file system dependencies with cloud-native Azure services.

## Building ContosoUniversity locally

Use Visual Studio 2019 (not Visual Studio Code) with the **ASP.NET and web development** workload and the **.NET Framework 4.8 targeting pack** installed. Open `ContosoUniversity\ContosoUniversity.sln`, restore NuGet packages, and rebuild the solution. Packages must be restored into `ContosoUniversity\packages`, matching the project's assembly hint paths.

The build copies Bootstrap CSS and source maps from the restored Bootstrap NuGet
package into the project's `Content` directory. These generated files are not
committed. NuGet restore alone does not populate that directory; build before
publishing, and do not select "skip building" for a fresh clone.

If startup fails at `Database.EnsureCreated()` with a missing `Microsoft.Bcl.HashCode` assembly, check that `Microsoft.Bcl.HashCode.dll` is present in `ContosoUniversity\bin`. The package entry in `packages.config` alone does not copy the DLL: the project also needs an assembly reference with **Copy Local** enabled. This reference is included in the project.

## Publishing to IIS on Windows Server 2022

Run [scripts\Publish-LocalIis.ps1](scripts/Publish-LocalIis.ps1) on the IIS server
in **64-bit Windows PowerShell 5.1**, opened with **Run as administrator**.
It enables the ASP.NET 4.x IIS role services and MSMQ, creates a dedicated website
and application pool, configures anonymous access using the pool identity, and
grants read access to the site and Modify access to its uploads directory. It
pre-creates the non-transactional notification queue with application-pool access.
Windows feature installation may require installation media or a restart; the
script reports failures and never restarts the server automatically.

### Prepare IIS now, without SQL Server

From the repository root:

```powershell
.\scripts\Publish-LocalIis.ps1 -SqlInstance '.\SQLEXPRESS'
```

Defaults are site/pool `ContosoUniversity`, directory
`C:\inetpub\ContosoUniversity`, port `8080`, and database
`ContosoUniversityNoAuthEFCore`. Override them with `-SiteName`, `-PhysicalPath`,
`-Port`, and `-DatabaseName`. The SQL instance defaults to `.\SQLEXPRESS`.
The instance does not need to exist yet. SQL Server is **not installed or
contacted** unless `-InitializeDatabase` is supplied. The application cannot
serve requests successfully until SQL is available and permissions are granted.
LocalDB is not supported by this setup.

### Publish the application

In Visual Studio 2019, restore packages, build, then right-click the
**ContosoUniversity project > Publish > Folder** (or **Custom > File System**).
Use **Release** and publish to `C:\Publish\ContosoUniversity`, outside the clone.
Then run:

```powershell
.\scripts\Publish-LocalIis.ps1 `
    -PublishedPath 'C:\Publish\ContosoUniversity' `
    -SqlInstance '.\SQLEXPRESS'
```

Alternatively, publish directly to `C:\inetpub\ContosoUniversity` and rerun the
script without `-PublishedPath`. Stop the site's dedicated application pool
before publishing directly if files are locked.

The script changes only the **deployed** `Web.config`: SQL connection string,
`debug="false"`, and the local notification queue path. Rerun after each publish
so the source LocalDB connection string is not left deployed. The script does
not build the project, delete destination files, or change the source config.
It stops the dedicated site/pool during deployment; errors leave them stopped.
Existing databases, queue messages, and destination-only uploads are retained;
files present in the publish output overwrite matching destination files.

### Once SQL Server is installed

Install a local SQL Server service instance (for example, SQL Server Express,
not LocalDB). Run the following as a Windows user with SQL permissions to create
databases/logins and grant database roles, typically a SQL sysadmin:

```powershell
.\scripts\Publish-LocalIis.ps1 `
    -SqlInstance '.\SQLEXPRESS' `
    -InitializeDatabase `
    -TestSite
```

For a default SQL instance use `-SqlInstance '.'`. Keep any custom site, path,
port, or database arguments consistent across invocations.

`-InitializeDatabase` creates the database and application-pool Windows
login/user if absent and grants `db_owner` for this demo's schema initialization.
Database creation completes in a separate SQL batch before permission setup
switches to that database. If an older script reported "Database ... does not
exist" during initialization, use the updated script and rerun the same command;
no database deletion or republish is needed.
The app creates its tables and seeds sample data on first startup. The script
does not migrate existing schemas or install SQL tooling. For production,
provision the schema separately and reduce the app's database permissions.
Remote SQL requires a separately configured domain service identity and
DBA-managed permissions; automatic database provisioning supports local instances
only.

`-TestSite` makes a real request to `http://localhost:8080/` (or your chosen port)
and fails if the request fails. Without it, IIS configuration does not imply
application readiness. After SQL is ready, also test CRUD operations,
notifications, and teaching-material uploads in the browser.

No Web Deploy or ASP.NET Core Hosting Bundle is required. No firewall rules,
HTTPS certificates, or production authentication are configured. This is an
unauthenticated demo: configure HTTPS, access restrictions, and an appropriate
firewall rule before exposing it beyond the server.

### SQL client native-library startup errors

The project explicitly includes the SQL client's native SNI libraries in web
publishes. Copying these files into the build's `bin` folder alone does not make
the classic web publishing pipeline include them.

If IIS reports `Unable to load DLL 'Microsoft.Data.SqlClient.SNI.x64.dll'`, verify
that `C:\inetpub\ContosoUniversity\bin\Microsoft.Data.SqlClient.SNI.x64.dll` exists
(or the corresponding x86 DLL for a 32-bit pool). With the updated project,
restore packages, rebuild and publish in VS, then rerun the deployment script
with `-PublishedPath` to copy the new output before using `-TestSite`. Existing
databases do not need to be recreated.

If the DLL is present but Windows still cannot load it, check its native
dependencies, including the Microsoft Visual C++ Redistributable appropriate
to the SQL client version and application-pool architecture.
