#Requires -Version 5.1
<#
.SYNOPSIS
Prepares Windows Server 2022 IIS for the Contoso University demo.
.DESCRIPTION
Run in elevated, 64-bit Windows PowerShell 5.1 on the IIS server.
Optionally copies an existing Visual Studio Folder publish. Does not install SQL
Server, Visual Studio, or Web Deploy. Does not change the source Web.config.
SQL provisioning uses the caller's Windows credentials and supports local SQL
Server service instances only. Existing databases and uploaded files are retained.
.EXAMPLE
.\scripts\Publish-LocalIis.ps1 -SqlInstance '.\SQLEXPRESS'
.EXAMPLE
.\scripts\Publish-LocalIis.ps1 -PublishedPath 'C:\Publish\ContosoUniversity' -SqlInstance '.\SQLEXPRESS'
.EXAMPLE
.\scripts\Publish-LocalIis.ps1 -SqlInstance '.\SQLEXPRESS' -InitializeDatabase -TestSite
#>
[CmdletBinding()]
param(
    [ValidateNotNullOrEmpty()]
    [string]$SiteName = 'ContosoUniversity',

    [ValidateNotNullOrEmpty()]
    [string]$PhysicalPath = 'C:\inetpub\ContosoUniversity',

    [ValidateRange(1, 65535)]
    [int]$Port = 8080,

    [string]$PublishedPath,

    [ValidateNotNullOrEmpty()]
    [string]$SqlInstance = '.\SQLEXPRESS',

    [ValidateNotNullOrEmpty()]
    [ValidateLength(1, 128)]
    [string]$DatabaseName = 'ContosoUniversityNoAuthEFCore',

    [switch]$InitializeDatabase,

    [switch]$TestSite
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Set-PublishedConfiguration {
    param([string]$ConfigPath, [string]$Instance, [string]$Database)

    $connection = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
    $connection['Data Source'] = $Instance
    $connection['Initial Catalog'] = $Database
    $connection['Integrated Security'] = $true
    $connection['MultipleActiveResultSets'] = $true

    $config = New-Object System.Xml.XmlDocument
    $config.PreserveWhitespace = $true
    $config.Load($ConfigPath)
    $entry = $config.SelectSingleNode("/configuration/connectionStrings/add[@name='DefaultConnection']")
    $compilation = $config.SelectSingleNode('/configuration/system.web/compilation')
    $queue = $config.SelectSingleNode("/configuration/appSettings/add[@key='NotificationQueuePath']")
    if ($null -eq $entry -or $null -eq $compilation -or $null -eq $queue) {
        throw 'The published Web.config does not have the expected Contoso University settings.'
    }

    $entry.SetAttribute('connectionString', $connection.ConnectionString)
    $compilation.SetAttribute('debug', 'false')
    $queue.SetAttribute('value', '.\Private$\ContosoUniversityNotifications')
    $config.Save($ConfigPath)
}

function Initialize-LocalDatabase {
    param([string]$Instance, [string]$Database, [string]$PoolName)

    $connectionString = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
    $connectionString['Data Source'] = $Instance
    $connectionString['Initial Catalog'] = 'master'
    $connectionString['Integrated Security'] = $true
    $connectionString['Connect Timeout'] = 15
    $connection = New-Object System.Data.SqlClient.SqlConnection $connectionString.ConnectionString

    $databaseIdentifier = '[' + $Database.Replace(']', ']]') + ']'
    $databaseLiteral = "N'" + $Database.Replace("'", "''") + "'"
    $account = 'IIS APPPOOL\' + $PoolName
    $accountIdentifier = '[' + $account.Replace(']', ']]') + ']'
    $accountLiteral = "N'" + $account.Replace("'", "''") + "'"
    $command = $connection.CreateCommand()
    $command.CommandTimeout = 120
    $command.CommandText = @"
IF DB_ID($databaseLiteral) IS NULL
    CREATE DATABASE $databaseIdentifier;
"@
    try {
        $connection.Open()
        [void]$command.ExecuteNonQuery()
        $command.CommandText = @"
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = $accountLiteral)
    CREATE LOGIN $accountIdentifier FROM WINDOWS;
USE $databaseIdentifier;
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = $accountLiteral)
    CREATE USER $accountIdentifier FOR LOGIN $accountIdentifier;
IF IS_ROLEMEMBER(N'db_owner', $accountLiteral) <> 1
    ALTER ROLE [db_owner] ADD MEMBER $accountIdentifier;
"@
        [void]$command.ExecuteNonQuery()
    }
    finally {
        $command.Dispose()
        $connection.Dispose()
    }
}

function Grant-DirectoryAccess {
    param([string]$Path, [string]$Account, [string]$Rights)

    & "$env:SystemRoot\System32\icacls.exe" $Path /grant "${Account}:(OI)(CI)$Rights"
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to grant $Rights access to '$Path'."
    }
}

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal $identity
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this script from Windows PowerShell opened with Run as administrator.'
}
if ($PSVersionTable.PSEdition -ne 'Desktop' -or -not [Environment]::Is64BitProcess) {
    throw 'Use 64-bit Windows PowerShell 5.1 (powershell.exe), not PowerShell 7 or x86 PowerShell.'
}
if ($SiteName -match '[\\/:*?"<>|\[\]]') {
    throw 'SiteName must also be a valid application pool name without path or wildcard characters.'
}
if ([string]::IsNullOrWhiteSpace($DatabaseName)) {
    throw 'DatabaseName cannot be blank.'
}
if ($SqlInstance -match '(?i)\(localdb\)') {
    throw 'Use a SQL Server service instance, not LocalDB, for IIS.'
}
if ($InitializeDatabase) {
    $serverName = ($SqlInstance -split '\\', 2)[0]
    if ($serverName -notin @('.', '(local)', 'localhost', $env:COMPUTERNAME)) {
        throw '-InitializeDatabase supports only local SQL instances. Remote SQL requires a domain service identity and DBA-managed permissions.'
    }
}

$PhysicalPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($PhysicalPath)
$repositoryPath = Split-Path -Parent $PSScriptRoot
$repositoryPrefix = $repositoryPath.TrimEnd('\') + '\'
if ($PhysicalPath.TrimEnd('\') -eq [IO.Path]::GetPathRoot($PhysicalPath).TrimEnd('\') -or
    $PhysicalPath.TrimEnd('\') -eq $repositoryPath -or
    $PhysicalPath.StartsWith($repositoryPrefix, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'PhysicalPath must be a dedicated deployment directory outside the repository, not a drive root.'
}
if ($PublishedPath) {
    $PublishedPath = (Resolve-Path -LiteralPath $PublishedPath).ProviderPath.TrimEnd('\')
    $destination = $PhysicalPath.TrimEnd('\')
    if ($PublishedPath -eq $destination -or
        $PublishedPath.StartsWith($destination + '\', [StringComparison]::OrdinalIgnoreCase) -or
        $destination.StartsWith($PublishedPath + '\', [StringComparison]::OrdinalIgnoreCase) -or
        $PublishedPath -eq $repositoryPath -or
        $PublishedPath.StartsWith($repositoryPrefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'PublishedPath must be a separate Folder publish outside the repository and deployment directory.'
    }
    if (-not (Test-Path -LiteralPath (Join-Path $PublishedPath 'Web.config') -PathType Leaf) -or
        -not (Test-Path -LiteralPath (Join-Path $PublishedPath 'bin\ContosoUniversity.dll') -PathType Leaf)) {
        throw 'PublishedPath must contain a VS Folder publish, including Web.config and bin\ContosoUniversity.dll.'
    }
}

Import-Module ServerManager
$features = Install-WindowsFeature -Name Web-Server, Web-Static-Content, Web-Asp-Net45,
    Web-Net-Ext45, Web-ISAPI-Ext, Web-ISAPI-Filter, Web-Mgmt-Console, Web-Scripting-Tools, MSMQ-Server
if (-not $features.Success) {
    throw 'Windows feature installation did not succeed.'
}
if ($features.RestartNeeded -eq 'Yes') {
    throw 'Windows features require a restart. Restart the server, then rerun this script.'
}
Import-Module WebAdministration

$poolPath = 'IIS:\AppPools\' + $SiteName
$site = Get-Website | Where-Object { $_.Name -eq $SiteName }
if ($site -and
    ([Environment]::ExpandEnvironmentVariables($site.PhysicalPath).TrimEnd('\') -ne $PhysicalPath.TrimEnd('\') -or
     $site.ApplicationPool -ne $SiteName)) {
    throw "Existing site '$SiteName' has a different path or application pool. Choose a new SiteName or correct it manually."
}
$bindingInformation = '*:{0}:' -f $Port
if ($site) {
    $bindings = @(Get-WebBinding -Name $SiteName)
    if (-not ($bindings | Where-Object { $_.protocol -eq 'http' -and $_.bindingInformation -eq $bindingInformation })) {
        throw "Existing site '$SiteName' does not have the expected HTTP binding $bindingInformation."
    }
}
$otherSites = @(Get-Website | Where-Object { $_.Name -ne $SiteName })
foreach ($otherSite in $otherSites) {
    if (Get-WebBinding -Name $otherSite.Name -Protocol http |
        Where-Object { ($_.bindingInformation -split ':')[-2] -eq [string]$Port }) {
        throw "Port $Port is already used by IIS site '$($otherSite.Name)'. Choose another -Port."
    }
}
if (($otherSites | Where-Object { $_.ApplicationPool -eq $SiteName }) -or
    (Get-WebApplication | Where-Object { $_.ApplicationPool -eq $SiteName })) {
    throw "Application pool '$SiteName' is shared. Use a dedicated SiteName and pool."
}

[void](New-Item -ItemType Directory -Path $PhysicalPath -Force)
if (-not (Test-Path -LiteralPath $poolPath)) {
    [void](New-WebAppPool -Name $SiteName)
}
Set-ItemProperty -LiteralPath $poolPath -Name managedRuntimeVersion -Value 'v4.0'
Set-ItemProperty -LiteralPath $poolPath -Name managedPipelineMode -Value 'Integrated'
Set-ItemProperty -LiteralPath $poolPath -Name processModel.identityType -Value 4
if (-not $site) {
    [void](New-Website -Name $SiteName -PhysicalPath $PhysicalPath -ApplicationPool $SiteName -Port $Port)
}
if ((Get-Website -Name $SiteName).State -ne 'Stopped') {
    Stop-Website -Name $SiteName
}
if ((Get-WebAppPoolState -Name $SiteName).Value -ne 'Stopped') {
    Stop-WebAppPool -Name $SiteName
    $deadline = (Get-Date).AddSeconds(30)
    while ((Get-WebAppPoolState -Name $SiteName).Value -ne 'Stopped') {
        if ((Get-Date) -gt $deadline) {
            throw "Timed out stopping pool '$SiteName'. The site remains stopped."
        }
        Start-Sleep -Milliseconds 250
    }
}
Write-Host 'The dedicated site and pool are stopped during deployment. Errors leave them stopped for investigation.'

if ($PublishedPath) {
    Get-ChildItem -LiteralPath $PublishedPath -Force | Copy-Item -Destination $PhysicalPath -Recurse -Force
}
$configPath = Join-Path $PhysicalPath 'Web.config'
if (Test-Path -LiteralPath $configPath -PathType Leaf) {
    Set-PublishedConfiguration -ConfigPath $configPath -Instance $SqlInstance -Database $DatabaseName
}
else {
    Write-Warning "No published application found. Publish from VS to '$PhysicalPath', then rerun this script before browsing."
}

$account = 'IIS AppPool\' + $SiteName
Grant-DirectoryAccess -Path $PhysicalPath -Account $account -Rights RX
$uploadsPath = Join-Path $PhysicalPath 'Uploads'
[void](New-Item -ItemType Directory -Path (Join-Path $uploadsPath 'TeachingMaterials') -Force)
Grant-DirectoryAccess -Path $uploadsPath -Account $account -Rights M

Set-WebConfigurationProperty -PSPath 'MACHINE/WEBROOT/APPHOST' -Location $SiteName `
    -Filter 'system.webServer/security/authentication/anonymousAuthentication' -Name enabled -Value $true
Set-WebConfigurationProperty -PSPath 'MACHINE/WEBROOT/APPHOST' -Location $SiteName `
    -Filter 'system.webServer/security/authentication/anonymousAuthentication' -Name userName -Value ''

Start-Service -Name MSMQ
Add-Type -AssemblyName System.Messaging
$queuePath = '.\Private$\ContosoUniversityNotifications'
if ([System.Messaging.MessageQueue]::Exists($queuePath)) {
    $queue = New-Object System.Messaging.MessageQueue $queuePath
}
else {
    $queue = [System.Messaging.MessageQueue]::Create($queuePath, $false)
}
try {
    if ($queue.Transactional) {
        throw "Queue '$queuePath' is transactional; this application requires a non-transactional queue. No queue was deleted."
    }
    $rights = [System.Messaging.MessageQueueAccessRights]::WriteMessage -bor
        [System.Messaging.MessageQueueAccessRights]::PeekMessage -bor
        [System.Messaging.MessageQueueAccessRights]::ReceiveMessage -bor
        [System.Messaging.MessageQueueAccessRights]::GetQueueProperties
    $queue.SetPermissions($account, $rights, [System.Messaging.AccessControlEntryType]::Set)
}
finally {
    $queue.Dispose()
}

if ($InitializeDatabase) {
    Write-Host "Provisioning '$DatabaseName' on '$SqlInstance' using your Windows credentials."
    Initialize-LocalDatabase -Instance $SqlInstance -Database $DatabaseName -PoolName $SiteName
}
else {
    Write-Warning "SQL has NOT been checked or provisioned. After installing local SQL Server, rerun with -SqlInstance '$SqlInstance' -InitializeDatabase."
}

if ((Test-Path -LiteralPath $configPath -PathType Leaf) -and
    (Test-Path -LiteralPath (Join-Path $PhysicalPath 'bin\ContosoUniversity.dll') -PathType Leaf)) {
    Start-WebAppPool -Name $SiteName
    Start-Website -Name $SiteName
    $url = 'http://localhost:{0}/' -f $Port
    if ($TestSite) {
        $response = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 120
        Write-Host "HTTP verification passed: $($response.StatusCode) $url"
    }
    else {
        Write-Warning "HTTP readiness has NOT been checked. The app requires working SQL access. Test with -TestSite once SQL is ready."
    }
    Write-Host "IIS configured: $url"
}
elseif ($TestSite) {
    throw 'Cannot test HTTP: the published application is missing. Publish it, then rerun.'
}
Write-Host 'No firewall rules or HTTPS bindings were changed. This configures an unauthenticated demo, not a production deployment.'
