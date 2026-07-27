# Exchange Admin Scripts

Small, read-first PowerShell utilities for auditing an on-premises Microsoft Exchange organization.

Every script in this repository defaults to reporting. Anything that changes state is opt-in behind an explicit `-Apply` switch.

---

## Show-RemotePowerShellStatus.ps1

Read-only summary of who can open an Exchange PowerShell session.

`RemotePowerShellEnabled` is the per-account gate that decides whether a user may connect to Exchange via remote PowerShell at all. It is enabled by default on every user account, which means most organizations are carrying hundreds of accounts — service accounts, disabled users, contractors, legacy Internet Information Services (IIS) identities — that hold the access and have no use for it.

The gate is not a permission grant. Setting it to `$false` blocks the session; it removes no Active Directory rights, assigns no Exchange roles, and does not disable the account. Actual administrative capability still comes from Exchange role-based access control (RBAC) management role group membership.

### Usage

Run from the Exchange Management Shell, or from a remote PowerShell session imported against an Exchange server.

```powershell
# Summary counts, then every account still enabled
.\Show-RemotePowerShellStatus.ps1

# Summary counts only
.\Show-RemotePowerShellStatus.ps1 -CountOnly
```

### Sample output

```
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

Revoke a single account:

```powershell
Set-User -Identity "<UserIdentity>" -RemotePowerShellEnabled $false
```

Before revoking in bulk, confirm the account your own session is connected as is excluded — otherwise the run ends your session and you are left restoring access through the locally loaded Exchange snap-in.

---

## Requirements

| Item | Requirement |
|---|---|
| Host shell | Exchange Management Shell (EMS), or a Windows PowerShell session with an imported remote PowerShell session to an Exchange server |
| PowerShell | Windows PowerShell 3.0 or later; 5.1 is the version shipped with and supported by the EMS |
| PowerShell 7.x | **Not supported** for the on-premises EMS — the module depends on the .NET Framework and will not load under .NET Core |
| Exchange | Exchange Server 2013 or later, on-premises |
| Permissions | Any account able to run `Get-User`; the View-Only Organization Management role group is sufficient, no write permission needed |

Connecting without the EMS installed locally:

```powershell
$cred = Get-Credential
$s = New-PSSession -ConfigurationName Microsoft.Exchange `
       -ConnectionUri http://<ServerFQDN>/PowerShell/ `
       -Authentication Kerberos -Credential $cred
Import-PSSession $s -DisableNameChecking
```

The `ConnectionUri` uses `http`, not `https` — the session payload is encrypted by the Kerberos token, so a second layer of transport encryption is unnecessary.

Exchange Online exposes the equivalent state as `EXOModuleEnabled`. Its value always mirrors `RemotePowerShellEnabled`, and the OPATH `-Filter` parameter on `Get-User` still requires the `RemotePowerShellEnabled` property name — so the filter in this script works against Exchange Online unchanged, though the account population differs.

---

## License

MIT
