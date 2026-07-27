# Exchange Admin Scripts

Small, read-first PowerShell utilities for auditing a Microsoft Exchange organization — Exchange Online or on-premises.

Every script in this repository defaults to reporting. Anything that changes state is opt-in behind an explicit `-Apply` switch.

---

## Show-RemotePowerShellStatus.ps1

Read-only summary of who can open an Exchange PowerShell session. Runs against **Exchange Online or on-premises Exchange** and picks the right property name for you.

### The flag has two names

Exchange Online calls it `EXOModuleEnabled`. On-premises Exchange calls it `RemotePowerShellEnabled`. Microsoft renamed it in the cloud after REST API connections replaced the remote PowerShell (RPS) protocol in October 2023, and [documents that the two values are always the same](https://learn.microsoft.com/powershell/exchange/disable-access-to-exchange-online-powershell).

Only one of the two exists on any given object, and grouping by a property that isn't there silently buckets every account under a blank name. So the script probes one object, uses whichever name it finds, and prints which one it chose:

```
Reporting on: EXOModuleEnabled
```

One deliberate exception: the detail listing filters on `RemotePowerShellEnabled` even in Exchange Online. `EXOModuleEnabled` is not available to use with the `-Filter` parameter on `Get-User`, and `-Filter` is evaluated server-side in OPATH — so the older name is the correct one to filter on in both environments. That is not an oversight.

### Why bother turning it off

The gate is enabled by default on every account, which means most organizations are carrying hundreds — service accounts, disabled users, contractors, legacy Internet Information Services (IIS) identities — that hold the access and have no use for it.

The gate is not a permission grant. Setting it to `$false` blocks the session; it removes no Active Directory rights, assigns no Exchange roles, and does not disable the account. Actual administrative capability still comes from Exchange role-based access control (RBAC) management role group membership.

### Usage

Exchange Online — `Connect-ExchangeOnline` first. On-premises — run from the Exchange Management Shell, or from a remote PowerShell session imported against an Exchange server.

```powershell
# Summary counts, then every account still enabled
.\Show-RemotePowerShellStatus.ps1

# Summary counts only
.\Show-RemotePowerShellStatus.ps1 -CountOnly
```

### Sample output

```
Reporting on: EXOModuleEnabled

Enabled Count
------- -----
False    1091
True       16

Accounts still enabled:

Name                               RecipientType
----                               -------------
AdminAccount01                     User
Exchange Online-ApplicationAccount User
SystemMailbox{...}                 UserMailbox
```

### Why `-ResultSize Unlimited` matters

A bare `Get-User` returns only the first 1000 objects and prints a warning. In an organization of any size, grouping that truncated set produces counts that look authoritative and are not — the totals simply add up to 1000. This script passes `-ResultSize Unlimited` on every call so the numbers are real.

### Reading the results

Accounts that legitimately keep the access:

- Named administrator accounts that actually run Exchange cmdlets
- `Exchange Online-ApplicationAccount` in a hybrid deployment
- Arbitration, system, and health mailboxes under `Microsoft Exchange System Objects`

Accounts worth questioning:

- Anything under a disabled-users organizational unit
- Legacy IIS identities (`IUSR_*`, `IWAM_*`) and `krbtgt`
- Service accounts that have no Exchange automation
- Contractor and consultant accounts past the end of an engagement
- Ordinary end users, who as a class have no reason to hold it

### Remediating

Revoke a single account — Exchange Online:

```powershell
Set-User -Identity "<UserIdentity>" -EXOModuleEnabled $false
```

On-premises Exchange:

```powershell
Set-User -Identity "<UserIdentity>" -RemotePowerShellEnabled $false
```

Before revoking in bulk, confirm the account your own session is connected as is excluded. Microsoft's own guidance is blunt about this — name your admins explicitly:

```powershell
Get-User | Where-Object {$_.UserPrincipalName -ne 'admin1@contoso.onmicrosoft.com'} |
    Set-User -EXOModuleEnabled $false
```

Lock yourself out of Exchange Online and the recovery is creating a new admin account in the Microsoft 365 admin center to restore your own access. On-premises, you are left restoring access through the locally loaded Exchange snap-in. Allow 15–20 minutes for a change to take effect before testing a connection.

---

## Requirements

### Exchange Online

| Item | Requirement |
|---|---|
| Host shell | Exchange Online PowerShell — `Install-Module ExchangeOnlineManagement`, then `Connect-ExchangeOnline` |
| PowerShell | Every module version is supported in Windows PowerShell 5.1. On PowerShell 7 the floor tracks the module — 3.10.0+ needs 7.6.0+, 3.5.0–3.9.2 need 7.4.0+, 3.0.0–3.4.0 need 7.2.0+ |
| Permissions | Organization Management or Recipient Management, or the Exchange Administrator role; read-only is enough for this script |

### On-premises Exchange

| Item | Requirement |
|---|---|
| Host shell | Exchange Management Shell (EMS), or a Windows PowerShell session with an imported remote PowerShell session to an Exchange server |
| PowerShell | Windows PowerShell 3.0 or later; 5.1 is the version shipped with and supported by the EMS |
| PowerShell 7.x | **Not supported** for the on-premises EMS — the module depends on the .NET Framework and will not load under .NET Core |
| Exchange | Exchange Server 2013 or later, on-premises |
| Permissions | Any account able to run `Get-User`; the View-Only Organization Management role group is sufficient, no write permission needed |

Connecting on-premises without the EMS installed locally:

```powershell
$cred = Get-Credential
$s = New-PSSession -ConfigurationName Microsoft.Exchange `
       -ConnectionUri http://<ServerFQDN>/PowerShell/ `
       -Authentication Kerberos -Credential $cred
Import-PSSession $s -DisableNameChecking
```

The `ConnectionUri` uses `http`, not `https` — the session payload is encrypted by the Kerberos token, so a second layer of transport encryption is unnecessary.

Note that the account population differs sharply between the two environments: on-premises `Get-User` returns every Active Directory user object, including system and service identities, while Exchange Online returns cloud accounts only.

---

## License

MIT
