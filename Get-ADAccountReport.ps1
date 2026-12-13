<#
.SYNOPSIS
    Reports on Active Directory accounts and group membership, and exports the results to CSV.

.DESCRIPTION
    Collects four reports from Active Directory and writes each one to its own CSV file:

        EnabledAccounts.csv    every enabled user account
        DisabledAccounts.csv   every disabled user account
        StalePasswords.csv     enabled accounts whose password is older than -PasswordAgeDays
        GroupMembers.csv       members of the group passed to -GroupName (only when it is supplied)

    The script is read-only. It never changes an account, a password or a group.

.PARAMETER PasswordAgeDays
    Number of days after which a password counts as old. Default is 90.

.PARAMETER GroupName
    SamAccountName of the group to list members for. Optional.

.PARAMETER OutputFolder
    Folder the CSV files are written to. Created if it does not exist.
    Default is an 'ad-report' folder inside the current directory.

.PARAMETER Server
    Optional domain controller to query. Default is whichever one Windows picks
    for the current domain.

.EXAMPLE
    .\Get-ADAccountReport.ps1 -PasswordAgeDays 60

    Writes the reports to .\ad-report and treats passwords older than 60 days as stale.

.EXAMPLE
    .\Get-ADAccountReport.ps1 -GroupName 'SG-Platform-Admins' -OutputFolder C:\Reports

    Also writes GroupMembers.csv for SG-Platform-Admins.

.NOTES
    Requires the ActiveDirectory PowerShell module (RSAT-AD-PowerShell) and an
    account that is allowed to read AD. No credentials are stored in this script:
    it runs as whoever starts it.
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 3650)]
    [int]$PasswordAgeDays = 90,

    [string]$GroupName,

    [ValidateNotNullOrEmpty()]
    [string]$OutputFolder = (Join-Path -Path (Get-Location) -ChildPath 'ad-report'),

    [string]$Server
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Write-Report {
    param(
        [Parameter(Mandatory)]
        [string]$FileName,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Rows
    )

    $path = Join-Path -Path $OutputFolder -ChildPath $FileName
    $Rows | Export-Csv -Path $path -NoTypeInformation -Encoding UTF8
    Write-Host ('{0,-22} {1,5} row(s)  {2}' -f $FileName, $Rows.Count, $path)
}

function Select-AccountFields {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Account
    )

    $Account | Select-Object `
        @{ Name = 'SamAccountName'; Expression = { $_.SamAccountName } },
        @{ Name = 'DisplayName';    Expression = { $_.Name } },
        @{ Name = 'Email';          Expression = { $_.mail } },
        @{ Name = 'LastLogonDate';  Expression = { $_.LastLogonDate } },
        @{ Name = 'PasswordLastSet'; Expression = { $_.PasswordLastSet } },
        @{ Name = 'Description';    Expression = { $_.Description } }
}

if (-not (Get-Module -ListAvailable -Name ActiveDirectory)) {
    throw 'The ActiveDirectory module was not found. Install RSAT-AD-PowerShell, or run this on a machine that can reach a domain controller.'
}

Import-Module -Name ActiveDirectory

if (-not (Test-Path -Path $OutputFolder)) {
    New-Item -Path $OutputFolder -ItemType Directory -Force | Out-Null
}

# Pass -Server to every AD cmdlet only when the caller set one.
$adParameters = @{}
if ($Server) {
    $adParameters['Server'] = $Server
}

Write-Host 'Reading user accounts...'
$userProperties = @('Enabled', 'PasswordLastSet', 'LastLogonDate', 'mail', 'Description')
$allUsers = Get-ADUser -Filter * -Properties $userProperties @adParameters

$enabledUsers = @($allUsers | Where-Object { $_.Enabled } | Sort-Object SamAccountName)
$disabledUsers = @($allUsers | Where-Object { -not $_.Enabled } | Sort-Object SamAccountName)

$cutoff = (Get-Date).AddDays(-$PasswordAgeDays)
$staleUsers = @(
    $enabledUsers |
        Where-Object { $_.PasswordLastSet -and $_.PasswordLastSet -lt $cutoff } |
        Sort-Object PasswordLastSet
)

$staleRows = @(
    $staleUsers | ForEach-Object {
        $age = [int]((Get-Date) - $_.PasswordLastSet).TotalDays
        [pscustomobject]@{
            SamAccountName  = $_.SamAccountName
            DisplayName     = $_.Name
            Email           = $_.mail
            PasswordLastSet = $_.PasswordLastSet
            PasswordAgeDays = $age
            Description     = $_.Description
        }
    }
)

Write-Report -FileName 'EnabledAccounts.csv'  -Rows @(Select-AccountFields -Account $enabledUsers)
Write-Report -FileName 'DisabledAccounts.csv' -Rows @(Select-AccountFields -Account $disabledUsers)
Write-Report -FileName 'StalePasswords.csv'   -Rows $staleRows

if ($GroupName) {
    Write-Host "Reading members of group '$GroupName'..."

    try {
        $group = Get-ADGroup -Identity $GroupName -Properties Description @adParameters
    }
    catch {
        throw "Could not read group '$GroupName': $($_.Exception.Message)"
    }

    $memberRows = @(
        Get-ADGroupMember -Identity $group -Recursive @adParameters |
            ForEach-Object {
                [pscustomobject]@{
                    Group          = $group.SamAccountName
                    SamAccountName = $_.SamAccountName
                    DisplayName    = $_.Name
                    ObjectClass    = $_.objectClass
                }
            } |
            Sort-Object ObjectClass, SamAccountName
    )

    Write-Report -FileName 'GroupMembers.csv' -Rows $memberRows
}

Write-Host ''
Write-Host 'Summary'
Write-Host ('  Enabled accounts          : {0}' -f $enabledUsers.Count)
Write-Host ('  Disabled accounts         : {0}' -f $disabledUsers.Count)
Write-Host ('  Passwords older than {0,3} days: {1}' -f $PasswordAgeDays, $staleRows.Count)
if ($GroupName) {
    Write-Host ('  Members of {0,-14}: {1}' -f $GroupName, $memberRows.Count)
}
