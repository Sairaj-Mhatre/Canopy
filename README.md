<div align="center">

<h1>Canopy</h1>

<p><strong>Active Directory Health and Inventory Assessment</strong></p>

<p>
A PowerShell tool that performs a parallel, automated inventory of an entire Active Directory forest<br>
and consolidates every finding into a single, self-contained HTML report.
</p>

![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?logo=powershell&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-Windows%20Server%20%2F%20RSAT-0078D6?logo=windows&logoColor=white)
![Version](https://img.shields.io/badge/Version-1.0-2ea44f)
![License](https://img.shields.io/badge/License-Internal-lightgrey)

<br>

<img src="docs/images/forest.png" alt="Canopy report - Forest tab" width="900">

</div>

---

## Table of Contents

- [Recent Updates](#recent-updates)
- [Overview](#overview)
- [Key Use Cases](#key-use-cases)
- [Report Preview](#report-preview)
- [Requirements](#requirements)
- [Getting Started](#getting-started)
- [Report Contents](#report-contents)
- [Repository Layout](#repository-layout)
- [Canopy Suite of Tools](#canopy-suite-of-tools)
- [Contributing](#contributing)
- [Authors](#authors)
- [Classification](#classification)

---

## Recent Updates

> Newest entries first. Add a new entry each time a feature, fix, or new tool is added to the Canopy suite.

### v1.0 - July 2026

- **Fixed:** Domain Details reporting on the *Domains* tab. Domain Controller count, Parent Domain, Child Domain, Domain Functional Level, and the Default Computer/User Containers now populate reliably for every domain instead of intermittently showing `0` or `Not collected`.
- **Fixed:** The *Active Directory Trusts* subsection on the *Forest* tab now always renders. When a forest has no configured trusts, the report shows an explicit "No trusts configured" message instead of silently omitting the section.

### v0.01 - April 2026

- Initial internal release of Canopy.
- Forest, Domain, Domain Controller, Security, Hardware/Software, Directory Structure and Policies, DHCP, and DNS reporting tabs.
- Parallelized discovery jobs across all Domain Controllers in the forest.
- Single self-contained HTML report output with a Metadata tab for execution context.

<!--
  TEMPLATE - copy this block for your next entry:

  ### vX.X - Month Year
  - **Added:** ...
  - **Changed:** ...
  - **Fixed:** ...
  - **Removed:** ...
-->

---

## Overview

Canopy is a PowerShell-based Active Directory assessment script. It collects data from every Domain Controller, domain, DNS server, DHCP server, and replication link in the forest, then consolidates all findings into one self-contained HTML report.

It is designed to be copied onto a Domain Controller or a management workstation with RSAT installed, run with minimal setup, and produce a shareable report with no external dependencies.

### What the script does

- Discovers the forest structure: domains, domain controllers, sites, trusts, and schema version.
- Runs DCDiag across all DCs to surface replication, DNS, SYSVOL, and service health issues.
- Inventories user and computer accounts with security flag breakdowns (password never expires, reversible encryption, and others).
- Audits Tier 0 privileged group membership (Domain Admins, Schema Admins, Enterprise Admins, and 10 others).
- Checks all GPOs for unlinked, disabled, or empty configurations and performs RSOP analysis per DC.
- Queries hardware details (RAM, CPU, disk, BIOS) and installed software on every DC.
- Validates NTP configuration, DNS health, AD backup recency, Print Spooler service state, and latest installed hotfix per DC.
- Audits DHCP server settings, scope configuration, failover, exclusions, and DNS integration.
- Reviews password policy (default and fine-grained) and OU structure.

---

## Key Use Cases

| Use Case | Description |
|---|---|
| **Pre-engagement assessment** | Rapid baseline view of an AD environment before a project begins. |
| **Health check** | Periodic (monthly or quarterly) automated audit of AD hygiene. |
| **Security review** | Identify privileged group sprawl, stale accounts, GPO gaps, and backup status. |
| **Migration preparation** | Understand functional levels, trust configuration, and FSMO placement before a migration or upgrade. |
| **Incident response support** | Quickly collect DC and AD state data during or after a security incident. |

---

## Report Preview

The screenshots below were taken from a report generated against a lab forest. The full sample is available at [`samples/Canopy_Sample_Report.htm`](samples/Canopy_Sample_Report.htm); download it and open it in any browser.

Findings are color-coded (green for healthy, red for items that need attention), every table has a copy button, and the report includes a light/dark theme toggle.

### Forest

Forest overview, functional level, global catalogs, Recycle Bin status, sites, duplicate SPNs, and trusts.

<img src="docs/images/forest.png" alt="Forest tab" width="900">

### Domains

Domain details, SYSVOL content, user and computer account statistics, Tier 0 group membership, and GPO analysis.

<img src="docs/images/domains.png" alt="Domains tab" width="900">

### Domain Controllers

DC summary, NTP configuration, replication health, DNS servers, and DCDiag results.

<img src="docs/images/domain-controllers.png" alt="Domain Controllers tab" width="900">

### Security

AD backup recency, Print Spooler status, latest hotfix, security GPO analysis (RSOP), and user rights assignments. Shown here in dark mode.

<img src="docs/images/security-dark.png" alt="Security tab in dark mode" width="900">

### Hardware and Software

Per-DC hardware overview and installed software inventory with CVE lookup links.

<img src="docs/images/hardware-software.png" alt="Hardware and Software tab" width="900">

### Directory Structure and Policies

Schema version, sites, subnets and site links, password policies, and group and OU structure.

<img src="docs/images/directory-structure.png" alt="Directory Structure and Policies tab" width="900">

### DHCP

Registered servers, server settings, failover, scopes, exclusions, and audit log configuration.

<img src="docs/images/dhcp.png" alt="DHCP tab" width="900">

### DNS

Server security settings, response rate limiting, zone inventory, and conditional forwarders.

<img src="docs/images/dns.png" alt="DNS tab" width="900">

---

## Requirements

### Supported operating systems

Canopy is designed to run on a Windows-based Domain Controller or a management workstation with RSAT installed. Explicitly validated on:

- Windows 10 Build 19044 (21H2)
- Windows 10 Build 19045 (22H2)

### PowerShell

| Item | Requirement |
|---|---|
| Minimum version | Windows PowerShell 5.1 |
| Recommended | PowerShell 5.1 on Windows Server 2019 / 2022 |
| Execution policy | Must permit running unsigned or locally signed scripts (`RemoteSigned` or `Bypass`) |

### Required Windows features and RSAT modules

| Module / Feature | Purpose | Install Command |
|---|---|---|
| ActiveDirectory (RSAT) | `Get-ADDomain`, `Get-ADUser`, `Get-ADGroup` | `Add-WindowsFeature RSAT-AD-PowerShell` |
| GroupPolicy (RSAT) | `Get-GPOReport`, `Get-GPResultantSetOfPolicy` | `Add-WindowsFeature GPMC` |
| DnsServer (RSAT) | `Get-DnsServer`, `Get-DnsServerResourceRecord` | `Add-WindowsFeature RSAT-DNS-Server` |
| DhcpServer (RSAT) | `Get-DhcpServerInDC`, `Get-DhcpServerv4Scope` | `Add-WindowsFeature RSAT-DHCP` |
| SMB / CimInstance (built-in) | `Get-SmbServerConfiguration`, Win32 queries | Included with Windows |

### Command-line tools (must be in the system `PATH`)

`dcdiag.exe`, `repadmin.exe`, `setspn.exe`, `w32tm.exe`, `net.exe`, `systeminfo.exe`

### Network and connectivity

Canopy collects data from all Domain Controllers in the forest using remote calls.

| Service / Protocol | Required Ports |
|---|---|
| WinRM | TCP 5985 (HTTP) / 5986 (HTTPS) |
| SMB | TCP 445 |
| CIM / WMI | TCP 135 and dynamic RPC ports |
| DNS | UDP/TCP 53 |
| LDAP and Global Catalog | TCP 389 (LDAP), TCP 3268 (GC) |

### Account privileges

- Membership in **Domain Admins** in all domains of the forest, **or**
- Delegated read access to Active Directory (`Get-AD*` cmdlets) plus local administrator rights on each DC for remote hardware and software queries.

In both cases the account also needs:

- Read access to the SYSVOL share on all DCs.
- Read rights to DHCP server configuration (DHCP Administrators or Domain Admins).
- Rights to run `dcdiag`, `repadmin`, and `setspn` against the forest.

> **Note:** Running the script as a Domain Admin is the simplest path. Least-privilege delegation is possible but requires careful RSAT and WMI ACL configuration on each DC.

---

## Getting Started

1. Copy `Canopy_Script.ps1` to a Domain Controller or a management workstation with RSAT installed.
2. Confirm the account running the script meets the [privilege requirements](#account-privileges).
3. Set the execution policy if needed:

   ```powershell
   Set-ExecutionPolicy RemoteSigned -Scope Process
   ```

4. Run the script:

   ```powershell
   .\Canopy_Script.ps1
   ```

5. Choose an execution mode from the on-screen menu.

### Script parameters

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-Clear` | Switch | (absent) | Deletes all previously collected Discovery XML files before running a fresh inventory. |
| `-JobTimeout` | Integer | 180 seconds | Maximum time to wait for each parallel discovery job before moving on. |

Example:

```powershell
.\Canopy_Script.ps1 -Clear -JobTimeout 300
```

### Execution modes

On launch, the script presents a three-option menu:

| Option | Mode | Description |
|---|---|---|
| 1 | **Run Inventory and Generate Report** | Collects all data from AD, DCs, DHCP, and DNS, and generates the HTML report. This is the default if no input is given. |
| 2 | **Only Collect Inventory Files** | Runs the discovery phase and saves XML files to the Discovery folder without generating the report. Useful for staged collection across multiple sessions. |
| 3 | **Process Collected Inventory Files and Generate Report** | Skips discovery and processes previously saved XML files to produce the report. Useful when re-running the report after a partial collection. |

### Output

| Item | Path |
|---|---|
| Working directory | `C:\Temp\Canopy\` |
| Discovery files (XML) | `C:\Temp\Canopy\Discovery\` |
| HTML report | `C:\Temp\Canopy\Canopy_Report_<yyyy-MM-dd-hh-mm>.htm` |
| Log file | `C:\Temp\Canopy\Canopy.log` |

---

## Report Contents

The HTML report is organized into navigation tabs:

| Tab | Highlights |
|---|---|
| **Forest** | Forest overview, functional level, global catalogs, Recycle Bin status, sites, duplicate SPNs, and Active Directory Trusts |
| **Domains** | Domain details, SYSVOL content, user and computer accounts, Tier 0 group membership, GPOs |
| **Domain Controllers** | DC summary, NTP configuration, replication health, DNS servers, DCDiag results |
| **Security** | AD backups, Print Spooler status, latest hotfix, security GPO analysis (RSOP), user rights assignments |
| **Hardware / Software** | Per-DC hardware overview and installed software inventory with CVE lookup links |
| **Directory Structure and Policies** | Schema version, sites, subnets, site links, password policies, group and OU structure |
| **DHCP** | Registered servers, server settings, failover, scopes, exclusions, audit log configuration |
| **DNS** | Server security settings, response rate limiting, zone inventory, conditional forwarders |
| **Metadata** | Execution context: who ran the script, from which device, PowerShell version, and runtime |

For the full field-by-field breakdown of every tab and subsection, see the [Canopy Tool Reference Document](docs/Canopy_Tool_Reference_Document_v1_0.docx).

---

## Repository Layout

```
Canopy/
|-- Canopy_Script.ps1                              Main assessment script
|-- README.md
|-- docs/
|   |-- Canopy_Tool_Reference_Document_v1_0.docx   Full field-by-field reference
|   `-- images/                                    README screenshots
`-- samples/
    `-- Canopy_Sample_Report.htm                   Example report (lab forest)
```

---

## Canopy Suite of Tools

Canopy is intended to grow into a small suite of AD assessment tools. As new tools are added to this repository, list them here.

| Tool | Description | Status |
|---|---|---|
| `Canopy_Script.ps1` | Forest, domain, and DC health and inventory assessment | Active |
| _(add future tools here)_ | | Planned |

---

## Contributing

Internal contributions are welcome. Before submitting a change:

- Test against a lab forest before running against production.
- Update the [Recent Updates](#recent-updates) section with a dated entry.
- If your change affects report fields, tabs, parameters, or requirements, update the [Tool Reference Document](docs/Canopy_Tool_Reference_Document_v1_0.docx) as well.
- Never commit real assessment output. Reports, Discovery XML files, and logs are excluded by `.gitignore`; only sanitized samples belong in `samples/`.

---

## Authors

**Atharva Dalvi** and **Sairaj Mhatre**

---

## Classification

Internal use only.
