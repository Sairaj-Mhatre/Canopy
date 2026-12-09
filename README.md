<div align="center">

# 🌳 Canopy

**Active Directory Health & Inventory Assessment**

A PowerShell-based tool that performs a parallel, automated inventory of an entire AD forest and consolidates every finding into a single, self-contained HTML report.

![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?logo=powershell&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-Windows%20Server%20%2F%20RSAT-0078D6?logo=windows&logoColor=white)
![Status](https://img.shields.io/badge/Status-Active-brightgreen)
![License](https://img.shields.io/badge/License-Internal-lightgrey)

</div>

---

## 📢 Recent Updates

> Keep this section at the top of the file. Add a new entry each time a feature, fix, or new tool is added to the Canopy suite — newest first.

### v1.0 — July 2026
- **Fixed:** Domain Details reporting on the *Domains* tab — Domain Controller count, Parent Domain, Child Domain, Domain Functional Level, and the Default Computer/User Containers now populate reliably for every domain instead of intermittently showing `0` or `Not collected`.
- **Fixed:** The *Active Directory Trusts* subsection on the *Forest* tab now always renders. When a forest has no configured trusts, the report shows an explicit **"No trusts configured"** message instead of silently omitting the section.

### v0.01 — April 2026
- 🎉 Initial internal release of Canopy.
- Forest, Domain, Domain Controller, Security, Hardware/Software, Directory Structure & Policies, DHCP, and DNS reporting tabs.
- Parallelized discovery jobs across all Domain Controllers in the forest.
- Single self-contained HTML report output with a Metadata tab for execution context.

<!--
  TEMPLATE — copy this block for your next entry:

  ### vX.X — Month Year
  - **Added:** ...
  - **Changed:** ...
  - **Fixed:** ...
  - **Removed:** ...
-->

---

## 📖 Overview

Canopy is a PowerShell-based Active Directory assessment script. It performs a parallel, automated inventory of an entire AD forest — collecting data from every Domain Controller, domain, DNS server, DHCP server, and AD replication topology — and consolidates all findings into a single, self-contained HTML report.

It's designed to be dropped onto a Domain Controller or a management workstation with RSAT installed, run with minimal setup, and produce a shareable report with no external dependencies.

## ✨ What the Script Does

- Discovers the entire AD forest structure: domains, domain controllers, sites, trusts, and schema version.
- Runs DCDiag across all DCs to surface replication, DNS, sysvol, and service health issues.
- Inventories user and computer accounts with security flag breakdowns (password never expires, reversible encryption, etc.).
- Audits Tier 0 privileged group memberships (Domain Admins, Schema Admins, Enterprise Admins, and 10 others).
- Checks all GPOs for unlinked, disabled, or empty configurations and performs RSOP analysis per DC.
- Queries hardware details (RAM, CPU, disk, BIOS) and installed software on every DC.
- Validates NTP configuration, DNS health, AD backup recency, Print Spooler service state, and latest installed hotfix per DC.
- Audits DHCP server settings, scope configurations, failover, exclusions, and DNS integration.
- Reviews password policy (default and fine-grained) and OU structure.

## 🎯 Key Use Cases

| Use Case | Description |
|---|---|
| **Pre-engagement / kickoff assessment** | Rapid baseline view of an AD environment before a project begins. |
| **Health check** | Periodic (monthly/quarterly) automated audit of AD hygiene. |
| **Security review** | Identify privileged group sprawl, stale accounts, GPO gaps, and backup status. |
| **Migration preparation** | Understand domain functional levels, trust configurations, and FSMO placement before a migration or upgrade. |
| **Incident response support** | Quickly collect DC and AD state data during or after a security incident. |

---

## ✅ Requirements

### Supported Operating Systems
Designed to run on a Windows-based Domain Controller or a management workstation with RSAT installed. Explicitly validated on:
- Windows 10 Build 19044 (21H2)
- Windows 10 Build 19045 (22H2)

### PowerShell
- **Minimum:** Windows PowerShell 5.1
- **Recommended:** PowerShell 5.1 on Windows Server 2019 / 2022
- **Execution Policy:** Must permit running unsigned or locally signed scripts (`Set-ExecutionPolicy RemoteSigned` or `Bypass`)

### Required Windows Features & RSAT Modules

| Module / Feature | Purpose | Install Command |
|---|---|---|
| ActiveDirectory (RSAT) | `Get-ADDomain`, `Get-ADUser`, `Get-ADGroup` | `Add-WindowsFeature RSAT-AD-PowerShell` |
| GroupPolicy (RSAT) | `Get-GPOReport`, `Get-GPResultantSetOfPolicy` | `Add-WindowsFeature GPMC` |
| DnsServer (RSAT) | `Get-DnsServer`, `Get-DnsServerResourceRecord` | `Add-WindowsFeature RSAT-DNS-Server` |
| DhcpServer (RSAT) | `Get-DhcpServerInDC`, `Get-DhcpServerv4Scope` | `Add-WindowsFeature RSAT-DHCP` |
| SMB / CimInstance (built-in) | `Get-SmbServerConfiguration`, Win32 queries | Included with Windows |

### Command-Line Tools Required (must be in system `PATH`)
`dcdiag.exe` · `repadmin.exe` · `setspn.exe` · `w32tm.exe` · `net.exe` · `systeminfo.exe`

### Network & Connectivity
The script collects data from all Domain Controllers in the forest via remote calls:

| Service / Protocol | Required Ports |
|---|---|
| WinRM | TCP 5985 (HTTP) / 5986 (HTTPS)* |
| SMB | TCP 445 |
| CIM / WMI | TCP 135 + dynamic RPC ports |
| DNS | UDP/TCP 53* |
| LDAP & Global Catalog | TCP 389 (LDAP), TCP 3268 (GC) |

### Account Privileges
- **Domain Admins** group membership in all domains of the forest, **OR**
- Delegated read access to Active Directory (`Get-AD*` cmdlets) plus local administrator rights on each DC for remote hardware/software queries
- Read access to the SYSVOL share on all DCs
- Read rights to DHCP server configuration (DHCP Administrators or Domain Admins)
- Rights to run `dcdiag`, `repadmin`, and `setspn` against the forest

> **Note:** Running the script as a Domain Admin is the simplest path. Least-privilege delegation is possible but requires careful RSAT and WMI ACL configuration on each DC.

---

## 🚀 Getting Started

1. Copy `Canopy_Script.ps1` to a Domain Controller or a management workstation with RSAT installed.
2. Confirm the account running the script meets the [privilege requirements](#account-privileges) above.
3. Set the execution policy if needed:
   ```powershell
   Set-ExecutionPolicy RemoteSigned -Scope Process
   ```
4. Run the script:
   ```powershell
   .\Canopy_Script.ps1
   ```
5. Follow the on-screen menu to choose an execution mode (see below).

### Script Parameters

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-Clear` | Switch | (absent) | Deletes all previously collected Discovery XML files before running a fresh inventory. |
| `-JobTimeout` | Integer | 180 seconds | Maximum time to wait for each parallel discovery job before moving on. |

### Execution Modes

On launch, the script presents a three-option menu:

1. **Run Inventory & Generate Report** — Collects all data from AD, DCs, DHCP, and DNS, and generates the HTML report. Default if no input is given.
2. **Only Collect Inventory Files** — Runs the discovery phase and saves XML files to the Discovery folder without generating the report. Useful for staged collection across multiple sessions.
3. **Process Collected Inventory Files & Generate Report** — Skips discovery and processes previously saved XML files to produce the report. Useful when re-running the report after a partial collection.

### Output

| Item | Path |
|---|---|
| Working directory | `C:\Temp\Canopy\` |
| Discovery files (XML) | `C:\Temp\Canopy\Discovery\` |
| HTML Report | `C:\Temp\Canopy\Canopy_Report_<yyyy-MM-dd-hh-mm>.htm` |
| Log file | `C:\Temp\Canopy\Canopy.log` |

---

## 📊 Report Contents

The HTML report is organized into navigation tabs:

| Tab | Highlights |
|---|---|
| **Forest** | Forest overview, functional level, global catalogs, recycle bin status, sites, duplicate SPNs, and Active Directory Trusts |
| **Domains** | Domain details, SYSVOL content, user & computer accounts, Tier 0 group membership, GPOs |
| **Domain Controllers** | DC summary, NTP configuration, replication health, DNS servers, DCDiag results |
| **Security** | AD backups, Print Spooler status, latest hotfix, security GPO analysis (RSOP), user rights assignments |
| **Hardware / Software** | Per-DC hardware overview and installed software inventory with CVE lookup links |
| **Directory Structure & Policies** | Schema version, sites/subnets/site links, password policies, group & OU structure |
| **DHCP** | Registered servers, server settings, failover, scopes, exclusions, audit log configuration |
| **DNS** | Server security settings, response rate limiting, zone inventory, conditional forwarders |

👀 A sample report generated from a lab forest is in [`samples/`](./samples/Canopy_Sample_Report.htm) (download and open in a browser).

📄 For the full field-by-field breakdown of every tab and subsection, see the **[Canopy Tool Reference Document](./docs/Canopy_Tool_Reference_Document_v1_0.docx)**.

---

## 🧰 Canopy Suite of Tools

Canopy is intended to grow into a small suite of AD assessment tools. As new tools are added to this repository, list them here:

| Tool | Description | Status |
|---|---|---|
| `Canopy_Script.ps1` | Forest/domain/DC health & inventory assessment | ✅ Active |
| _(add future tools here)_ | | 🔜 Planned |

---

## 🤝 Contributing

Internal contributions are welcome. Before submitting a change:
- Test against a lab forest before running against production.
- Update the **Recent Updates** section at the top of this README with a dated entry.
- If your change affects report fields, tabs, parameters, or requirements, update the [Tool Reference Document](./docs/Canopy_Tool_Reference_Document_v1_0.docx) as well.

## 👥 Authors

**Atharva Dalvi & Sairaj Mhatre**

## 📄 Classification

Internal use only.
