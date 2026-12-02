#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$tokens = $null
$parseErrors = $null
$scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'Publish-LocalIis.ps1'
$ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) {
    throw "Cannot parse setup script: $($parseErrors[0].Message)"
}
$initializer = $ast.Find({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
        $node.Name -eq 'Initialize-LocalDatabase'
}, $false)
if ($null -eq $initializer) {
    throw 'Initialize-LocalDatabase was not found.'
}
. ([scriptblock]::Create($initializer.Extent.Text))

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) {
        throw $Message
    }
}

function New-Object {
    param(
        [Parameter(Position = 0)][string]$TypeName,
        [Parameter(Position = 1)][object[]]$ArgumentList
    )
    if ($TypeName -eq 'System.Data.SqlClient.SqlConnection') {
        return $script:connection
    }
    Microsoft.PowerShell.Utility\New-Object @PSBoundParameters
}

function Reset-SqlState {
    param([bool]$DatabaseExists = $false, [int]$FailBatch = 0)

    $script:state = @{
        DatabaseExists = $DatabaseExists
        CreationCount = 0
        Batches = [System.Collections.Generic.List[string]]::new()
        FailBatch = $FailBatch
        CommandDisposed = $false
        ConnectionDisposed = $false
    }
    $script:command = [pscustomobject]@{ CommandText = ''; CommandTimeout = 0 }
    $script:command | Add-Member ScriptMethod ExecuteNonQuery {
        $sql = $this.CommandText
        $script:state.Batches.Add($sql)
        if ($script:state.Batches.Count -eq $script:state.FailBatch) {
            throw 'Simulated SQL failure.'
        }
        # Model SQL Server compiling USE before executing CREATE DATABASE.
        if ($sql -match '\bUSE\b' -and -not $script:state.DatabaseExists) {
            throw 'Database does not exist when the batch is compiled.'
        }
        if ($sql -match 'CREATE DATABASE' -and -not $script:state.DatabaseExists) {
            $script:state.DatabaseExists = $true
            $script:state.CreationCount++
        }
        return 0
    }
    $script:command | Add-Member ScriptMethod Dispose { $script:state.CommandDisposed = $true }
    $script:connection = [pscustomobject]@{}
    $script:connection | Add-Member ScriptMethod CreateCommand { return $script:command }
    $script:connection | Add-Member ScriptMethod Open {}
    $script:connection | Add-Member ScriptMethod Dispose { $script:state.ConnectionDisposed = $true }
}

Reset-SqlState
Initialize-LocalDatabase -Instance '.\SQLEXPRESS' -Database "College's ] Demo" -PoolName 'ContosoUniversity'
Assert-True ($state.DatabaseExists -and $state.CreationCount -eq 1) 'Fresh database was not created.'
Assert-True ($state.Batches.Count -eq 2) 'Creation and permissions must execute in separate batches.'
Assert-True ($state.Batches[0] -notmatch '\bUSE\b') 'Creation batch cannot reference the new database with USE.'
Assert-True ($state.Batches[1] -match 'CREATE USER' -and $state.Batches[1] -match 'ALTER ROLE') 'Permissions were not provisioned.'
Assert-True ($state.Batches[0].Contains("DB_ID(N'College''s ] Demo')")) 'Database literal was not escaped.'
Assert-True ($state.Batches[1].Contains("USE [College's ]] Demo]")) 'Database identifier was not escaped.'
Assert-True ($state.CommandDisposed -and $state.ConnectionDisposed) 'SQL resources were not disposed.'
Write-Output 'PASS: fresh database creation precedes permission setup, including escaped database names.'

Reset-SqlState -DatabaseExists $true
Initialize-LocalDatabase -Instance '.\SQLEXPRESS' -Database 'ExistingDemo' -PoolName 'ContosoUniversity'
Assert-True ($state.CreationCount -eq 0 -and $state.Batches.Count -eq 2) 'Existing database was not preserved.'
Write-Output 'PASS: initialization also provisions permissions for an existing database.'

foreach ($failedBatch in @(1, 2)) {
    Reset-SqlState -FailBatch $failedBatch
    $failed = $false
    try {
        Initialize-LocalDatabase -Instance '.\SQLEXPRESS' -Database 'Demo' -PoolName 'ContosoUniversity'
    }
    catch {
        if ($_.Exception.Message -notlike '*Simulated SQL failure*') {
            throw
        }
        $failed = $true
    }
    Assert-True $failed "SQL failure in batch $failedBatch was suppressed."
    Assert-True ($state.Batches.Count -eq $failedBatch) 'SQL execution continued after a failed batch.'
    Assert-True ($state.CommandDisposed -and $state.ConnectionDisposed) 'SQL resources leaked on failure.'
}
Write-Output 'PASS: creation/permission failures propagate, stop execution, and dispose resources.'
