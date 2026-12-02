# DotNet Migration Copilot Samples

## Samples:

- [ContosoUniversity](https://github.com/Azure-Samples/dotnet-migration-copilot-samples/tree/main/ContosoUniversity): This is a university management application built on .NET Framework 4.8 with traditional Windows infrastructure dependencies and runs on on-premises Windows-based hosting. After migration, the app will run on Azure Container Apps and leverage Azure SQL Database for data persistence, Azure Service Bus for reliable messaging and notifications, and Azure Blob Storage for teaching material file uploads, replacing the current MSMQ and local file system dependencies with cloud-native Azure services.

## Building ContosoUniversity locally

Use Visual Studio 2019 (not Visual Studio Code) with the **ASP.NET and web development** workload and the **.NET Framework 4.8 targeting pack** installed. Open `ContosoUniversity\ContosoUniversity.sln`, restore NuGet packages, and rebuild the solution. Packages must be restored into `ContosoUniversity\packages`, matching the project's assembly hint paths.

If startup fails at `Database.EnsureCreated()` with a missing `Microsoft.Bcl.HashCode` assembly, check that `Microsoft.Bcl.HashCode.dll` is present in `ContosoUniversity\bin`. The package entry in `packages.config` alone does not copy the DLL: the project also needs an assembly reference with **Copy Local** enabled. This reference is included in the project.
