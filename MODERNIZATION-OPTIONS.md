# Modernization options

Date: 2026-12-02

**Status: Options analysis only. No modernization or deployment actions taken.**

This document describes the practical modernization paths for Contoso University.
It is not an approved migration plan, a successful compatibility assessment, or a
deployment recommendation backed by runtime testing. No application code,
dependencies, infrastructure, or deployed resources were changed for this
document.

## Executive summary

Four principal paths are available:

1. Retain the current application and maintain it.
2. Move it to Azure with minimal application changes.
3. Modernize incrementally, allowing legacy and modern components to coexist.
4. Migrate the application to a modern stack in one coordinated release.

These are not mutually exclusive: a Windows-based relocation can precede an
incremental migration. Hosting, database, messaging, and storage choices should be
selected separately rather than treated as one mandatory package.

The [repository README](README.md) already describes an intended destination:
Azure Container Apps, Azure SQL Database, Azure Service Bus, and Azure Blob
Storage. That is a documented direction, not an implemented or validated state.
The options below include both that destination and lower-change alternatives.

## Verified current state

| Area | Observed implementation | Modernization implication |
|---|---|---|
| Runtime and project | [Project file](ContosoUniversity/ContosoUniversity.csproj) targets .NET Framework 4.8 and uses a classic web project | Retaining the runtime retains Windows and legacy build-tool dependencies |
| Web framework | ASP.NET MVC 5.2.9, `System.Web`, Razor views | ASP.NET Core migration requires framework changes, not just a target-framework edit |
| Startup and configuration | [Global application startup](ContosoUniversity/Global.asax.cs), MVC registration, and configuration-file access | Modern hosting requires explicit startup, configuration, and dependency-injection design |
| Data access | EF Core 3.1.32 and SQL Server, declared in [packages.config](ContosoUniversity/packages.config) | This is already EF Core, not EF6; a modern runtime still requires an EF Core upgrade and behavioral verification |
| Messaging | [NotificationService](ContosoUniversity/Services/NotificationService.cs) uses `System.Messaging` and MSMQ | An unchanged application needs a compatible Windows messaging environment |
| Uploads | [CoursesController](ContosoUniversity/Controllers/CoursesController.cs) writes and deletes local files | Multiple instances and ephemeral containers require a durable-storage strategy |
| Frontend assets | Razor views and [System.Web.Optimization bundles](ContosoUniversity/App_Start/BundleConfig.cs) | Existing screens can be retained; a SPA rewrite is not required |
| Build and packaging | Classic project, `packages.config`, explicit assembly references | Migration must address package management, publishing, and native SQL-client assets |

The project file is authoritative for the runtime target. Some existing
documentation says "4.8.2"; the declared target is **4.8**.

The original local assessment
[report](.github/modernize/assessment/reports/report-20261202150241/report.json)
failed with no project results. A subsequent .NET AppCAT assessment completed
successfully and produced a versioned
[modernization report](.github/modernize/assessment/reports/report-20261202145844/report.json):
one project, six issue types, and 25 incidents. Its categories cover static
content, SQL connectivity, Windows authentication, connection-string
configuration, local/network file I/O, and MSMQ. These are automated findings
requiring target-specific interpretation, not a deployment certification.
The separate [security summary](SECURITY-REVIEW.md) remains a partial assessment
with outstanding findings and five skipped checks.

## Option comparison

Effort and risk below are relative judgments, not delivery estimates.

| Option | Application change | Relative effort | Main benefit | Main trade-off |
|---|---|---|---|---|
| 1. Retain and maintain | Dependency, operational, and security maintenance | Lowest initially | Preserves current behavior and hosting model | Windows/platform coupling and legacy dependencies remain |
| 2. Minimal-change Azure move | Deployment/configuration changes; possibly messaging or storage adaptations | Low to medium, depending on retained dependencies | Moves hosting without requiring a full framework migration | Moving to cloud does not itself modernize the application |
| 3. Incremental modernization | Gradual framework and service replacement | Medium to high overall | Smaller changes and staged validation/rollback | Temporary coexistence and routing complexity |
| 4. Coordinated full migration | Framework, infrastructure integrations, and delivery pipeline updated together | Highest upfront | One modern application without a prolonged hybrid period | Broadest regression and cutover exposure |

## Option 1: Retain and maintain

**Approach:** Keep .NET Framework 4.8, MVC 5, IIS, SQL Server, MSMQ, and the current
storage model on a compatible Windows environment.

Potential work, if separately approved:

- Address the documented security findings and review dependency support.
- Maintain supported Windows/IIS and database configurations.
- Establish repeatable builds, backups, restore procedures, and regression tests.
- Add production authentication, authorization, HTTPS, monitoring, and access
  restrictions as appropriate; this repository describes an unauthenticated demo.

**Best fit:** Short-lived demos, stable internal applications, or situations where
immediate functional continuity matters more than portability.

**Limitations:** No cross-platform runtime, no removal of MSMQ/local-file coupling,
and no automatic improvement to application scalability. Remaining on this stack
does not make the reported security findings acceptable.

## Option 2: Move to Azure with minimal application changes

**Approach:** Preserve the framework and most application behavior while changing
the hosting environment. This is a relocation path, not an ASP.NET Core migration.

### Hosting variants

| Candidate | What it preserves | Conditions and constraints |
|---|---|---|
| Azure Windows VM with IIS | Closest match to the current Windows/IIS/MSMQ environment | Validate Windows features, SQL connectivity, identities, durable disks, backup, network access, and queue recovery; the team manages OS/IIS operations |
| Azure App Service on Windows | Managed hosting for compatible .NET Framework web applications | Do not assume the current MSMQ usage works unchanged; messaging, storage, native binaries, and sandbox constraints require validation or adaptation |
| Windows containers on a compatible host | Packages the legacy Windows application and its runtime | Containerization does not remove Windows dependencies; base-image compatibility, MSMQ feasibility, persistence, and patching remain separate questions |
| Managed-instance-style App Service hosting | A candidate for legacy Windows compatibility requirements | Current availability, region, supported Windows features, networking, and MSMQ behavior must be confirmed before selection |

Azure SQL Database and Blob Storage can be adopted separately, but neither is
necessary merely to relocate the web server. SQL Server on a VM or Azure SQL
Managed Instance may be candidates where database compatibility requires them.

**Best fit:** A deadline to leave existing hosting with limited appetite for
framework changes.

**Risks:** Assuming a Windows managed service supports every Windows feature;
losing uploads or queue state during redeployment; and underestimating database
identity/network changes.

**Not an unchanged deployment option:** Linux hosting or Azure Container Apps for
the existing .NET Framework/System.Web application. A compatible runtime migration
is needed before considering that destination.

## Option 3: Incremental modernization

**Approach:** Introduce an ASP.NET Core application on .NET 10 as a candidate
destination and move functionality in bounded slices. Retain MVC/Razor where
appropriate rather than also rewriting the frontend.

Possible sequencing, subject to a separate approved plan:

1. Capture current behavior and establish repeatable build and regression checks.
2. Define routing, identity, configuration, and ownership boundaries between the
   legacy and modern applications.
3. Introduce messaging and storage boundaries so provider changes do not require
   simultaneous changes to every controller.
4. Migrate feature slices such as students, departments, courses, and instructors.
5. Upgrade data access deliberately and retire legacy endpoints once parity is
   demonstrated.

**Coexistence decisions:** Decide which application owns each route and write
operation, how authentication is shared, and how both versions interact with the
database, notifications, and uploads. Avoid incompatible schema changes while
both versions operate. Data rollback is distinct from routing rollback.

**Best fit:** Continued operation during migration, staged investment, and a
preference for smaller releases with focused validation.

**Risks:** Duplicate hosting costs, temporary integration layers, split
observability, and accidental differences in validation or data handling. For a
small application, coexistence machinery can cost more than a coordinated port.

## Option 4: Coordinated full migration

**Approach:** Port the web application and replace incompatible integrations
together, then cut over after end-to-end validation.

A candidate stack matching the README's direction is:

- ASP.NET Core MVC on .NET 10, retaining existing user journeys and Razor views
  where practical.
- A compatible supported EF Core release and SQL Server provider.
- Azure SQL Database, subject to database compatibility and migration checks.
- Azure Service Bus for messaging and Azure Blob Storage for teaching materials.
- Linux containers on Azure Container Apps, or another suitable modern host.
- Managed identity, externalized configuration, centralized logging, and a
  repeatable deployment pipeline.

**Best fit:** A bounded application, strong regression coverage, an acceptable
cutover window, and a desire to avoid prolonged dual operation.

**Risks:** Simultaneous changes across MVC behavior, database queries, messaging,
files, and deployment. Existing model, route, validation, concurrency, and
serialization behavior must be verified, not assumed portable.

## Hosting choices after a modern runtime migration

| Host | Suitable when | Main consideration |
|---|---|---|
| Azure App Service | A conventional web application needs managed hosting without a container platform requirement | Often simpler operationally; validate scaling and background-work needs |
| Azure Container Apps | Container deployment, managed scaling, and the documented repository destination are priorities | Externalize state; account for database connections, polling, startup, and minimum-replica requirements |
| Azure Kubernetes Service | An existing Kubernetes platform or concrete orchestration requirements justify it | Highest platform-management complexity of these managed web-hosting choices |
| VM or existing infrastructure | Hosting continuity or organizational constraints outweigh managed-service benefits | Runtime modernization does not require an immediate Azure move |

Microservices, a SPA, Kubernetes, and a complete business-logic rewrite are
optional architecture choices, not prerequisites for modernizing this app.

## Cross-cutting decisions and prerequisites

| Area | Decision required before implementation |
|---|---|
| Runtime | Confirm the target release, support lifecycle, SDK/build environment, and dependency compatibility; .NET 10 is a candidate, not an approved target |
| MVC and assets | Map `System.Web` APIs, action results, model binding, validation, filters, routes, Razor helpers, static files, and bundling to the destination |
| Database | Preserve relationships, inheritance mapping, concurrency behavior, and query semantics; define production schema migration, backup, cutover, and rollback procedures rather than relying on demo startup initialization |
| Messaging | Decide whether notifications are competing-consumer messages or per-user/broadcast events; replacing MSMQ with a queue or topic is not automatically behavior-equivalent |
| Delivery guarantees | Define retries, idempotency, dead-letter handling, and how database commits relate to notification delivery |
| Uploads | Define access control, validation, size limits, naming, content types, retention, and deletion; migrate existing files and references without orphaning content |
| Identity and secrets | Choose authentication/authorization, least-privilege service access, managed identity where supported, and external secret management |
| Operations | Define telemetry, health/readiness checks, network access, capacity, recovery, deployment strategy, and ownership |
| Security | Resolve or explicitly track the existing findings and complete skipped coverage; modernization alone does not remediate them |

## Validation expectations for any selected path

Before calling a migration complete, a separately authorized execution phase
should demonstrate:

- A repeatable build and deployment on the selected target.
- Student, course, instructor, and department CRUD parity, including validation,
  search, pagination, assignments, and concurrency handling.
- Correct notification creation, delivery, display, and failure handling.
- Correct upload, retrieval, replacement, deletion, and access restrictions.
- Preservation of existing database data and stored teaching materials.
- Appropriate production identity, permissions, secrets, and observability.
- Tested backup/restore and rollback procedures that account for persisted data,
  not only application binaries.

No such migration validation was performed for this document. No schedule,
cost, service SKU, or capacity estimate is asserted.

## Suggested selection

- **Maintain the demo with minimal investment:** Option 1.
- **Exit current hosting quickly:** Option 2, starting with the closest compatible
  Windows environment and explicitly checking MSMQ requirements.
- **Modernize while reducing individual release risk:** Option 3.
- **Reach the README's destination in one bounded project:** Option 4, provided
  regression coverage and cutover/rollback arrangements justify it.

For long-term modernization, compare Options 3 and 4 after a successful
compatibility assessment and behavior baseline. Do not select AKS, microservices,
or a frontend rewrite without a requirement that warrants the added complexity.

**Disposition: Options documented only. No option selected, no migration started,
and no remediation or deployment performed.**
