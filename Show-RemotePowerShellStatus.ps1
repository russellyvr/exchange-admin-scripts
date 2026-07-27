#Requires -Version 3.0

<#
.SYNOPSIS
    Read-only audit of who can open an Exchange PowerShell session - works
    against Exchange Online or an on-premises Exchange organization.

.DESCRIPTION
    Reports how many accounts hold the PowerShell access flag, then lists
    every account that still has it set to $true.

    The flag has two names for the same value. Exchange Online calls it
    EXOModuleEnabled; on-premises Exchange calls it RemotePowerShellEnabled.
    Microsoft renamed it in the cloud after REST API connections replaced the
    remote PowerShell (RPS) protocol in October 2023, and documents that the
    two property values are always the same. This script probes for
    EXOModuleEnabled and falls back to RemotePowerShellEnabled, so the same
    run works in either environment and tells you which name it used.

    Either way it is the per-account gate controlling whether a user may open
    an Exchange PowerShell session. It is enabled by default on every account,
    so most organizations carry hundreds holding access they never use.

    The flag is an access gate, not a permission grant. Setting it to $false
    blocks the session but removes no Active Directory rights, assigns no
    Exchange roles, and does not disable the account. Actual administrative
    capability comes from Exchange role-based access control (RBAC)
    management role group membership.

    This script makes no changes of any kind.

.PARAMETER CountOnly
    Prints the summary counts and skips the per-account listing. Useful when
    the enabled set is large and only the trend matters.

.EXAMPLE
    .\Show-RemotePowerShellStatus.ps1

    Prints the enabled/disabled summary, followed by every account still
    enabled, sorted by name.

.EXAMPLE
    .\Show-RemotePowerShellStatus.ps1 -CountOnly

    Prints the summary counts only.

.EXAMPLE
    .\Show-RemotePowerShellStatus.ps1 | Out-File .\rps-audit.txt

    Captures the full report to a text file for a change record.

.INPUTS
    None. This script does not accept pipeline input.

.OUTPUTS
    Formatted console tables. No objects are emitted for downstream
    consumption; the Format-Table calls are terminal by design.

.NOTES
    REQUIREMENTS - EXCHANGE ONLINE
    -----------------------------
    Host shell   : Exchange Online PowerShell.

                     Install-Module ExchangeOnlineManagement
                     Connect-ExchangeOnline

    PowerShell   : Every version of the ExchangeOnlineManagement module is
                   supported in Windows PowerShell 5.1. On PowerShell 7 the
                   floor tracks the module - 3.10.0 or later needs 7.6.0+,
                   3.5.0 to 3.9.2 need 7.4.0+, 3.0.0 to 3.4.0 need 7.2.0+.

    Permissions  : Organization Management or Recipient Management, or the
                   Exchange Administrator role. Read-only is enough for this
                   script; no write permission is needed.

    REQUIREMENTS - ON-PREMISES EXCHANGE
    -----------------------------------
    Host shell   : Exchange Management Shell (EMS) on an Exchange server,
                   OR a Windows PowerShell session with an imported remote
                   PowerShell session to an Exchange server:

                     $cred = Get-Credential
                     $s = New-PSSession -ConfigurationName Microsoft.Exchange `
                            -ConnectionUri http://<ServerFQDN>/PowerShell/ `
                            -Authentication Kerberos -Credential $cred
                     Import-PSSession $s -DisableNameChecking

    PowerShell   : Windows PowerShell 3.0 or later. Windows PowerShell 5.1
                   is the version shipped with, and supported by, the
                   Exchange Management Shell.

                   PowerShell 7.x is NOT supported for the on-premises
                   Exchange Management Shell. The EMS module depends on the
                   .NET Framework and will not load under .NET Core.

    Exchange     : Exchange Server 2013 or later, on-premises.

    Permissions  : Any account able to run Get-User. The View-Only
                   Organization Management role group is sufficient; no
                   write permission is needed.

    WHY THE -Filter STRING KEEPS THE OLD NAME
    -----------------------------------------
    Microsoft documents that EXOModuleEnabled is not available to use with
    the -Filter parameter on Get-User, while RemotePowerShellEnabled is, and
    that the two values are always the same. -Filter is evaluated server-side
    in OPATH, so the detail listing below deliberately keeps the older
    property name regardless of which name the summary reports. It resolves
    correctly in both environments.

    WHY -ResultSize Unlimited
    -------------------------
    A bare Get-User returns only the first 1000 objects and emits a warning.
    Grouping that truncated set produces counts that look authoritative but
    simply sum to 1000. Every Get-User call below passes -ResultSize
    Unlimited so the totals reflect the real directory.

    Author  : Russell Adams
    License : MIT
    Version : 1.1.0
#>

# CmdletBinding gives the script the common parameters (-Verbose, -Debug,
# -ErrorAction and so on) without having to declare them individually.
[CmdletBinding()]
param(
    # Switch parameters default to $false when omitted, so the full listing
    # is the default behaviour and -CountOnly is the opt-in short form.
    [switch] $CountOnly
)

# 'Continue' rather than 'Stop': a single unreadable directory object should
# surface as a non-terminating error and let the audit finish, rather than
# aborting the whole report. Nothing here writes, so there is no partial-
# change risk in continuing.
$ErrorActionPreference = 'Continue'

# -------------------------------------------------------------------------
# Pre-flight
# -------------------------------------------------------------------------
# Get-User only exists once the Exchange cmdlets are loaded. Testing for the
# command is the cheapest reliable way to confirm the host shell is an
# Exchange Management Shell (or has an imported remote session), and it
# produces a clear message instead of the generic "term is not recognized"
# error that would otherwise appear a few lines later.
#
# -ErrorAction SilentlyContinue suppresses the CommandNotFoundException so
# the if-statement can evaluate the $null result itself.
if (-not (Get-Command Get-User -ErrorAction SilentlyContinue)) {
    throw 'Get-User not found. Run Connect-ExchangeOnline for Exchange Online, or open the Exchange Management Shell (or import a remote PowerShell session to an Exchange server) for on-premises, then run this script again.'
}

# -------------------------------------------------------------------------
# Which name does this environment use?
# -------------------------------------------------------------------------
# Exchange Online renamed the flag to EXOModuleEnabled; on-premises Exchange
# still calls it RemotePowerShellEnabled. Microsoft documents that the two
# values are always the same, so either name gives the same answer -- but only
# one of them EXISTS on any given object, and grouping by a property that
# isn't there silently buckets every account under a blank name.
#
# Probing one object is cheaper and more honest than guessing from the shell
# type. -ResultSize 1 keeps the probe to a single round trip.
$probe = Get-User -ResultSize 1

if (-not $probe) {
    throw 'Get-User returned no objects. Confirm the connection is live and the account can read directory objects.'
}

$flagProperty =
    if ($probe.PSObject.Properties.Name -contains 'EXOModuleEnabled') {
        'EXOModuleEnabled'
    } else {
        'RemotePowerShellEnabled'
    }

Write-Host ''
Write-Host "Reporting on: $flagProperty" -ForegroundColor Cyan

# -------------------------------------------------------------------------
# Summary - enabled vs disabled counts
# -------------------------------------------------------------------------
# Pipeline stages, in order:
#
#   Get-User -ResultSize Unlimited
#       Retrieves every user object in the organization. Without
#       -ResultSize the cmdlet silently caps at 1000 (see .NOTES).
#
#   Group-Object $flagProperty
#       Buckets the accounts into True and False groups, using whichever
#       property name this environment exposes. Group-Object returns
#       GroupInfo objects whose .Name holds the property value that defined
#       the bucket -- here, the string "True" or "False".
#
#   Select-Object @{n='Enabled';e={$_.Name}}, Count
#       Renames GroupInfo.Name to 'Enabled' via a calculated property, so
#       the column header reads as the flag state rather than an account
#       name. Count passes through unchanged.
#
#   Sort-Object Enabled
#       Orders False before True, keeping the output stable between runs.
#
#   Format-Table -AutoSize
#       Sizes columns to content. Format-* must be last in a pipeline; its
#       output is display formatting, not reusable objects.
Get-User -ResultSize Unlimited |
    Group-Object $flagProperty |
    Select-Object @{ n = 'Enabled'; e = { $_.Name } }, Count |
    Sort-Object Enabled |
    Format-Table -AutoSize

# Early exit for the summary-only case. 'return' leaves the script scope
# without touching the exit code, so a caller checking $? or $LASTEXITCODE
# sees a clean run.
if ($CountOnly) { return }

# -------------------------------------------------------------------------
# Detail - accounts that still hold the access
# -------------------------------------------------------------------------
# The -Filter parameter uses OPATH syntax and is evaluated server-side, so
# only the enabled accounts cross the wire. This is materially faster than
# retrieving every user and filtering locally with Where-Object.
#
# The property name here stays RemotePowerShellEnabled even when the summary
# above reported EXOModuleEnabled. Microsoft documents that EXOModuleEnabled
# is not available to use with -Filter on Get-User, and that the two values
# are always the same -- so the older name is the correct one to filter on in
# both environments. This is not an oversight; do not "fix" it.
#
# The filter string is SINGLE-QUOTED deliberately. Single quotes stop
# PowerShell from expanding $true into the literal string "True" before the
# cmdlet sees it; the OPATH parser needs the $true token intact. Switching
# these to double quotes silently breaks the filter.
#
# RecipientType is included because it separates real mailboxes from
# User objects, disabled accounts, and system objects at a glance.
Write-Host 'Accounts still enabled:' -ForegroundColor Yellow
Get-User -ResultSize Unlimited -Filter 'RemotePowerShellEnabled -eq $true' |
    Sort-Object Name |
    Format-Table Name, RecipientType -AutoSize
