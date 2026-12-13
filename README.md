# active-directory-report

A read-only PowerShell script that reports on Active Directory accounts and group membership and writes each report to CSV.

I wrote this because the first thing I want when I open a new domain is a picture of it: who is enabled, who is disabled, whose password has been sitting unchanged for a year, and who is actually in a privileged group. Getting that by hand in ADUC is slow and easy to get wrong, and CSV is what audit and asset teams ask for anyway.

## What it does

The script writes four files to the output folder:

| File | Contents |
| --- | --- |
| `EnabledAccounts.csv` | every enabled user account, with display name, email, last logon and password last set |
| `DisabledAccounts.csv` | every disabled user account, same columns |
| `StalePasswords.csv` | enabled accounts whose password is older than `-PasswordAgeDays`, with the age in days |
| `GroupMembers.csv` | members of the group passed to `-GroupName`, including nested members (written only when you pass a group) |

It prints a short summary at the end so you can see the counts without opening the files.

The script only reads. It never changes an account, a password or a group.

## Requirements

- Windows PowerShell 5.1 or PowerShell 7
- The `ActiveDirectory` module (`Install-WindowsFeature RSAT-AD-PowerShell`, or the RSAT tools on a workstation)
- An account that can read AD. The script runs as whoever starts it, so no credentials are stored anywhere in it.

## Usage

```powershell
# Default: reports on every account, passwords older than 90 days count as stale
.\Get-ADAccountReport.ps1

# Treat anything older than 60 days as stale, and list the members of one group
.\Get-ADAccountReport.ps1 -PasswordAgeDays 60 -GroupName 'SG-Platform-Admins'

# Write somewhere specific and query a particular domain controller
.\Get-ADAccountReport.ps1 -OutputFolder C:\Reports\ad -Server dc01.example.com
```

For the full parameter list:

```powershell
Get-Help .\Get-ADAccountReport.ps1 -Full
```

## Parameters

| Parameter | Default | Meaning |
| --- | --- | --- |
| `-PasswordAgeDays` | `90` | Age in days after which a password is reported as stale |
| `-GroupName` | none | SamAccountName of a group to list members for. Omit it and `GroupMembers.csv` is skipped |
| `-OutputFolder` | `.\ad-report` | Folder the CSVs are written to. Created if missing |
| `-Server` | the domain's own DC | Domain controller to query |

## Notes on how it is built

- `$ErrorActionPreference = 'Stop'` and `Set-StrictMode -Version Latest` so a failure stops the run instead of half-writing reports.
- The `-Server` value is splatted into each AD cmdlet rather than written into every call, so the parameter stays optional.
- Password age is calculated once against a single cutoff timestamp, so every row in a run uses the same reference point.
- `Export-Csv -NoTypeInformation -Encoding UTF8` keeps the output usable in Excel and in any tool that reads UTF-8.

## What I learned

- The AD module is much easier to reason about when you pull the properties you need once (`-Properties`) and then filter in PowerShell, rather than making one query per report.
- Password age is not the same as password expiry. An account with a very old password may still be compliant with a fine-grained policy, so the report says "older than N days" rather than "non-compliant".
- Group membership is recursive in real domains. `Get-ADGroupMember -Recursive` is the honest answer to "who is in this group", and it is also the slower one.
- Small choices matter for a report someone else has to use: stable column names, one file per question, and a summary line so nobody has to count rows.
