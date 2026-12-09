
#---------------------------------------------------------[First Variables]--------------------------------------------------------

param ($Clear,$JobTimeout=180)

Write-Host 'Starting Canopy Script..' -ForegroundColor Green

# Version
$Global:Ver = '1.0'

$Global:SupBuilds = '10.0 (19044)','10.0 (19045)'

# Metadata - captured before execution begins
$Global:MetaStartTime  = Get-Date
$Global:MetaUser       = "$env:USERDOMAIN\$env:USERNAME"
$Global:MetaDevice     = ([System.Net.Dns]::GetHostEntry('').HostName)
$Global:MetaPSVersion  = "PowerShell $($PSVersionTable.PSVersion.ToString())"

$Global:Runtime = Measure-Command -Expression {

if ((Test-Path -Path C:\Temp\Canopy -PathType Container) -eq $false) {New-Item -Type Directory -Force -Path C:\Temp\Canopy}

$Global:report = ("C:\Temp\Canopy\Canopy_Report_"+(get-date -Format 'yyyy-MM-dd-hh-mm')+".htm") 
if ((test-path $report) -eq $false) {new-item $report -Type file -Force}
Clear-Content $report 

$Global:CanopyLog = "C:\Temp\Canopy\Canopy.log"
if ((test-path $CanopyLog) -eq $false) {new-item $CanopyLog -Type file -Force}
Clear-Content $CanopyLog 

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Canopy Script")
Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Data Catcher")
Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Setting Error Action Preference")

$ErrorActionPreference = "silentlycontinue"

$TableErrorColor = '#C0392B'
$TableMeadiumColor = '#E67E22'
$TableSuccessColor = '#27AE60'
$TableFontOnError = '#FFFFFF'

#--------------------------------------------------------------------------------[Begin of Functions]-------------------------------------------------------------------------

#-----------------------------------------[Header]--------------------------------------------------------

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Selecting Script Option")
Write-Host ""
Write-Host "Select the desired option below:"
Write-Host ""
Write-Host "1)  " -NoNewline -ForegroundColor Magenta; Write-Host "Run Inventory & Generate Report"                    -ForegroundColor Yellow
Write-Host "2)  " -NoNewline -ForegroundColor Magenta; Write-Host "Only Collect Inventory Files"                       -ForegroundColor Yellow
Write-Host "3)  " -NoNewline -ForegroundColor Magenta; Write-Host "Process Collected Inventory Files & Generate Report" -ForegroundColor Yellow
Write-Host ""
$Global:Option = switch ((Read-Host "( default 1 )") -as [int]) {
    2       { 5 }
    3       { 6 }
    default { 1 }
}
Write-Host ""
Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Option: "+$Global:Option+" Selected")

#----------------------------------------[Begin of Discovery]---------------------------------------------------

function Discovery 
    {
        Write-Host 'Starting Discovery..'
        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting The Discovery!")
        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Creating Discovery Folder")


        if ((Test-Path -Path C:\Temp\Canopy\Discovery -PathType Container) -eq $false) {New-Item -Type Directory -Force -Path C:\Temp\Canopy\Discovery}

        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Cleaning current Powershell Job History")

        Get-Job | Remove-Job

        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Calling DCDiag")

        if($Clear.isPresent)
            {
                $Files = Get-ChildItem -path 'C:\Temp\Canopy\Discovery\' 
                Foreach ($File in $Files)
                    {
                        remove-item -Path $File.FullName -Force
                    }
            }

        function DiscoveryForest 
            {
                # Remove stale Forest XML so new fields are always regenerated
                if (Test-Path 'C:\Temp\Canopy\Discovery\Forest.xml') {
                    Remove-Item 'C:\Temp\Canopy\Discovery\Forest.xml' -Force
                }

                Write-Progress -activity 'Running Inventories' -Status "1% Complete." -CurrentOperation 'Triggering Forest Inventory..'

                Start-job -Name 'Diag' -scriptblock {dcdiag /e /s:$($args)} -ArgumentList $Forest.SchemaRoleOwner.Name | Out-Null

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Active Directory RecycleBin Check")

                Start-job -Name 'RecycleBin' -ScriptBlock {if ((Get-ADOptionalFeature -Filter * | Where-Object {$_.Name -eq 'Recycle Bin Feature' -and $_.EnabledScopes -ne '' })) {'Enabled'}else{'Not Enabled'}} | Out-Null

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Duplicated SPNs check")

                Start-job -Name 'SPN' -scriptblock {setspn -X -F} | Out-Null

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Trusts Inventory")

                Start-job -Name 'Trusts' -scriptblock {Get-ADtrust -Filter * -Server $($args) -ErrorAction SilentlyContinue -WarningAction SilentlyContinue } -ArgumentList $Forest.SchemaRoleOwner.Name | Out-Null

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Domain Inventory")

                Write-Progress -activity 'Running Inventories' -Status "5% Complete." -CurrentOperation 'Triggering Domain Inventory..'

                $Global:SecGroups = @('Domain Admins','Schema Admins','Enterprise Admins','Server Operators','Account Operators','Administrators','Backup Operators','Print Operators','Domain Controllers','Read-only Domain Controllers','Group Policy Creator Owners','Cryptographic Operators','Distributed COM Users')

                Foreach ($zone in $Forest.ApplicationPartitions.Name)
                    {
                        Start-job -Name ('Zone_'+$zone) -scriptblock {Get-ADObject -Filter {Name -like '*..InProgress*'} -SearchBase $($args)} -ArgumentList $zone
                    }

                # Schema version
                Start-job -Name 'SchemaVersion' -scriptblock {
                    (Get-ADObject (Get-ADRootDSE).schemaNamingContext -Property objectVersion -ErrorAction SilentlyContinue).objectVersion
                } | Out-Null

                # AD Replication Sites
                Start-job -Name 'ReplSites' -scriptblock {
                    Get-ADReplicationSite -Filter * -ErrorAction SilentlyContinue | Select-Object Name,DistinguishedName
                } | Out-Null

                # AD Replication Subnets
                Start-job -Name 'ReplSubnets' -scriptblock {
                    Get-ADReplicationSubnet -Filter * -ErrorAction SilentlyContinue | Select-Object Name,Site,Location,Description
                } | Out-Null

                # AD Replication Site Links
                Start-job -Name 'ReplSiteLinks' -scriptblock {
                    Get-ADReplicationSiteLink -Filter * -ErrorAction SilentlyContinue | Select-Object Name,Cost,ReplicationFrequencyInMinutes,SitesIncluded,InterSiteTransportProtocol
                } | Out-Null

                # DHCP servers registered in AD
                Start-job -Name 'DHCPServers' -scriptblock {
                    Get-DhcpServerInDC -ErrorAction SilentlyContinue | Select-Object DnsName,IPAddress
                } | Out-Null

                # Forest-wide SYSVOL migration state (FRS -> DFSR)
                Start-job -Name 'SysVolMigration' -scriptblock {
                    dfsrmig /getmigrationstate 2>&1
                } | Out-Null

            }

        function DiscoveryDomain
            {
                # Remove stale Domain XMLs and AD Details XMLs so new fields are always regenerated
                Get-ChildItem 'C:\Temp\Canopy\Discovery\' -Filter 'Domain_*.xml'   -ErrorAction SilentlyContinue | Remove-Item -Force
                Get-ChildItem 'C:\Temp\Canopy\Discovery\' -Filter 'AllGroups_*.xml' -ErrorAction SilentlyContinue | Remove-Item -Force
                Get-ChildItem 'C:\Temp\Canopy\Discovery\' -Filter 'OUs_*.xml'       -ErrorAction SilentlyContinue | Remove-Item -Force
                Get-ChildItem 'C:\Temp\Canopy\Discovery\' -Filter 'PwdPolicy_*.xml' -ErrorAction SilentlyContinue | Remove-Item -Force
                Get-ChildItem 'C:\Temp\Canopy\Discovery\' -Filter 'FGPwd_*.xml'     -ErrorAction SilentlyContinue | Remove-Item -Force

                Foreach ($Domain in $Global:Domains)
                    { 
                        start-job -Name ($Domain.Name+'_Inv') -scriptblock {Get-ADDomain -Identity $($args[0]) -ErrorAction SilentlyContinue -WarningAction SilentlyContinue} -ArgumentList $Domain.Name | Out-Null

                        start-job -Name ($Domain.Name+'_RODC') -scriptblock {Get-ADDomainController -Filter {IsReadOnly -eq $true}} -ArgumentList $Domain.Name | Out-Null

                        start-job -Name ($Domain.Name+'_SysVol') -scriptblock {Get-ChildItem  -path $($args) -Recurse | Where-Object -FilterScript {$_.PSIsContainer -eq $false} | Group-Object -Property Extension | ForEach-Object -Process {
                        New-Object -TypeName PSObject -Property @{
                            'Extension'= $_.name
                            'Count' = $_.count
                            'TotalSize (MB)'= '{0:N2}' -f ((($_.group | Measure-Object length -Sum).Sum) /1MB)
                            'TotalSize'    = (($_.group | Measure-Object length -Sum).Sum)
                            } } | Sort-Object -Descending -Property 'Totalsize'} -ArgumentList ('\\'+$Domain.Name+'\SYSVOL\'+$Domain.Name) | Out-Null

                        start-job -Name ($Domain.Name+'_GPOs') -scriptblock {Get-GPOReport -All -ReportType XML -Path ("C:\Temp\Canopy\Discovery\GPOs_"+$args+".xml")} -ArgumentList $Domain.Name | Out-Null

                        start-job -Name ($Domain.name+'_Usrs') -scriptblock {dsquery * -filter sAMAccountType=805306368 -s $($args) -attr userAccountControl -limit 0} -ArgumentList $Domain.PdcRoleOwner.Name  | Out-Null

                        start-job -Name ($Domain.name+'_Comps') -scriptblock {dsquery * -filter sAMAccountType=805306369 -s $($args) -Attr OperatingSystem  -limit 0} -ArgumentList $Domain.PdcRoleOwner.Name  | Out-Null

                        start-job -Name ($Domain.name+'_GrpAll') -scriptblock {ForEach($grp in $($args[1])) {@{$grp = ((dsquery * -filter "(&(objectclass=group)(name=$grp))" -s $($args[0]) -attr member -limit 0).split(";") | Where-Object {$_ -like '*DC*'}).count}}} -ArgumentList $Domain.PdcRoleOwner.Name,$SecGroups  | Out-Null

                        # All AD Groups with member count - saved directly to XML
                        start-job -Name ($Domain.name+'_AllGroups') -scriptblock {
                            $groups = Get-ADGroup -Filter * -Server $($args[0]) -ErrorAction SilentlyContinue |
                                Select-Object Name,SamAccountName,GroupCategory,GroupScope,DistinguishedName,
                                    @{Name='MemberCount';Expression={(Get-ADGroupMember $_ -Server $($args[0]) -ErrorAction SilentlyContinue | Measure-Object).Count}}
                            $groups | Export-Clixml -Path ('C:\Temp\Canopy\Discovery\AllGroups_'+$($args[1])+'.xml')
                        } -ArgumentList $Domain.PdcRoleOwner.Name,$Domain.Name | Out-Null

                        # Organisational Units - saved directly to XML
                        start-job -Name ($Domain.name+'_OUs') -scriptblock {
                            $ous = Get-ADOrganizationalUnit -Filter * -Server $($args[0]) -Properties ProtectedFromAccidentalDeletion -ErrorAction SilentlyContinue |
                                Select-Object Name,DistinguishedName,ProtectedFromAccidentalDeletion,
                                    @{Name='ChildCount';Expression={(Get-ADObject -Filter * -SearchBase $_.DistinguishedName -SearchScope OneLevel -Server $($args[0]) -ErrorAction SilentlyContinue).Count}}
                            $ous | Export-Clixml -Path ('C:\Temp\Canopy\Discovery\OUs_'+$($args[1])+'.xml')
                        } -ArgumentList $Domain.PdcRoleOwner.Name,$Domain.Name | Out-Null

                        # Default password policy - saved directly to XML
                        start-job -Name ($Domain.name+'_PwdPolicy') -scriptblock {
                            $pol = Get-ADDefaultDomainPasswordPolicy -Identity $($args[0]) -ErrorAction SilentlyContinue |
                                Select-Object ComplexityEnabled,LockoutDuration,LockoutObservationWindow,LockoutThreshold,MaxPasswordAge,MinPasswordAge,MinPasswordLength,PasswordHistoryCount,ReversibleEncryptionEnabled
                            $pol | Export-Clixml -Path ('C:\Temp\Canopy\Discovery\PwdPolicy_'+$($args[1])+'.xml')
                        } -ArgumentList $Domain.Name,$Domain.Name | Out-Null

                        # Fine-grained password policies - saved directly to XML
                        start-job -Name ($Domain.name+'_FGPwd') -scriptblock {
                            $fg = Get-ADFineGrainedPasswordPolicy -Filter * -Server $($args[0]) -ErrorAction SilentlyContinue |
                                Select-Object Name,Precedence,AppliesTo,ComplexityEnabled,MinPasswordLength,MaxPasswordAge,LockoutThreshold,LockoutDuration
                            $fg | Export-Clixml -Path ('C:\Temp\Canopy\Discovery\FGPwd_'+$($args[1])+'.xml')
                        } -ArgumentList $Domain.PdcRoleOwner.Name,$Domain.Name | Out-Null

                        # Replication summary (repadmin)
                        start-job -Name ($Domain.name+'_ReplSummary') -scriptblock {
                            repadmin /replsum /bysrc /errorsonly 2>&1
                        } | Out-Null

                        # net accounts (account policy from command line)
                        start-job -Name ($Domain.name+'_NetAccounts') -scriptblock {
                            net accounts /domain 2>&1
                        } | Out-Null

                }

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Domain Controllers Inventory")
            }        

        function DiscoveryDC
            {

                Write-Progress -activity 'Running Inventories' -Status "10% Complete." -CurrentOperation 'Triggering Domain Controller Inventory..'

                Foreach ($DC in $Global:DCs) {

                    Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Domain Controllers Inventory of: "+$DC.Name+'. On: '+$DC.Domain)

                    Start-job -Name ('Inv_'+$DC.Name) -ScriptBlock {
                    
                    $job = @()

                    $Inv = ([PowerShell]::Create()).AddScript({param($DomControl)Get-ADDomainController -Server $DomControl}).AddArgument($($args[0]))

                    $Software64 = ([PowerShell]::Create()).AddScript({param($DomControl)Invoke-Command -cn $DomControl -ScriptBlock {Get-ItemProperty HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*}}).AddArgument($($args[0]))

                    $Software86 = ([PowerShell]::Create()).AddScript({param($DomControl)Invoke-Command -cn $DomControl -ScriptBlock {Get-ItemProperty HKLM:\Software\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*}}).AddArgument($($args[0]))

                    $Feature = ([PowerShell]::Create()).AddScript({param($DomControl)Invoke-Command -cn $DomControl -ScriptBlock {Get-SmbServerConfiguration | Select EnableSMB1Protocol}}).AddArgument($($args[0]))

                    $HW = ([PowerShell]::Create()).AddScript({param($DomControl)Invoke-Command -cn $DomControl -ScriptBlock {systeminfo /fo CSV | ConvertFrom-Csv}}).AddArgument($($args[0]))

                    $HWBkp = ([PowerShell]::Create()).AddScript({param($DomControl)systeminfo /S $DomControl /fo CSV | ConvertFrom-Csv}).AddArgument($($args[0]))

                    $Backup = ([PowerShell]::Create()).AddScript({param($DomControl)repadmin /showbackup $DomControl}).AddArgument($($args[0]))

                    $NTP1 = ([PowerShell]::Create()).AddScript({param($DomControl)Invoke-Command -cn $DomControl -ScriptBlock {W32TM /query /status}}).AddArgument($($args[0]))

                    $NTP2 = ([PowerShell]::Create()).AddScript({param($DomControl)Invoke-Command -cn $DomControl -ScriptBlock {W32TM /query /configuration}}).AddArgument($($args[0]))

                    $HotFix = ([PowerShell]::Create()).AddScript({param($DomControl)Get-HotFix -ComputerName $DomControl | Sort-Object { [datetime]$_.InstalledOn },HotFixID -desc | Select-Object -First 1}).AddArgument($($args[0]))

                    $Proc = ([PowerShell]::Create()).AddScript({param($DomControl)(Get-CimInstance -Class Win32_ComputerSystem -ComputerName $DomControl).NumberOfLogicalProcessors}).AddArgument($($args[0]))

                    $FreeSpace = ([PowerShell]::Create()).AddScript({param($DomControl)(Get-Counter -counter "\LogicalDisk(*)\% Free Space" -ComputerName $DomControl).CounterSamples}).AddArgument($($args[0]))

                    $Spooler = ([PowerShell]::Create()).AddScript({param($DomControl)Get-CimInstance -ClassName Win32_Service -Filter "Name = 'Spooler'" -Property State,StartMode -ComputerName $DomControl}).AddArgument($($args[0]))

                    $GPResult = ([PowerShell]::Create()).AddScript({param($DomControl)Get-GPResultantSetOfPolicy -Computer $DomControl -ReportType Xml -Path ("C:\Temp\Canopy\Discovery\RSOP_"+$DomControl+".xml")}).AddArgument($($args[0]))

                    $DNS = ([PowerShell]::Create()).AddScript({param($DomControl)Get-DnsServer -ComputerName $DomControl}).AddArgument($($args[0]))

                    $ldapRR = ([PowerShell]::Create()).AddScript({param($DomControl,$Dom)Get-DnsServerResourceRecord -ZoneName ('_msdcs.'+$Dom) -Name '_ldap._tcp.dc' -ComputerName $DomControl}).AddArgument($($args[0])).AddArgument($($args[1]))

                    # DNS Zones inventory with per-zone aging status
                    $DNSZones = ([PowerShell]::Create()).AddScript({param($DomControl)
                        try {
                            Get-DnsServerZone -ComputerName $DomControl -ErrorAction SilentlyContinue | ForEach-Object {
                                $z = $_
                                $a = Get-DnsServerZoneAging -ZoneName $z.ZoneName -ComputerName $DomControl -ErrorAction SilentlyContinue
                                [PSCustomObject]@{
                                    ZoneName            = $z.ZoneName
                                    ZoneType            = $z.ZoneType
                                    DynamicUpdate       = $z.DynamicUpdate
                                    ReplicationScope    = $z.ReplicationScope
                                    IsDsIntegrated      = $z.IsDsIntegrated
                                    IsReverseLookupZone = $z.IsReverseLookupZone
                                    IsReadOnly          = $z.IsReadOnly
                                    IsSigned            = $z.IsSigned
                                    AgingEnabled        = if ($a) { $a.AgingEnabled } else { $false }
                                }
                            }
                        } catch { $null }
                    }).AddArgument($($args[0]))

                    # DNS Response Rate Limiting (anti-amplification/DDoS)
                    $DNSRRL = ([PowerShell]::Create()).AddScript({param($DomControl)
                        Get-DnsServerResponseRateLimiting -ComputerName $DomControl -ErrorAction SilentlyContinue |
                            Select-Object Mode, ResponsesPerSec, ErrorsPerSec, WindowInSec, LeakRate, TruncateRate
                    }).AddArgument($($args[0]))

                    # DNS Diagnostic logging configuration
                    $DNSDiag = ([PowerShell]::Create()).AddScript({param($DomControl)
                        Get-DnsServerDiagnostics -ComputerName $DomControl -ErrorAction SilentlyContinue |
                            Select-Object EnableLoggingToFile, LogFilePath, LogFileMaxSize,
                                          Answers, SendPackets, TcpPackets, UdpPackets,
                                          EnableLoggingForRecursiveLookupEvent, EnableLoggingForServerStartStopEvent,
                                          EnableLoggingForZoneLoadingEvent
                    }).AddArgument($($args[0]))

                    # SYSVOL Replication Type: FRS vs DFSR (per DC via registry)
                    $SysVolRepl = ([PowerShell]::Create()).AddScript({param($DomControl)
                        try {
                            Invoke-Command -ComputerName $DomControl -ScriptBlock {
                                $migKey = 'HKLM:\SYSTEM\CurrentControlSet\Services\DFSR\Parameters\SysVols\Migrating Sysvols'
                                if (Test-Path $migKey) {
                                    $state = (Get-ItemProperty $migKey -ErrorAction SilentlyContinue).LocalState
                                    switch ($state) {
                                        0 { 'FRS - Start' }
                                        1 { 'FRS - Prepared' }
                                        2 { 'DFSR - Redirected' }
                                        3 { 'DFSR - Eliminated' }
                                        default { 'DFSR' }
                                    }
                                } else {
                                    $frsKey = 'HKLM:\SYSTEM\CurrentControlSet\Services\NtFrs\Parameters\Replica Sets'
                                    if (Test-Path $frsKey) { 'FRS' } else { 'DFSR' }
                                }
                            } -ErrorAction SilentlyContinue
                        } catch { 'Unknown' }
                    }).AddArgument($($args[0]))

                    # AD Replication partner metadata (structured, per DC)
                    $ReplMeta = ([PowerShell]::Create()).AddScript({param($DomControl)
                        try {
                            Get-ADReplicationPartnerMetadata -Target $DomControl -Scope Server -ErrorAction SilentlyContinue |
                                Select-Object Partner, LastReplicationSuccess, LastReplicationAttempt,
                                              LastReplicationResult, ConsecutiveReplicationFailures, PartnerType
                        } catch { $null }
                    }).AddArgument($($args[0]))

                    $jobInv = $Inv.BeginInvoke()
                    $jobSW64 = $Software64.BeginInvoke()
                    $jobSW86 = $Software86.BeginInvoke()
                    $jobFeature = $Feature.BeginInvoke()
                    $jobHW = $HW.BeginInvoke()
                    $jobHWBkp = $HWBkp.BeginInvoke()
                    $jobBackup = $Backup.BeginInvoke()
                    $jobNTP1 = $NTP1.BeginInvoke()
                    $jobNTP2 = $NTP2.BeginInvoke()
                    $JobHotFix = $HotFix.BeginInvoke()
                    $jobProc = $Proc.BeginInvoke()
                    $jobFreeSpace = $FreeSpace.BeginInvoke()
                    $jobSpooler = $Spooler.BeginInvoke()
                    $jobGPResult = $GPResult.BeginInvoke()
                    $jobDNS = $DNS.BeginInvoke()
                    $jobLdapRR = $ldapRR.BeginInvoke()
                    $jobDNSZones  = $DNSZones.BeginInvoke()
                    $jobDNSRRL    = $DNSRRL.BeginInvoke()
                    $jobDNSDiag   = $DNSDiag.BeginInvoke()
                    $jobSysVolRepl = $SysVolRepl.BeginInvoke()
                    $jobReplMeta  = $ReplMeta.BeginInvoke()

                    $job += $jobInv
                    $job += $jobSW64
                    $job += $jobSW86
                    $job += $jobFeature
                    $job += $jobHW
                    $job += $jobHWBkp
                    $job += $jobBackup
                    $job += $jobNTP1
                    $job += $jobNTP2
                    $job += $JobHotFix
                    $job += $jobProc
                    $job += $jobFreeSpace
                    $job += $jobSpooler
                    $job += $jobGPResult
                    $job += $jobDNS
                    $job += $jobLdapRR
                    $job += $jobDNSZones
                    $job += $jobDNSRRL
                    $job += $jobDNSDiag
                    $job += $jobSysVolRepl
                    $job += $jobReplMeta

                    while ($Job.Runspace.IsCompleted -contains $false) {}

                    $InvS = $Inv.EndInvoke($jobInv)
                    $SW64S = $Software64.EndInvoke($jobSW64)
                    $SW86S = $Software86.EndInvoke($jobSW86)
                    $FeatureS = $Feature.EndInvoke($jobFeature)
                    $HWS = $HW.EndInvoke($jobHW)
                    $HWSBkp = $HWBkp.EndInvoke($jobHWBkp)
                    $BackupS = $Backup.EndInvoke($jobBackup)
                    $NTP1S = $NTP1.EndInvoke($jobNTP1)
                    $NTP2S = $NTP2.EndInvoke($jobNTP2)
                    $HotFixS = $HotFix.EndInvoke($jobHotFix)
                    $ProcS = $Proc.EndInvoke($jobProc)
                    $FreeSpaceS = $FreeSpace.EndInvoke($jobFreeSpace)
                    $SpoolerS = $Spooler.EndInvoke($jobSpooler)
                    $DNSS = $DNS.EndInvoke($jobDNS)
                    $ldapRRS = $ldapRR.EndInvoke($jobLdapRR)
                    $DNSZonesS   = $DNSZones.EndInvoke($jobDNSZones)
                    $DNSRRLS     = $DNSRRL.EndInvoke($jobDNSRRL)
                    $DNSDiagS    = $DNSDiag.EndInvoke($jobDNSDiag)
                    $SysVolReplS = $SysVolRepl.EndInvoke($jobSysVolRepl)
                    $ReplMetaS   = $ReplMeta.EndInvoke($jobReplMeta)

                    $Inv.Dispose()
                    $Software64.Dispose()
                    $Software86.Dispose()
                    $Feature.Dispose()
                    $HW.Dispose()
                    $HWBkp.Dispose()
                    $Backup.Dispose()
                    $NTP1.Dispose()
                    $NTP2.Dispose()
                    $HotFix.Dispose()
                    $Proc.Dispose()
                    $FreeSpace.Dispose()
                    $Spooler.Dispose()
                    $GPResult.Dispose()
                    $DNS.Dispose()
                    $ldapRR.Dispose()
                    $DNSZones.Dispose()
                    $DNSRRL.Dispose()
                    $DNSDiag.Dispose()
                    $SysVolRepl.Dispose()
                    $ReplMeta.Dispose()

                    $DataServer = @{
                                    'Inventory' = $InvS;
                                    'Software_64' = $SW64S;
                                    'Software_86' = $SW86S;
                                    'Installed_Features' = $FeatureS;
                                    'Hardware' = $HWS;
                                    'HardwareBkp' = $HWSBkp;
                                    'Backup' = $BackupS;
                                    'NTP_Status' = $NTP1S;
                                    'NTP_Config' = $NTP2S;
                                    'HotFix' = $HotFixS;
                                    'Processor' = $ProcS;
                                    'FreeSpace' = $FreeSpaceS;
                                    'Spooler' = $SpoolerS;
                                    'DNS' = $DNSS;
                                    'ldapRR' = $ldapRRS;
                                    'DNSZones'   = $DNSZonesS;
                                    'DNSRRL'     = $DNSRRLS;
                                    'DNSDiag'    = $DNSDiagS;
                                    'SysVolRepl' = $SysVolReplS;
                                    'ReplMeta'   = $ReplMetaS}

                    $DataServer

                    } -ArgumentList $DC.Name,$DC.Domain

                }

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Waiting Inventories Conclusion")
            }        

        function DHCPJob
            {
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Processing DHCP Data")

                $DHCPRaw = Receive-Job -Name 'DHCPSettings' -ErrorAction SilentlyContinue -WarningAction SilentlyContinue

                if ($DHCPRaw) {
                    $DHCPRaw | Export-Clixml -Path 'C:\Temp\Canopy\Discovery\DHCP.xml'
                }
            }

        function DiscoveryDHCP
            {
                Write-Progress -activity 'Running Inventories' -Status "25% Complete." -CurrentOperation 'Collecting DHCP Data..'
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting DHCP Discovery")

                Start-job -Name 'DHCPSettings' -scriptblock {
                    try {
                        $settings   = Get-DhcpServerSetting -ErrorAction Stop
                        $database   = Get-DhcpServerDatabase -ErrorAction SilentlyContinue
                        $auditlog   = Get-DhcpServerAuditLog -ErrorAction SilentlyContinue
                        $failover   = Get-DhcpServerv4Failover -ErrorAction SilentlyContinue
                        $dnsSet     = Get-DhcpServerv4DnsSetting -ErrorAction SilentlyContinue
                        $binding    = Get-DhcpServerv4Binding -ErrorAction SilentlyContinue
                        $allScopes  = Get-DhcpServerv4Scope -ErrorAction SilentlyContinue
                        $exclRanges = Get-DhcpServerv4ExclusionRange -ErrorAction SilentlyContinue
                        $optDefs    = Get-DhcpServerv4OptionDefinition -ErrorAction SilentlyContinue

                        @{
                            'Settings'        = $settings
                            'Database'        = $database
                            'AuditLog'        = $auditlog
                            'Failover'        = $failover
                            'DnsSetting'      = $dnsSet
                            'Binding'         = $binding
                            'AllScopes'       = $allScopes
                            'ActiveScopes'    = ($allScopes | Where-Object {$_.State -eq 'Active'}).Count
                            'InactiveScopes'  = ($allScopes | Where-Object {$_.State -ne 'Active'}).Count
                            'ExclusionRanges' = $exclRanges
                            'OptionDefs'      = $optDefs
                        }
                    } catch { $null }
                } | Out-Null

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - DHCP Discovery jobs started")
            }

        function WaitJobs
            {

                $c = 0
                $WaitTime = get-date
                $WaitTime2 = get-date
                while (get-job | Where-Object {$_.State -eq 'Running'})
                    {
                        $jb = get-job
                        $c = (((($jb.count - ($jb | Where-Object {$_.State -eq 'Running'}).Count)) / $jb.Count) * 100)
                        $c = [math]::Round($c)
                        Write-Progress -activity 'Running Inventories' -Status "$c% Complete." -PercentComplete $c -CurrentOperation 'Waiting Inventories..'
                        if ((New-TimeSpan -Start $WaitTime2 -End (get-date)).TotalMinutes -ge 10)
                            {
                                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Warn - Still Waiting for the following Inventory Jobs:")
                                foreach($jbb in ($jb | Where-Object {$_.State -eq 'Running'}))
                                    {
                                        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Warn - Job: "+$jbb.Name)
                                    }
                                $WaitTime2 = get-date
                            }
                        if ((New-TimeSpan -Start $WaitTime -End (get-date)).TotalMinutes -ge $JobTimeout)
                            {
                                Get-Job | Stop-Job | Out-Null
                                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - Timing Out Inventory Jobs")
                            }
                        Start-Sleep -Seconds 2
                    }
                Write-Progress -activity 'Running Inventories' -Status "100% Complete." -Completed

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - All Inventories are completed")
            
            }

        function ForestJob
            {

                Write-Host 'Inventories done..'
                Write-Host 'Starting to Process the Results..'
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting to Process Forest Inventory")

                $DuplicatedZones = @()
                $Global:Diag = Receive-Job -Name 'Diag' -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
                $RecycleBin = Receive-Job -Name 'RecycleBin' -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
                $SPN = Receive-Job -Name 'SPN' -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
                $Trusts = Receive-Job -Name 'Trusts' -ErrorAction SilentlyContinue -WarningAction SilentlyContinue

                Foreach ($zone in $Forest.ApplicationPartitions.Name)
                    {
                        $DuplicatedZones += receive-job -Name ('Zone_'+$zone) 
                    }

                if ((test-path 'C:\Temp\Canopy\Discovery\Forest.xml') -eq $true) {remove-item -Path 'C:\Temp\Canopy\Discovery\Forest.xml' -Force}

                $Trss = @()
                Foreach ($Trust in $Trusts)
                    {
                        $Trss += $Trust
                    }
                
                $SSPN = ($SPN | Select-String -Pattern ('duplicate SPNs')).ToString()

                $SchemaVer   = Receive-Job -Name 'SchemaVersion'   -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
                $ReplSites   = Receive-Job -Name 'ReplSites'      -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
                $ReplSubnets = Receive-Job -Name 'ReplSubnets'    -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
                $ReplLinks   = Receive-Job -Name 'ReplSiteLinks'  -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
                $DHCPInDC    = Receive-Job -Name 'DHCPServers'    -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
                $SysVolMigration = Receive-Job -Name 'SysVolMigration' -ErrorAction SilentlyContinue -WarningAction SilentlyContinue

                $Fores = @{
                        'ForestName' = $Forest.Name;
                        'Domains' = $Forest.Domains.Name;
                        'RecycleBin' = $RecycleBin;
                        'ForestMode' = $Forest.ForestMode;
                        'GlobalCatalogs' = $Forest.GlobalCatalogs.Name;
                        'Sites' = $Forest.Sites.Name;
                        'Trusts' = $Trss;
                        'SPN' = $SSPN;
                        'DuplicatedDNSZones' = $DuplicatedZones.DistinguishedName;
                        'SchemaVersion' = $SchemaVer;
                        'ReplSites' = $ReplSites;
                        'ReplSubnets' = $ReplSubnets;
                        'ReplSiteLinks' = $ReplLinks;
                        'DHCPServers' = $DHCPInDC;
                        'SysVolMigration' = $SysVolMigration
                    }

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Registering Forest XML File")

                $Fores | Export-Clixml -Path 'C:\Temp\Canopy\Discovery\Forest.xml'

            }

        function DomainJob 
            {    

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting to Process Domain Inventory")
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting to Process Domains Details")

                Foreach ($Domain in $Global:Domains)
                    {
                        # Receive all discovery jobs for this domain
                        $InvDom    = Receive-Job -Name ($Domain.Name+'_Inv')         -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
                        $InvRODC   = Receive-Job -Name ($Domain.Name+'_RODC')        -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
                        $SysVolDom = Receive-Job -Name ($Domain.Name+'_SysVol')      -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
                        $Usrs      = Receive-Job -Name ($Domain.name+'_Usrs')        -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
                        $Comps     = Receive-Job -Name ($Domain.name+'_Comps')       -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
                        $GrpAll    = Receive-Job -Name ($Domain.name+'_GrpAll')      -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
                        $GPOALL    = Receive-Job -Name ($Domain.name+'_GPOs')        -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
                        $ReplSummR = Receive-Job -Name ($Domain.name+'_ReplSummary') -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
                        $NetAcctR  = Receive-Job -Name ($Domain.name+'_NetAccounts') -ErrorAction SilentlyContinue -WarningAction SilentlyContinue

                        # Remove stale XML if it exists
                        $DomXmlPath = 'C:\Temp\Canopy\Discovery\Domain_'+$Domain.Name+'.xml'
                        if ((Test-Path $DomXmlPath) -and $Global:Option -ne 2) {
                            Remove-Item $DomXmlPath -Force -ErrorAction SilentlyContinue
                        }

                        # Calculate UAC flags from dsquery output
                        $att = @()
                        foreach ($UAC in $Usrs) {
                            $att += 1..26 | Where-Object {$UAC -bAnd [math]::Pow(2,$_)}
                        }

                        # Count DCs directly from the ADDomain object already in memory (no disk dependency)
                        $DomDCCount = ($InvDom.ReplicaDirectoryServers.Count + $InvDom.ReadOnlyReplicaDirectoryServers.Count)

                        # Build and save domain table directly (no nested Start-job = no serialization issues)
                        $DomainTable = @{
                            'Domain'             = $Domain.Name
                            'DNSRoot'            = $InvDom.DNSRoot
                            'ParentDomain'       = $InvDom.ParentDomain
                            'ChildDomains'       = $InvDom.ChildDomains
                            'DomainMode'         = $InvDom.DomainMode
                            'ComputersContainer' = $InvDom.ComputersContainer
                            'UsersContainer'     = $InvDom.UsersContainer
                            'DCCount'            = $DomDCCount
                            'SysVolContent'      = $SysVolDom
                            'Users'              = $att | Group-Object
                            'RODC'               = $InvRODC.HostName
                            'Computers'          = $Comps
                            'AdminGroups'        = $GrpAll | Where-Object {$_.Keys -in ('Domain Admins','Schema Admins','Enterprise Admins','Server Operators','Account Operators','Administrators','Backup Operators','Print Operators','Domain Controllers','Read-only Domain Controllers','Group Policy Creator Owners','Cryptographic Operators','Distributed COM Users')}
                            'Groups'             = $GrpAll | Sort-Object Values,Keys -Descending | Select-Object -First 10
                            'SmallGroups'        = ($GrpAll | Sort-Object Values | Group-Object Values | Select-Object -Index 0,1 | Measure-Object -Property Count -Sum).Sum
                            'ReplSummary'        = $ReplSummR
                            'NetAccounts'        = $NetAcctR
                        }

                        $DomainTable | Export-Clixml -Path $DomXmlPath
                        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Domain XML saved: "+$Domain.Name)
                    }
            }

        function DCjob 
            {

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting to Process Domain Controllers Inventory")

                Foreach ($DC in $Global:DCs)
                    {
                        Remove-Variable Inv1
                        $Inv1 = Receive-Job -Name ('Inv_'+$DC.Name) -ErrorAction SilentlyContinue -WarningAction SilentlyContinue
                        Start-job -Name ('Job_'+$DC.Name) -ScriptBlock {
                            if((test-path ("C:\Temp\Canopy\Discovery\Inv_"+$($args[0]).Name+".xml")) -eq $true -and $($args[3]) -ne 2) 
                                {
                                    remove-item -Path ("C:\Temp\Canopy\Discovery\Inv_"+$($args[0]).Name+".xml") -Force
                                }

                            $Inv1 = $($args[1])

                            $TotalMem = if([string]::IsNullOrEmpty($Inv1.Hardware.'Total Physical Memory')){$Inv1.HardwareBkp.'Total Physical Memory'}Else{$Inv1.Hardware.'Total Physical Memory'}
                            $BootTime = if([string]::IsNullOrEmpty($Inv1.Hardware.'System Boot Time')){$Inv1.HardwareBkp.'System Boot Time'}Else{$Inv1.Hardware.'System Boot Time'}
                            $InstallDate = if([string]::IsNullOrEmpty($Inv1.Hardware.'Original Install Date')){$Inv1.HardwareBkp.'Original Install Date'}Else{$Inv1.Hardware.'Original Install Date'}
                            $BiosVer = if([string]::IsNullOrEmpty($Inv1.Hardware.'BIOS Version')){$Inv1.HardwareBkp.'BIOS Version'}Else{$Inv1.Hardware.'BIOS Version'}

                            $DomControl = @{
                                    'Domain' = $Inv1.Inventory.Domain;
                                    'Hostname' = $Inv1.Inventory.Hostname;
                                    'IPv4Address' = $Inv1.Inventory.IPv4Address;
                                    'IsGlobalCatalog' = $Inv1.Inventory.IsGlobalCatalog;
                                    'OperatingSystem' = $Inv1.Inventory.OperatingSystem;
                                    'OperatingSystemVersion' = $Inv1.Inventory.OperatingSystemVersion;
                                    'OperationMasterRoles' = $Inv1.Inventory.OperationMasterRoles;
                                    'Site' = $Inv1.Inventory.Site;
                                    'Backup' = $Inv1.Backup;
                                    'HW_Mem' = $TotalMem;
                                    'HW_Boot' = $BootTime;
                                    'HW_Install' = $InstallDate;
                                    'HW_BIOS' = $BiosVer;
                                    'HotFix' = $Inv1.HotFix;
                                    'NTPStatus' = $Inv1.NTP_Status;
                                    'NTPConf' =  $Inv1.NTP_Config;
                                    'HW_LogicalProc' = $Inv1.Processor;
                                    'HW_FreeSpace' = $Inv1.FreeSpace;
                                    'Spooler_State' = $Inv1.Spooler.State;
                                    'Spooler_StartMode' = $Inv1.Spooler.StartMode;
                                    'DNS' = $Inv1.DNS;
                                    'ldapRR' = $Inv1.ldapRR;
                                    'DNSZones'   = $Inv1.DNSZones;
                                    'DNSRRL'     = $Inv1.DNSRRL;
                                    'DNSDiag'    = $Inv1.DNSDiag;
                                    'SysVolRepl' = $Inv1.SysVolRepl;
                                    'ReplMeta'   = $Inv1.ReplMeta;
                                    'DCDiag' = $($args[2]) | Select-String -Pattern ($($args[0]).Name.Split('.')[0]);
                                    'InstalledFeatures' = $Inv1.Installed_Features;
                                    'InstalledSoftwaresx64' = $Inv1.Software_64 | Where-Object {$_.DisplayName} | Select-Object DisplayName, DisplayVersion, Publisher;
                                    'InstalledSoftwaresx86' = $Inv1.Software_86 | Where-Object {$_.DisplayName} | Select-Object DisplayName, DisplayVersion, Publisher
                                }

                            $DomControl | Export-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$($args[0]).Name+'.xml')
                        } -ArgumentList $DC,$Inv1,$Diag,$Global:Option
                    }
            }

        function DHCPJob
            {
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Processing DHCP Data")

                $DHCPRaw = Receive-Job -Name 'DHCPSettings' -ErrorAction SilentlyContinue -WarningAction SilentlyContinue

                if ($DHCPRaw) {
                    $DHCPRaw | Export-Clixml -Path 'C:\Temp\Canopy\Discovery\DHCP.xml'
                }
            }

        function DiscoveryDHCP
            {
                Write-Progress -activity 'Running Inventories' -Status "25% Complete." -CurrentOperation 'Collecting DHCP Data..'
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting DHCP Discovery")

                Start-job -Name 'DHCPSettings' -scriptblock {
                    try {
                        $settings   = Get-DhcpServerSetting -ErrorAction Stop
                        $database   = Get-DhcpServerDatabase -ErrorAction SilentlyContinue
                        $auditlog   = Get-DhcpServerAuditLog -ErrorAction SilentlyContinue
                        $failover   = Get-DhcpServerv4Failover -ErrorAction SilentlyContinue
                        $dnsSet     = Get-DhcpServerv4DnsSetting -ErrorAction SilentlyContinue
                        $binding    = Get-DhcpServerv4Binding -ErrorAction SilentlyContinue
                        $allScopes  = Get-DhcpServerv4Scope -ErrorAction SilentlyContinue
                        $exclRanges = Get-DhcpServerv4ExclusionRange -ErrorAction SilentlyContinue
                        $optDefs    = Get-DhcpServerv4OptionDefinition -ErrorAction SilentlyContinue

                        @{
                            'Settings'        = $settings
                            'Database'        = $database
                            'AuditLog'        = $auditlog
                            'Failover'        = $failover
                            'DnsSetting'      = $dnsSet
                            'Binding'         = $binding
                            'AllScopes'       = $allScopes
                            'ActiveScopes'    = ($allScopes | Where-Object {$_.State -eq 'Active'}).Count
                            'InactiveScopes'  = ($allScopes | Where-Object {$_.State -ne 'Active'}).Count
                            'ExclusionRanges' = $exclRanges
                            'OptionDefs'      = $optDefs
                        }
                    } catch { $null }
                } | Out-Null

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - DHCP Discovery jobs started")
            }

        function WaitJobs2
            {

                $c = 0
                $WaitTime = get-date
                $WaitTime2 = get-date
                while (get-job | Where-Object {$_.State -eq 'Running'})
                    {
                        $jb = get-job
                        $c = (((($jb.count - ($jb | Where-Object {$_.State -eq 'Running'}).Count)) / $jb.Count) * 100)
                        $c = [math]::Round($c)
                        Write-Progress -activity 'Processing Inventories' -Status "$c% Complete." -PercentComplete $c -CurrentOperation 'Waiting Processing Jobs..'
                        if ((New-TimeSpan -Start $WaitTime2 -End (get-date)).TotalMinutes -ge 10)
                            {
                                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Warn - Still Waiting for the following Processing Jobs:")
                                foreach($jbb in ($jb | Where-Object {$_.State -eq 'Running'}))
                                    {
                                        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Warn - Job: "+$jbb.Name)
                                    }
                                $WaitTime2 = get-date
                            }
                        if ((New-TimeSpan -Start $WaitTime -End (get-date)).TotalMinutes -ge $JobTimeout)
                            {
                                Get-Job | Stop-Job | Out-Null
                                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - Timing Out Inventory Jobs")
                            }
                        Start-Sleep -Seconds 2
                    }
                Write-Progress -activity 'Running Inventories' -Status "100% Complete." -Completed

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - All Inventories are completed")
            
            }


    if($Global:Option -eq 1 -or $Global:Option -eq 2 -or $Global:Option -eq 5)
        {
            DiscoveryForest
            DiscoveryDomain
            DiscoveryDC
            DiscoveryDHCP
        }
    elseif($Global:Option -eq 3)
        {
            DiscoveryForest
            DiscoveryDHCP
        }
    elseif($Global:Option -eq 4)
        {
            DiscoveryForest
            DiscoveryDomain
            DiscoveryDHCP
        }
    
    WaitJobs

    if($Global:Option -eq 1 -or $Global:Option -eq 2 -or $Global:Option -eq 5)
        {
            ForestJob
            DomainJob
            DCjob
            DHCPJob
        }
    elseif($Global:Option -eq 3)
        {
            ForestJob
            DHCPJob
        }
    elseif($Global:Option -eq 4)
        {
            ForestJob
            DomainJob
        }

    WaitJobs2

    $jbs = Get-Job

    foreach ($JB in $jbs){
    $JbName = $jb.Name 
    $jbcmd = $jb.command
    if ($JB.State -eq 'Failed') 
    {
    Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - The following Inventory Job Failed: "+$jbName)
    Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - With the following Command Line: "+$jbcmd)
    }
    $time = New-TimeSpan -Start $JB.PSBeginTime -End $JB.PSEndTime
    $TimeJobMin = $time.TotalMinutes.ToString('#######.##')
    Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - The following Inventory Job: "+$jbName+'. run time was: '+$TimeJobMin+' Minutes.')
    }

    Write-Host ('End of Discovery phase. ') -NoNewline
    Write-Host ($jbs | Where-Object {$_.State -eq 'Completed'}).Count -NoNewline -ForegroundColor Magenta
    Write-Host ' Inventory jobs completed and ' -NoNewline
    Write-Host ($jbs | Where-Object {$_.State -eq 'Failed'}).Count -NoNewline -ForegroundColor Red
    Write-Host ' Inventory jobs failed..'

    $DomainControllersFolder = Get-ChildItem -Path 'C:\Temp\Canopy\Discovery\' -Recurse
    $DomainControllersInv = $DomainControllersFolder | Where-Object {$_.Name -like 'inv_*'}
    $DomainControllersRSOP = $DomainControllersFolder | Where-Object {$_.Name -like 'RSOP_*'}
    $DCsInv = @()
    foreach($DC in $DomainControllersInv)
        {
            $DCsInv += $DC.Name.replace('Inv_','').replace('.xml','')
        }
    $DCsRSOP = @()
    foreach($DC in $DomainControllersRSOP)
        {
            $DCsRSOP += $DC.Name.replace('RSOP_','').replace('.xml','')
        }
    foreach($DC in $Global:DCs)
        {
            if($DC -notin $DCsInv)
                {
                    Write-Host 'General Inventory ' -NoNewline
                    Write-Host 'Failed' -ForegroundColor Red -NoNewline
                    Write-Host 'for: ' -NoNewline
                    Write-Host $TempDC -ForegroundColor Blue
                }
            if($DC -notin $DCsRSOP)
                {
                    Write-Host 'RSOP Inventory ' -NoNewline
                    Write-Host 'Failed' -ForegroundColor Red -NoNewline
                    Write-Host 'for: ' -NoNewline
                    Write-Host $DC -ForegroundColor Blue
                }
        
    }

    Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - End of Discovery")

    Get-Job | Remove-Job

}

#-----------------------------------------[End of Discovery]---------------------------------------------------



#----------------------------------------[Begin of Report]---------------------------------------------------

function Report {

Add-Content $report "<!DOCTYPE html>"
Add-Content $report "<html lang='en'>"
Add-Content $report "  <head>"
Add-Content $report "    <meta charset='UTF-8'>"
Add-Content $report "    <meta name='viewport' content='width=device-width, initial-scale=1.0'>"
Add-Content $report "    <meta http-equiv='X-UA-Compatible' content='IE=edge'>"
Add-Content $report "    <title>Canopy &mdash; $Forest</title>"
Add-Content $report "    <link rel='preconnect' href='https://fonts.googleapis.com'>"
Add-Content $report "    <link href='https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght@300;400;500;600;700&family=JetBrains+Mono:wght@400;500&display=swap' rel='stylesheet'>"
Add-Content $report "    <style>"

Add-Content $report @"
      /* RESET */
      *, *::before, *::after { box-sizing: border-box; margin: 0; padding: 0; }

      :root {
        --bg:           #FFFFFF;
        --bg-2:         #FFFFFF;
        --bg-3:         #FAF9F8;
        --surface:      #EDEBE9;
        --surface-2:    #E1DFDD;
        --border:       #C8C6C4;
        --border-sub:   #a6a6a6;
        --text:         #201F1E;
        --text-muted:   #000000;
        --text-dim:     #A19F9D;
        --accent:       #0078D4;
        --accent-h:     #106EBE;
        --accent-light: #EFF6FC;
        --accent-dim:   rgba(0,120,212,.08);
        --ok:           #107C10;
        --ok-bg:        #DFF6DD;
        --ok-text:      #054B16;
        --warn:         #7A5E00;
        --warn-bg:      #FFF4CE;
        --warn-text:    #5C4500;
        --err:          #A4262C;
        --err-bg:       #FDE7E9;
        --err-text:     #7B1D21;
        --radius-sm:    2px;
        --radius:       4px;
        --radius-lg:    6px;
        --shadow:       0 1.6px 3.6px rgba(0,0,0,.13),0 0.3px 0.9px rgba(0,0,0,.11);
        --font-ui:      'Plus Jakarta Sans','Segoe UI',-apple-system,sans-serif;
        --font-mono:    'JetBrains Mono','Cascadia Code',Consolas,monospace;
        --t:            150ms ease;
        --nav-h:        44px;
      }

      [data-theme="dark"] {
        --bg:           #292827;
        --bg-2:         #323130;
        --bg-3:         #2B2A29;
        --surface:      #3B3A39;
        --surface-2:    #484644;
        --border:       #484644;
        --border-sub:   #3B3A39;
        --text:         #F3F2F1;
        --text-muted:   #C8C6C4;
        --text-dim:     #797775;
        --accent:       #479EF5;
        --accent-h:     #62ABF5;
        --accent-light: rgba(71,158,245,.12);
        --accent-dim:   rgba(71,158,245,.1);
        --ok:           #6BB700;
        --ok-bg:        rgba(107,183,0,.15);
        --ok-text:      #9BD948;
        --warn:         #FFC83D;
        --warn-bg:      rgba(255,200,61,.12);
        --warn-text:    #FFD966;
        --err:          #F1707B;
        --err-bg:       rgba(164,38,44,.2);
        --err-text:     #F4ACB0;
        --shadow:       0 1.6px 3.6px rgba(0,0,0,.3),0 0.3px 0.9px rgba(0,0,0,.25);
      }

      html { scroll-behavior: smooth; }

      body {
        font-family: var(--font-ui);
        font-size: 14px; line-height: 1.6;
        color: var(--text); background: var(--bg);
        -webkit-font-smoothing: antialiased;
        transition: background .2s, color .2s;
      }

      a { color: var(--accent); text-decoration: none; }
      a:hover { color: var(--accent-h); text-decoration: underline; }

      /* HEADER */
      .report-header { background: var(--accent); }
      [data-theme="dark"] .report-header { background: var(--bg-2); border-bottom: 1px solid var(--border); }

      .header-inner {
        max-width: 1440px; margin: 0 auto; padding: 18px 48px;
        display: flex; align-items: center; gap: 16px;
      }
      .header-badge { flex-shrink:0; display:flex; flex-direction:column; align-items:center; gap:3px; }
      .header-badge-icon {
        width:120px; height:34px; background:transparent;
        border-radius:var(--radius); display:flex; align-items:center; justify-content:center;
      }
      .header-badge-icon img { width:100%; height:100%; object-fit:contain; }
      [data-theme="dark"] .header-badge-icon { background: var(--accent-dim); }
      .header-badge-label { font-size:8.5px; letter-spacing:.12em; text-transform:uppercase; font-weight:700; color:rgba(255,255,255,.65); }
      [data-theme="dark"] .header-badge-label { color: var(--text-muted); }
      .header-divider { width:1px; height:32px; flex-shrink:0; background:rgba(255,255,255,.25); }
      [data-theme="dark"] .header-divider { background: var(--border); }
      .header-content { flex:1; min-width:0; }
      .header-eyebrow { font-size:10.5px; letter-spacing:.1em; text-transform:uppercase; font-weight:600; color:rgba(255,255,255,.7); margin-bottom:3px; }
      [data-theme="dark"] .header-eyebrow { color: var(--text-muted); }
      .header-title { font-size:20px; font-weight:700; color:#fff; letter-spacing:-.01em; line-height:1.2; }
      [data-theme="dark"] .header-title { color: var(--text); }
      .header-subtitle { display:flex; align-items:center; gap:12px; flex-wrap:wrap; margin-top:4px; font-size:12px; color:rgba(255,255,255,.65); }
      [data-theme="dark"] .header-subtitle { color: var(--text-muted); }
      .header-pill { display:inline-flex; align-items:center; gap:5px; background:rgba(255,255,255,.18); border-radius:10px; padding:2px 10px; font-size:11px; font-weight:600; color:#fff; }
      [data-theme="dark"] .header-pill { background: var(--surface); color: var(--text-muted); }
      .header-pill-dot { width:6px; height:6px; border-radius:50%; background:#6CCB5F; flex-shrink:0; animation:blink 2.5s ease-in-out infinite; }
      @keyframes blink { 0%,100%{opacity:1} 50%{opacity:.3} }

      /* THEME TOGGLE */
      .theme-toggle { margin-left:auto; flex-shrink:0; display:flex; align-items:center; gap:8px; }
      .theme-toggle-label { font-size:11px; color:rgba(255,255,255,.65); font-weight:500; white-space:nowrap; }
      [data-theme="dark"] .theme-toggle-label { color: var(--text-muted); }
      .toggle-switch { position:relative; width:40px; height:22px; cursor:pointer; flex-shrink:0; }
      .toggle-switch input { opacity:0; width:0; height:0; position:absolute; }
      .toggle-track { position:absolute; inset:0; border-radius:11px; background:rgba(255,255,255,.22); border:1px solid rgba(255,255,255,.3); transition:background var(--t),border-color var(--t); }
      .toggle-switch input:checked + .toggle-track { background:rgba(255,255,255,.9); border-color:transparent; }
      [data-theme="dark"] .toggle-track { background:var(--surface-2); border-color:var(--border); }
      [data-theme="dark"] .toggle-switch input:checked + .toggle-track { background:var(--accent); border-color:var(--accent); }
      .toggle-thumb { position:absolute; top:3px; left:3px; width:14px; height:14px; border-radius:50%; background:#0078D4; pointer-events:none; transition:transform var(--t),background var(--t); }
      .toggle-switch input:checked ~ .toggle-thumb { transform:translateX(18px); }
      [data-theme="dark"] .toggle-thumb { background:var(--text-muted); }
      [data-theme="dark"] .toggle-switch input:checked ~ .toggle-thumb { background:#fff; }

      /* NAV */
      .tab-nav { background:var(--bg-2); border-bottom:1px solid var(--border); position:sticky; top:0; z-index:200; box-shadow:var(--shadow); }
      .tab-nav-inner { max-width:1440px; margin:0 auto; padding:0 48px; display:flex; overflow-x:auto; scrollbar-width:none; }
      .tab-nav-inner::-webkit-scrollbar { display:none; }
      .tablink {
        position:relative; background:transparent; color:var(--text-muted);
        border:none; border-bottom:2px solid transparent;
        padding:0 18px; height:var(--nav-h);
        font-family:var(--font-ui); font-size:13.5px; font-weight:500;
        cursor:pointer; white-space:nowrap; display:flex; align-items:center; gap:6px;
        transition:color var(--t),border-color var(--t),background var(--t);
      }
      .tablink:hover { color:var(--text); background:var(--accent-dim); }
      .tablink.active { color:var(--accent); border-bottom-color:var(--accent); font-weight:600; }

      /* METADATA TAB */
      .meta-info-btn:hover::after {
        content: attr(title);
        position: absolute;
        bottom: -28px;
        left: 50%;
        transform: translateX(-50%);
        background: var(--text);
        color: var(--bg);
        font-size: 11px;
        font-weight: 500;
        padding: 3px 8px;
        border-radius: var(--radius);
        white-space: nowrap;
        pointer-events: none;
        z-index: 999;
      }
      .meta-properties {
        background: var(--bg-2);
        border: 1px solid var(--border);
        border-radius: var(--radius-lg);
        overflow: hidden;
        box-shadow: var(--shadow);
        max-width: 860px;
      }
      .meta-property-row {
        display: grid;
        grid-template-columns: 260px 1fr;
        border-bottom: 1px solid var(--border-sub);
      }
      .meta-property-row:last-child { border-bottom: none; }
      .meta-prop-label {
        display: flex;
        align-items: center;
        gap: 10px;
        padding: 13px 20px;
        background: var(--surface);
        border-right: 1px solid var(--border);
        font-size: 12px;
        font-weight: 600;
        color: var(--text-muted);
        letter-spacing: .01em;
      }
      .meta-prop-label svg { flex-shrink: 0; opacity: .65; }
      .meta-prop-value {
        padding: 13px 20px;
        font-size: 13px;
        font-weight: 500;
        color: var(--text);
        font-family: var(--font-mono);
        word-break: break-all;
      }

      /* MAIN */
      main { max-width:1440px; margin:0 auto; padding:36px 48px 72px; }
      .tabcontent { display:none; }
      .tabcontent.active-tab { display:block; animation:fadeIn .15s ease; }
      @keyframes fadeIn { from{opacity:0;transform:translateY(3px)} to{opacity:1;transform:none} }

      /* SECTION HEADERS */
      .section-header { margin-bottom:28px; padding-bottom:18px; border-bottom:1px solid var(--border); }
      .section-header h2 { font-size:22px; font-weight:700; color:var(--text); letter-spacing:-.015em; margin-bottom:6px; }
      .section-header p { font-size:14px; color:var(--text-muted); max-width:800px; line-height:1.55; }

      .subsection-title {
        font-size:11.5px; font-weight:700; color:var(--text-muted);
        text-transform:uppercase; letter-spacing:.07em;
        margin:32px 0 12px; display:flex; align-items:center; gap:10px;
      }
      .subsection-title::before { content:''; display:inline-block; width:3px; height:14px; background:var(--accent); border-radius:2px; flex-shrink:0; }
      .subsection-title::after { content:''; flex:1; height:1px; background:var(--border); }

      /* TABLES */
      .table-wrap { background:var(--bg-2); border:1px solid var(--border); border-radius:var(--radius-lg); overflow:hidden; overflow-x:auto; margin-bottom:20px; box-shadow:var(--shadow); }
      table { border-collapse:collapse; width:100%; }
      th { background:var(--surface); color:var(--text-muted); font-family:var(--font-ui); font-size:11px; font-weight:700; letter-spacing:.07em; text-transform:uppercase; padding:11px 16px; text-align:left; border-bottom:1px solid var(--border); white-space:nowrap; }
      td { padding:11px 16px; border-bottom:1px solid var(--border-sub); font-size:13.5px; color:var(--text); vertical-align:middle; }
      tr:last-child td { border-bottom:none; }
      tbody tr { transition:background var(--t); }
      tbody tr:hover { background:var(--accent-dim) !important; }

      /* Status cells */
      td[bgcolor='#27AE60'],td[bgcolor='#B4CF66'] { background:var(--ok-bg)!important; color:var(--ok-text)!important; font-weight:600; border-left:3px solid var(--ok); }
      td[bgcolor='#27AE60'] font,td[bgcolor='#B4CF66'] font { color:var(--ok-text)!important; }
      td[bgcolor='#E67E22'],td[bgcolor='#FFEC5C'] { background:var(--warn-bg)!important; color:var(--warn-text)!important; font-weight:600; border-left:3px solid var(--warn); }
      td[bgcolor='#E67E22'] font,td[bgcolor='#FFEC5C'] font { color:var(--warn-text)!important; }
      td[bgcolor='#C0392B'],td[bgcolor='#FF5A33'] { background:var(--err-bg)!important; color:var(--err-text)!important; font-weight:600; border-left:3px solid var(--err); }
      td[bgcolor='#C0392B'] font,td[bgcolor='#FF5A33'] font { color:var(--err-text)!important; }

      /* Vertical table */
      .vertical-table-wrap { max-width:660px; }
      .vertical-table th { width:40%; background:var(--bg-3); border-right:1px solid var(--border); border-bottom:1px solid var(--border-sub); }
      .vertical-table td { background:var(--bg-2); font-family:var(--font-mono); font-size:12.5px; border-bottom:1px solid var(--border-sub); }
      .vertical-table tr:last-child th,.vertical-table tr:last-child td { border-bottom:none; }
      .vertical-table td[bgcolor='#27AE60'],.vertical-table td[bgcolor='#B4CF66'] { background:var(--ok-bg)!important; color:var(--ok-text)!important; border-left:none; }
      .vertical-table td[bgcolor='#E67E22'],.vertical-table td[bgcolor='#FFEC5C'] { background:var(--warn-bg)!important; color:var(--warn-text)!important; border-left:none; }
      .vertical-table td[bgcolor='#C0392B'],.vertical-table td[bgcolor='#FF5A33'] { background:var(--err-bg)!important; color:var(--err-text)!important; border-left:none; }
      .vertical-table td[bgcolor] font { color:inherit!important; }

      /* ALERTS */
      .note-box,.warn-box,.err-box { display:flex; gap:12px; align-items:flex-start; border-radius:var(--radius); padding:13px 16px; font-size:13.5px; line-height:1.55; margin:12px 0 24px; border:1px solid; border-left-width:3px; }
      .note-box { background:var(--accent-light); border-color:rgba(0,120,212,.2); border-left-color:var(--accent); color:var(--accent-h); }
      [data-theme="dark"] .note-box { background:var(--accent-dim); border-color:rgba(71,158,245,.2); border-left-color:var(--accent); color:#90CAF9; }
      .note-box::before { content:'i'; font-weight:700; font-size:12px; color:var(--accent); flex-shrink:0; width:16px; padding-top:1px; text-align:center; }
      .warn-box { background:var(--warn-bg); border-color:rgba(122,94,0,.2); border-left-color:var(--warn); color:var(--warn-text); }
      [data-theme="dark"] .warn-box { border-color:rgba(255,200,61,.2); border-left-color:var(--warn); }
      .warn-box::before { content:'!'; font-weight:700; font-size:12px; color:var(--warn); flex-shrink:0; width:16px; padding-top:1px; text-align:center; }
      .err-box { background:var(--err-bg); border-color:rgba(164,38,44,.2); border-left-color:var(--err); color:var(--err-text); font-weight:500; }
      [data-theme="dark"] .err-box { border-color:rgba(241,112,123,.2); }
      .err-box::before { content:'x'; font-weight:700; font-size:12px; color:var(--err); flex-shrink:0; width:16px; padding-top:1px; text-align:center; }

      /* DC LABEL */
      h4.dc-label { font-size:13.5px; font-weight:600; color:var(--text); margin:28px 0 8px; padding:10px 16px; background:var(--surface); border:1px solid var(--border); border-left:3px solid var(--ok); border-radius:var(--radius); display:flex; align-items:center; gap:8px; }
      h4.dc-label::before { content:''; width:7px; height:7px; border-radius:50%; background:var(--ok); flex-shrink:0; }

      /* SECTION FOOTER */
      .section-footer { margin-top:48px; padding-top:18px; border-top:1px solid var(--border); display:flex; justify-content:flex-end; }
      .back-button { display:inline-flex; align-items:center; gap:5px; font-size:12.5px; font-weight:500; color:var(--text-muted); background:var(--bg-2); border:1px solid var(--border); border-radius:var(--radius); padding:6px 14px; text-decoration:none; transition:all var(--t); }
      .back-button::before { content:'\2191'; font-size:11px; }
      .back-button:hover { color:var(--accent); border-color:var(--accent); background:var(--accent-light); text-decoration:none; }

      /* FOOTER */
      .report-footer { background:var(--surface); border-top:1px solid var(--border); color:var(--text-dim); font-size:12px; text-align:center; padding:18px 48px; letter-spacing:.025em; }
      .report-footer strong { color:var(--text-muted); font-weight:600; }

      /* EXEC TIME */
      #exec-time { display:flex; justify-content:flex-end; margin-bottom:24px; font-size:11.5px; color:var(--text-dim); font-family:var(--font-mono); }
      #exec-time span { background:var(--bg-2); border:1px solid var(--border); border-radius:var(--radius); padding:3px 12px; }

      /* SCROLLBAR */
      ::-webkit-scrollbar { width:5px; height:5px; }
      ::-webkit-scrollbar-track { background:transparent; }
      ::-webkit-scrollbar-thumb { background:var(--border); border-radius:3px; }
      ::-webkit-scrollbar-thumb:hover { background:var(--text-dim); }

      /* RESPONSIVE */
      @media (max-width:900px) {
        .header-inner { padding:16px 20px; flex-wrap:wrap; }
        main { padding:24px 20px 48px; }
        .tab-nav-inner { padding:0 20px; }
        .vertical-table-wrap { max-width:100%; }
      }

      /* TABLE TOOLBAR (Copy / Collapse controls) */
      .table-toolbar {
        display:flex; align-items:center; justify-content:space-between; gap:12px;
        background:var(--surface); border:1px solid var(--border);
        border-radius:var(--radius-lg) var(--radius-lg) 0 0; border-bottom:none;
        padding:8px 12px; margin-bottom:0; user-select:none;
      }
      .table-toolbar.tt-collapsed { border-radius:var(--radius-lg); border-bottom:1px solid var(--border); margin-bottom:20px; }
      .tt-left { display:flex; align-items:center; gap:9px; min-width:0; }
      .tt-toggle-btn {
        display:inline-flex; align-items:center; justify-content:center;
        width:22px; height:22px; flex-shrink:0; padding:0;
        background:var(--bg-2); border:1px solid var(--border); border-radius:var(--radius-sm);
        color:var(--text-muted); cursor:pointer; transition:all var(--t);
      }
      .tt-toggle-btn:hover { color:var(--accent); border-color:var(--accent); background:var(--accent-light); }
      .tt-toggle-btn svg { width:11px; height:11px; transition:transform var(--t); }
      .tt-toggle-btn.tt-is-collapsed svg { transform:rotate(-90deg); }
      .tt-title {
        font-size:12px; font-weight:600; color:var(--text-muted);
        white-space:nowrap; overflow:hidden; text-overflow:ellipsis;
      }
      .tt-rowcount {
        font-size:10.5px; font-weight:500; color:var(--text-dim); background:var(--bg-2);
        border:1px solid var(--border); border-radius:10px; padding:1px 8px; flex-shrink:0;
      }
      .tt-right { display:flex; align-items:center; gap:8px; flex-shrink:0; }
      .tt-copy-btn {
        display:inline-flex; align-items:center; gap:6px;
        background:var(--bg-2); border:1px solid var(--border); border-radius:var(--radius);
        color:var(--text-muted); font-family:var(--font-ui); font-size:11.5px; font-weight:600;
        padding:4px 10px; cursor:pointer; transition:all var(--t);
      }
      .tt-copy-btn:hover { color:var(--accent); border-color:var(--accent); background:var(--accent-light); }
      .tt-copy-btn svg { width:12px; height:12px; flex-shrink:0; }
      .tt-copy-btn.tt-copied { color:var(--ok); border-color:var(--ok); background:var(--ok-bg); }
      .tt-copy-btn.tt-copy-failed { color:var(--err); border-color:var(--err); background:var(--err-bg); }
      .table-wrap.tt-hidden { display:none; }
"@

Add-Content $report "    </style>"
Add-Content $report "  </head>"
Add-Content $report "  <body>"

#----------------------------------------------------------------------------------------------[Header]--------------------------------------------------------

Add-Content $report "  <header class='report-header'>"
Add-Content $report "    <div class='header-inner'>"
Add-Content $report "      <div class='header-badge'>"
Add-Content $report "        <div class='header-badge-icon'><img src='data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHdpZHRoPSI0MDAiIGhlaWdodD0iMzYwIiB2aWV3Qm94PSIwIDAgNDAwIDM2MCI+CgogIDwhLS0gQmFja2dyb3VuZCAtLT4KICA8cmVjdCB3aWR0aD0iNDAwIiBoZWlnaHQ9IjM2MCIgZmlsbD0iI0ZGRkZGRiIvPgoKICA8IS0tIENhbm9weSBoYWxvIC0tPgogIDxlbGxpcHNlIGN4PSIyMDAiIGN5PSIxNzgiIHJ4PSIxMTIiIHJ5PSI2OCIgZmlsbD0iIzM3OEFERCIgb3BhY2l0eT0iMC4wNyIvPgogIDxlbGxpcHNlIGN4PSIyMDAiIGN5PSIxNzgiIHJ4PSIxMTIiIHJ5PSI2OCIgZmlsbD0ibm9uZSIgc3Ryb2tlPSIjMzc4QUREIiBzdHJva2Utd2lkdGg9IjEuMiIgc3Ryb2tlLWRhc2hhcnJheT0iNSA0IiBvcGFjaXR5PSIwLjQ1Ii8+CgogIDwhLS0gQnJhbmNoOiB0cnVuayAtLT4KICA8bGluZSB4MT0iMjAwIiB5MT0iMjQyIiB4Mj0iMjAwIiB5Mj0iMjcyIiBzdHJva2U9IiMxODVGQTUiIHN0cm9rZS13aWR0aD0iNSIgc3Ryb2tlLWxpbmVjYXA9InJvdW5kIi8+CgogIDwhLS0gQnJhbmNoOiBsZXZlbCAxIC0tPgogIDxsaW5lIHgxPSIyMDAiIHkxPSIyNDIiIHgyPSIxNDgiIHkyPSIyMDAiIHN0cm9rZT0iIzE4NUZBNSIgc3Ryb2tlLXdpZHRoPSI0IiBzdHJva2UtbGluZWNhcD0icm91bmQiLz4KICA8bGluZSB4MT0iMjAwIiB5MT0iMjQyIiB4Mj0iMjUyIiB5Mj0iMjAwIiBzdHJva2U9IiMxODVGQTUiIHN0cm9rZS13aWR0aD0iNCIgc3Ryb2tlLWxpbmVjYXA9InJvdW5kIi8+CgogIDwhLS0gQnJhbmNoOiBsZXZlbCAyIGxlZnQgLS0+CiAgPGxpbmUgeDE9IjE0OCIgeTE9IjIwMCIgeDI9IjEwNiIgeTI9IjE2NCIgc3Ryb2tlPSIjMTg1RkE1IiBzdHJva2Utd2lkdGg9IjMiIHN0cm9rZS1saW5lY2FwPSJyb3VuZCIvPgogIDxsaW5lIHgxPSIxNDgiIHkxPSIyMDAiIHgyPSIxNzYiIHkyPSIxNjQiIHN0cm9rZT0iIzE4NUZBNSIgc3Ryb2tlLXdpZHRoPSIzIiBzdHJva2UtbGluZWNhcD0icm91bmQiLz4KCiAgPCEtLSBCcmFuY2g6IGxldmVsIDIgcmlnaHQgLS0+CiAgPGxpbmUgeDE9IjI1MiIgeTE9IjIwMCIgeDI9IjIyNCIgeTI9IjE2NCIgc3Ryb2tlPSIjMTg1RkE1IiBzdHJva2Utd2lkdGg9IjMiIHN0cm9rZS1saW5lY2FwPSJyb3VuZCIvPgogIDxsaW5lIHgxPSIyNTIiIHkxPSIyMDAiIHgyPSIyOTQiIHkyPSIxNjQiIHN0cm9rZT0iIzE4NUZBNSIgc3Ryb2tlLXdpZHRoPSIzIiBzdHJva2UtbGluZWNhcD0icm91bmQiLz4KCiAgPCEtLSBCcmFuY2g6IGxldmVsIDMgKGxlZnQtbGVmdCBzdWJ0cmVlKSAtLT4KICA8bGluZSB4MT0iMTA2IiB5MT0iMTY0IiB4Mj0iODQiICB5Mj0iMTM2IiBzdHJva2U9IiMzNzhBREQiIHN0cm9rZS13aWR0aD0iMi4yIiBzdHJva2UtbGluZWNhcD0icm91bmQiLz4KICA8bGluZSB4MT0iMTA2IiB5MT0iMTY0IiB4Mj0iMTIyIiB5Mj0iMTM2IiBzdHJva2U9IiMzNzhBREQiIHN0cm9rZS13aWR0aD0iMi4yIiBzdHJva2UtbGluZWNhcD0icm91bmQiLz4KCiAgPCEtLSBCcmFuY2g6IGxldmVsIDMgKHJpZ2h0LXJpZ2h0IHN1YnRyZWUpIC0tPgogIDxsaW5lIHgxPSIyOTQiIHkxPSIxNjQiIHgyPSIyNzgiIHkyPSIxMzYiIHN0cm9rZT0iIzM3OEFERCIgc3Ryb2tlLXdpZHRoPSIyLjIiIHN0cm9rZS1saW5lY2FwPSJyb3VuZCIvPgogIDxsaW5lIHgxPSIyOTQiIHkxPSIxNjQiIHgyPSIzMTYiIHkyPSIxMzYiIHN0cm9rZT0iIzM3OEFERCIgc3Ryb2tlLXdpZHRoPSIyLjIiIHN0cm9rZS1saW5lY2FwPSJyb3VuZCIvPgoKICA8IS0tIE5vZGVzOiByb290IC0tPgogIDxjaXJjbGUgY3g9IjIwMCIgY3k9IjI3MiIgcj0iMTEiIGZpbGw9IiMwQzQ0N0MiLz4KICA8Y2lyY2xlIGN4PSIyMDAiIGN5PSIyNzIiIHI9IjciICBmaWxsPSIjMTg1RkE1Ii8+CgogIDwhLS0gTm9kZXM6IGxldmVsIDEgLS0+CiAgPGNpcmNsZSBjeD0iMTQ4IiBjeT0iMjAwIiByPSI5IiBmaWxsPSIjMTg1RkE1Ii8+CiAgPGNpcmNsZSBjeD0iMjUyIiBjeT0iMjAwIiByPSI5IiBmaWxsPSIjMTg1RkE1Ii8+CgogIDwhLS0gTm9kZXM6IGxldmVsIDIgLS0+CiAgPGNpcmNsZSBjeD0iMTA2IiBjeT0iMTY0IiByPSI3LjUiIGZpbGw9IiMzNzhBREQiLz4KICA8Y2lyY2xlIGN4PSIxNzYiIGN5PSIxNjQiIHI9IjcuNSIgZmlsbD0iIzM3OEFERCIvPgogIDxjaXJjbGUgY3g9IjIyNCIgY3k9IjE2NCIgcj0iNy41IiBmaWxsPSIjMzc4QUREIi8+CiAgPGNpcmNsZSBjeD0iMjk0IiBjeT0iMTY0IiByPSI3LjUiIGZpbGw9IiMzNzhBREQiLz4KCiAgPCEtLSBOb2RlczogbGV2ZWwgMyAtLT4KICA8Y2lyY2xlIGN4PSI4NCIgIGN5PSIxMzYiIHI9IjUuNSIgZmlsbD0iIzg1QjdFQiIvPgogIDxjaXJjbGUgY3g9IjEyMiIgY3k9IjEzNiIgcj0iNS41IiBmaWxsPSIjODVCN0VCIi8+CiAgPGNpcmNsZSBjeD0iMjc4IiBjeT0iMTM2IiByPSI1LjUiIGZpbGw9IiM4NUI3RUIiLz4KICA8Y2lyY2xlIGN4PSIzMTYiIGN5PSIxMzYiIHI9IjUuNSIgZmlsbD0iIzg1QjdFQiIvPgoKICA8IS0tIFdvcmRtYXJrIC0tPgogIDx0ZXh0IHg9IjIwMCIgeT0iMzIwIgogICAgICAgIHRleHQtYW5jaG9yPSJtaWRkbGUiCiAgICAgICAgZm9udC1mYW1pbHk9IidTZWdvZSBVSScsICdIZWx2ZXRpY2EgTmV1ZScsIEFyaWFsLCBzYW5zLXNlcmlmIgogICAgICAgIGZvbnQtc2l6ZT0iNDgiCiAgICAgICAgZm9udC13ZWlnaHQ9IjQwMCIKICAgICAgICBsZXR0ZXItc3BhY2luZz0iNSIKICAgICAgICBmaWxsPSIjMEM0NDdDIj5DYW5vcHk8L3RleHQ+CgoKPC9zdmc+Cg==' alt='Canopy Logo' /></div>"
Add-Content $report "        <div class='header-badge-label'>Canopy</div>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='header-divider'></div>"
Add-Content $report "      <div class='header-content'>"
Add-Content $report "        <div class='header-eyebrow'>Active Directory Report</div>"
Add-Content $report "        <div class='header-title'>$Forest</div>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='theme-toggle'>"
Add-Content $report "        <span class='theme-toggle-label' id='theme-label'>Dark Mode</span>"
Add-Content $report "        <label class='toggle-switch' title='Toggle dark/light theme'>"
Add-Content $report "          <input type='checkbox' id='themeToggle' onchange='toggleTheme()'>"
Add-Content $report "          <span class='toggle-track'></span>"
Add-Content $report "          <span class='toggle-thumb'></span>"
Add-Content $report "        </label>"
Add-Content $report "      </div>"
Add-Content $report "    </div>"
Add-Content $report "  </header>"

Add-Content $report "  <nav class='tab-nav'>"
Add-Content $report "    <div class='tab-nav-inner'>"

$button = @'
      <button class="tablink" onclick="openTab('Forest', this)" id="OpenFirst">Forest</button>
'@
Add-Content $report $button
$button = @'
      <button class="tablink" onclick="openTab('Domains', this)">Domains</button>
'@
Add-Content $report $button
$button = @'
      <button class="tablink" onclick="openTab('DomainControllers', this)">Domain Controllers</button>
'@
Add-Content $report $button
$button = @'
      <button class="tablink" onclick="openTab('Security', this)">Security</button>
'@
Add-Content $report $button
$button = @'
      <button class="tablink" onclick="openTab('Inventory', this)">Hardware / Software</button>
'@
Add-Content $report $button
$button = @'
      <button class="tablink" onclick="openTab('ADDetails', this)">Directory Structure & Policies</button>
'@
Add-Content $report $button
$button = @'
      <button class="tablink" onclick="openTab('DHCP', this)">DHCP</button>
'@
Add-Content $report $button

$button = @'
      <button class="tablink" onclick="openTab('DNS', this)">DNS</button>
'@
Add-Content $report $button

$button = @'
      <button class="tablink meta-info-btn" onclick="openTab('Metadata', this)" title="Metadata" style="padding:0 14px; font-size:15px; font-weight:700; letter-spacing:0;">&#9432;</button>
'@
Add-Content $report $button

Add-Content $report "    </div>"
Add-Content $report "  </nav>"

Add-Content $report "  <main>"
Add-Content $report "    <div id='exec-time'></div>"

#-----------------------------------------------------------------------------------------------[Forest Tab]--------------------------------------------------------

Add-Content $report "    <div id='Forest' class='tabcontent'>"
Add-Content $report "      <div class='section-header'>"
Add-Content $report "        <h2>Active Directory Forest</h2>"
Add-Content $report "        <p>Overall view of the Active Directory Forest, including Domains, Domain Controllers, and configured Trusts between domains and forests.</p>"
Add-Content $report "      </div>"

#----------------------------------------------------------------------------------------------[Forest Details]--------------------------------------------------------

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Forest Report: "+$Forest)

Try
    {
        $Fore = Import-Clixml -Path C:\Temp\Canopy\Discovery\Forest.xml

        $ForeName = $Fore.ForestName

        Write-Host 'Analyzing and Reporting Forest: ' -NoNewline
        Write-Host $ForeName -ForegroundColor Magenta

        $Dom = $Fore.Domains
        $RecycleBin = $Fore.RecycleBin
        $ForeMode = $Fore.ForestMode.Value
        $ForeGC = $Fore.GlobalCatalogs
        $ForeSites = $Fore.Sites
        $SPN = $Fore.SPN

        $dupdnsfor = 0
        $dupdnsdom = 0
        Foreach($dup in $Fore.DuplicatedDNSZones)
            {
                if ($dup -like '*DC=ForestDnsZones,*') {$dupdnsfor ++}
                if ($dup -like '*DC=DomainDnsZones,*') {$dupdnsdom ++}
            }

        Add-Content $report "      <p class='subsection-title'>Forest Overview &mdash; $ForeName</p>"
        Add-Content $report "      <div class='table-wrap' style='max-width:680px'>"
        Add-Content $report "        <table class='vertical-table'>"

        Add-Content $report "          <tr><th>Forest Name</th><td>$ForeName</td></tr>"
        Add-Content $report "          <tr><th>Domains</th><td>$Dom</td></tr>"

        Add-Content $report "          <tr><th title='The Forest functional level is out of support. You should raise the Forest functional level as soon as possible to avoid problems.'>Forest Functional Level</th>"
        if ($ForeMode -like '*NT*' -or $ForeMode -like '*2000*' -or $ForeMode -like '*2003*' -or $ForeMode -like '*2008*') {
            Add-Content $report "          <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$ForeMode</font></td></tr>"
        } elseif ($ForeMode -like '*2012*') {
            Add-Content $report "          <td bgcolor=$TableMeadiumColor>$ForeMode</td></tr>"
        } elseif ($ForeMode -like '*2019*' -or $ForeMode -like '*2016*' -or $ForeMode -like '*2022*') {
            Add-Content $report "          <td bgcolor=$TableSuccessColor>$ForeMode</td></tr>"
        } else {
            Add-Content $report "          <td>$ForeMode</td></tr>"
        }

        Add-Content $report "          <tr><th>Global Catalogs</th><td>$ForeGC</td></tr>"

        Add-Content $report "          <tr><th title='Active Directory Recycle Bin is a very useful tool and is recommended to have it enabled.'>Recycle Bin</th>"
        if ($RecycleBin -ne 'Enabled') {
            Add-Content $report "          <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$RecycleBin</font></td></tr>"
        } else {
            Add-Content $report "          <td bgcolor=$TableSuccessColor>$RecycleBin</td></tr>"
        }

        Add-Content $report "          <tr><th>Sites</th><td>$ForeSites</td></tr>"

        Add-Content $report "          <tr><th title='Duplicate SPNs can cause the KDC to generate a service ticket based on the wrong account shared secret, leading to authentication failures.'>Duplicate SPN</th>"
        if ($SPN -ne 'found 0 group of duplicate SPNs.') {
            Add-Content $report "          <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$SPN</font></td></tr>"
        } else {
            Add-Content $report "          <td bgcolor=$TableSuccessColor>$SPN</td></tr>"
        }

        Add-Content $report "          <tr><th title='Active Directory relies heavily on DNS. Duplicate zones can cause numerous issues and should be investigated.'>Duplicated DNS Zones (Forest)</th>"
        if ($dupdnsfor -ge 1) {
            Add-Content $report "          <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$dupdnsfor</font></td></tr>"
        } else {
            Add-Content $report "          <td bgcolor=$TableSuccessColor>$dupdnsfor</td></tr>"
        }

        Add-Content $report "          <tr><th title='Active Directory relies heavily on DNS. Duplicate zones can cause numerous issues and should be investigated.'>Duplicated DNS Zones (Domain)</th>"
        if ($dupdnsdom -ge 1) {
            Add-Content $report "          <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$dupdnsdom</font></td></tr>"
        } else {
            Add-Content $report "          <td bgcolor=$TableSuccessColor>$dupdnsdom</td></tr>"
        }

        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - RecycleBin status: "+$RecycleBin)
        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - End of Forest Reporting phase.")
    }
Catch 
    { 
        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - ------------- Errors found -------------")
        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during catcher: "+$_.Exception.Message)
    }
Finally
    {
        Add-Content $report "        </table>"
        Add-Content $report "      </div>"
    }

Add-Content $report "      <div class='note-box'>Investigate and resolve any issues reported here. Enable every available feature; they were developed by the Microsoft team to help troubleshoot and manage the environment.</div>"

#-------------------------------------------------------------------------------------------------[Trust]--------------------------------------------------------

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Trust reporting")

$Trust = $Fore.Trusts

if($Trust) 
    { 
        try
            {
                Add-Content $report "      <p class='subsection-title'>Active Directory Trusts</p>"
                Add-Content $report "      <div class='table-wrap'>"
                Add-Content $report "        <table>"
                Add-Content $report "          <thead><tr>"
                Add-Content $report "            <th>Source</th>"
                Add-Content $report "            <th>Trusted Domain</th>"
                Add-Content $report "            <th>Direction</th>"
                Add-Content $report "            <th>Trust Type</th>"
                Add-Content $report "            <th>Forest Transitive</th>"
                Add-Content $report "            <th>Intra Forest</th>"
                Add-Content $report "            <th title='SID filtering prevents privilege elevation across trusts. Disabling it is a high-risk configuration.'>SID Filtering</th>"
                Add-Content $report "            <th title='Selective authentication restricts which users can authenticate across the trust. Recommended for external trusts.'>Selective Auth</th>"
                Add-Content $report "            <th title='AES encryption for Kerberos tickets across the trust. Required for modern security.'>AES Keys</th>"
                Add-Content $report "            <th title='RC4 encryption is legacy and weak. Disable if AES is available.'>RC4 Encryption</th>"
                Add-Content $report "            <th title='TGT delegation allows delegation of Kerberos tickets across the trust. Disable unless required.'>TGT Delegation</th>"
                Add-Content $report "          </tr></thead>"
                Add-Content $report "          <tbody>"

                Foreach ($Trusts in $Trust)
                    {
                        $T3Source = $Trusts.Source
                        $T3Target = $Trusts.Target

                        Write-Host 'Analyzing and Reporting Trust Between: ' -NoNewline
                        Write-Host $T3Source -NoNewline -ForegroundColor Magenta
                        Write-Host ' and ' -NoNewline
                        Write-Host $T3Target -ForegroundColor Magenta

                        $T3Dir     = $Trusts.Direction
                        $T3Type    = $Trusts.TrustType
                        $T3Trans   = $Trusts.ForestTransitive
                        $T3Intra   = $Trusts.IntraForest
                        $T3SIDFil  = $Trusts.SIDFilteringForestAware
                        $T3SelAuth = $Trusts.SelectiveAuthentication
                        $T3AES     = $Trusts.UsesAESKeys
                        $T3RC4     = $Trusts.UsesRC4Encryption
                        $T3TGT     = $Trusts.TGTDelegation

                        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Trust Found for: "+$T3Source+ " To "+$T3Target)

                        Add-Content $report "          <tr>"
                        Add-Content $report "            <td>$T3Source</td>"
                        Add-Content $report "            <td>$T3Target</td>"
                        Add-Content $report "            <td>$T3Dir</td>"
                        Add-Content $report "            <td>$T3Type</td>"
                        Add-Content $report "            <td>$T3Trans</td>"
                        Add-Content $report "            <td>$T3Intra</td>"

                        # SID Filtering - enabled is good (green), disabled is a risk (red)
                        if ($T3SIDFil -eq $true -or $T3SIDFil -eq 'True') {
                            Add-Content $report "            <td bgcolor=$TableSuccessColor>Enabled</td>"
                        } else {
                            Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>Disabled</font></td>"
                        }

                        # Selective Authentication - enabled is better for external trusts
                        if ($T3SelAuth -eq $true) {
                            Add-Content $report "            <td bgcolor=$TableSuccessColor>Enabled</td>"
                        } else {
                            Add-Content $report "            <td bgcolor=$TableMeadiumColor>Disabled</td>"
                        }

                        # AES Keys - should be true
                        if ($T3AES -eq $true) {
                            Add-Content $report "            <td bgcolor=$TableSuccessColor>Yes</td>"
                        } else {
                            Add-Content $report "            <td bgcolor=$TableMeadiumColor>No</td>"
                        }

                        # RC4 Encryption - legacy, flag if enabled
                        if ($T3RC4 -eq $true) {
                            Add-Content $report "            <td bgcolor=$TableMeadiumColor>Enabled (legacy)</td>"
                        } else {
                            Add-Content $report "            <td bgcolor=$TableSuccessColor>Disabled</td>"
                        }

                        # TGT Delegation - should be disabled
                        if ($T3TGT -eq $true) {
                            Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>Enabled</font></td>"
                        } else {
                            Add-Content $report "            <td bgcolor=$TableSuccessColor>Disabled</td>"
                        }

                        Add-Content $report "          </tr>"
                    }

                Add-Content $report "          </tbody></table>"
                Add-Content $report "        </div>"
            }
        Catch 
            { 
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - ------------- Errors found -------------")
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during reporting: "+$_.Exception.Message)
            }
        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - End of TRUST Report phase.")
        Add-Content $report "      <div class='note-box'>Review all trusts and validate they are still required. Ensure SID Filtering is enabled to prevent privilege elevation. Enable Selective Authentication on external trusts. Disable TGT Delegation unless explicitly needed. Migrate from RC4 to AES encryption where possible.</div>"
    }
else
    {
        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - No Trusts found.")
        Add-Content $report "      <p class='subsection-title'>Active Directory Trusts</p>"
        Add-Content $report "      <div class='note-box'>No trusts configured. This forest has no incoming or outgoing trust relationships with other domains or forests.</div>"
        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - End of TRUST Report phase.")
    }

Add-Content $report "      <div class='section-footer'><a href='#top' class='back-button'>Back to top</a></div>"
Add-Content $report "    </div>"

#-------------------------------------------------------------------------------------------------------[Domains Tab]--------------------------------------------------------

Add-Content $report "    <div id='Domains' class='tabcontent' style='display:none'>"
Add-Content $report "      <div class='section-header'>"
Add-Content $report "        <h2>Active Directory Domains</h2>"
Add-Content $report "        <p>Overview of existing Active Directory Domains, including AD Objects, Group Policy Objects, and SysVol content.</p>"
Add-Content $report "      </div>"

#-----------------------------------------------------------------------------------------------------------[Domain]--------------------------------------------------------

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Domains Reporting")

Try
    {
        $Global:RODCs = @()
        Foreach ($Domain0 in $Global:DomainNames)
            {
                $Domain1 = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Domain_'+$Domain0+'.xml')

                $Global:RODCs += $Domain1.RODC

                $D2Name = $Domain1.DNSRoot
                if ([string]::IsNullOrWhiteSpace($D2Name)) { $D2Name = $Domain0 }

                Write-Host 'Analyzing and Reporting Domain: ' -NoNewline
                Write-Host $D2Name -ForegroundColor Magenta
                                
                $D2Parent = $Domain1.ParentDomain
                $D2Child = $Domain1.ChildDomains
                $D2Mode = $Domain1.DomainMode
                $D2CompCont = $Domain1.ComputersContainer
                $D2UserCont = $Domain1.UsersContainer
                $D2Count = $Domain1.DCCount 

                if ([string]::IsNullOrWhiteSpace($D2Mode))     { $D2Mode = 'Not collected' }
                if ([string]::IsNullOrWhiteSpace($D2CompCont)) { $D2CompCont = 'Not collected' }
                if ([string]::IsNullOrWhiteSpace($D2UserCont)) { $D2UserCont = 'Not collected' }
                $D2ParentDisplay = if ([string]::IsNullOrWhiteSpace($D2Parent)) { 'None (root domain)' } else { $D2Parent }
                $D2ChildDisplay  = if ([string]::IsNullOrWhiteSpace($D2Child))  { 'None' } else { $D2Child }

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Reporting the following domain: "+$D2Name)

                Add-Content $report "      <p class='subsection-title'>$D2Name</p>"
                Add-Content $report "      <div class='table-wrap' style='max-width:680px'>"
                Add-Content $report "        <table class='vertical-table'>"

                Add-Content $report "          <tr><th>Topology</th>"
                if ($Domain1.Children.Count -eq '' -and $Domain1.Parent.Count -eq '') {
                    Add-Content $report "          <td>Single-Domain</td></tr>"
                } elseif ($Domain1.Count -ge 2 -and $Domain1.Children.Count -ge 2 -and $Trust1.ForestTransitive.Count -eq '') {
                    Add-Content $report "          <td>Multi-Domain</td></tr>"
                } elseif ($Domain1.Count -ge 2 -and $Domain1.Children.Count -ge 2 -and $Trust1.ForestTransitive.Count -ne '') {
                    Add-Content $report "          <td>Multi-Forest</td></tr>"
                } else {
                    Add-Content $report "          <td></td></tr>"
                }

                Add-Content $report "          <tr><th>Forest Name</th><td>$ForeName</td></tr>"
                Add-Content $report "          <tr><th>Domain Name</th><td>$D2Name</td></tr>"
                Add-Content $report "          <tr><th>Domain Controllers</th><td>$D2Count</td></tr>"
                Add-Content $report "          <tr><th>Parent Domain</th><td>$D2ParentDisplay</td></tr>"
                Add-Content $report "          <tr><th>Child Domain</th><td>$D2ChildDisplay</td></tr>"

                Add-Content $report "          <tr><th title='The Domain functional level is out of support. You should raise the Domain functional level as soon as possible to avoid problems.'>Domain Functional Level</th>"
                if ($D2Mode -like '*NT*' -or $D2Mode -like '*2000*' -or $D2Mode -like '*2003*') {
                    Add-Content $report "          <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$D2Mode</font></td></tr>"
                } elseif ($D2Mode -like '*2008*' -and $D2Mode -notlike '*2008R2*') {
                    Add-Content $report "          <td bgcolor=$TableMeadiumColor>$D2Mode</td></tr>"
                } elseif ($D2Mode -like '*2012*' -or $D2Mode -like '*2016*') {
                    Add-Content $report "          <td bgcolor=$TableMeadiumColor>$D2Mode</td></tr>"
                } elseif ($D2Mode -like '*2019*' -or $D2Mode -like '*2022*' -or $D2Mode -like '*2025*') {
                    Add-Content $report "          <td bgcolor=$TableSuccessColor>$D2Mode</td></tr>"
                } else {
                    Add-Content $report "          <td>$D2Mode</td></tr>"
                }

                Add-Content $report "          <tr><th>Default Computer Container</th><td>$D2CompCont</td></tr>"
                Add-Content $report "          <tr><th>Default User Container</th><td>$D2UserCont</td></tr>"
            }
    }
Catch 
    { 
        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - ------------- Errors found -------------")
        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during reporting: "+$_.Exception.Message)
    }
Finally
    {
        Add-Content $report "        </table>"
        Add-Content $report "      </div>"
    }
Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - End of Domain phase.")

Add-Content $report "      <div class='note-box'>Domain design must be as clear as possible and always based on best practices. Consult <a href='https://docs.microsoft.com/en-us/windows-server/identity/ad-ds/plan/creating-a-site-design' target='_blank' rel='external'>Creating a Site Design</a> and <a href='https://docs.microsoft.com/en-us/windows-server/identity/ad-ds/plan/determining-the-number-of-domains-required' target='_blank' rel='external'>Determining the Number of Domains Required</a> before adding any new Domains.</div>"

#----------------------------------------------------------------------------------------------------------[Sysvol]--------------------------------------------------------

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting SysVol Reporting")

Add-Content $report "      <p class='subsection-title'>SYSVOL Folder Content</p>"
Add-Content $report "      <div class='table-wrap'>"
Add-Content $report "        <table>"
Add-Content $report "          <thead><tr>"
Add-Content $report "            <th>Domain</th>"
Add-Content $report "            <th title='Files in SYSVOL are replicated to every Domain Controller. Ensure only necessary files are present.'>Extension</th>"
Add-Content $report "            <th>File Count</th>"
Add-Content $report "            <th>Size (MB)</th>"
Add-Content $report "          </tr></thead>"
Add-Content $report "          <tbody>"

Foreach ($Domain in $Global:DomainNames) 
    {
        Try 
            {
                $Domain2 = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Domain_'+$Domain+'.xml')
                $SYSVOL = $Domain2.SysVolContent

                Write-Host 'Analyzing and Reporting: ' -NoNewline
                Write-Host $SYSVOL.count -NoNewline -ForegroundColor Magenta
                Write-Host ' File Types in SYSVOL of: ' -NoNewline
                Write-Host $Domain -ForegroundColor Magenta

                Foreach ($Sys in $SYSVOL)
                    {
                        $EXTDOM = $Domain
                        $SYSEXT = $sys.Extension
                        $SYSCOUNT = $sys.Count
                        $SYSSIZE = $sys.'TotalSize (MB)'

                        if ($SYSSIZE -ge 0.01)
                            {
                                Add-Content $report "          <tr>"
                                Add-Content $report "            <td>$EXTDOM</td>"

                                if ($SYSEXT -notin ('.bat','.exe','.nix','.vbs','.pol','.reg','.xml','.admx','.adml','.inf','.ini','.adm','.kix','.msi','.ps1','.cmd','.ico'))
                                    {
                                        Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$SYSEXT</font></td>"
                                    }
                                else  
                                    {
                                        Add-Content $report "            <td>$SYSEXT</td>"
                                    }
                                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - "+$SYSEXT+" extension found, total of: "+$SYSCOUNT+" files ("+$SYSSIZE+")")
                                Add-Content $report "            <td>$SYSCOUNT</td>"

                                if ($sys.Totalsize -ge 839436544)
                                    {
                                        Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$SYSSIZE</font></td>"
                                    }
                                else  
                                    { 
                                        Add-Content $report "            <td>$SYSSIZE</td>"
                                    }
                                Add-Content $report "          </tr>"
                            }
                    }        
            }
        Catch 
            { 
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - ------------- Errors found -------------")
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during reporting: "+$_.Exception.Message)
            }
    }

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - End of SYSVol Reporting")
Add-Content $report "          </tbody></table>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='note-box'>SYSVOL contains Group Policy files and scripts replicated between Domain Controllers. Keep only essential files and maintain the folder size at the minimum.</div>"

#---------------------------------------------------------------------------------------------------[Users]--------------------------------------------------------

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting User Accounts Reporting")

Add-Content $report "      <p class='subsection-title'>User Accounts</p>"
Add-Content $report "      <div class='table-wrap'>"
Add-Content $report "        <table>"
Add-Content $report "          <thead><tr>"
Add-Content $report "            <th>Domain</th>"
Add-Content $report "            <th>Total Users</th>"
Add-Content $report "            <th>Enabled</th>"
Add-Content $report "            <th>Disabled</th>"
Add-Content $report "            <th title='Reversible encryption allows attackers who break encryption to sign in using compromised accounts.'>Reversible Encryption</th>"
Add-Content $report "            <th title='Accounts with blank passwords allowed, even with a valid domain password policy.'>Password Not Required</th>"
Add-Content $report "            <th title='Mandated password changes drive weaker passwords. Microsoft recommends MFA instead.'>Password Never Expires</th>"
Add-Content $report "            <th title='DES uses a 56-bit key and is now highly insecure. Accounts using DES are at significant risk.'>Kerberos DES</th>"
Add-Content $report "          </tr></thead>"
Add-Content $report "          <tbody>"

Foreach ($Domain in $Global:DomainNames)
    {
        Try
            {
                $UsDomain = $Domain
                $Usrs = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Domain_'+$Domain+'.xml')

                $AllUsers = ($Usrs.Users | Where-Object {$_.Name -eq 9}).Count
                $UsersDisabled = ($Usrs.Users | Where-Object {$_.Name -eq 1}).Count
                $UsersEnabled = (($Usrs.Users | Where-Object {$_.Name -eq 9}).Count - ($Usrs.Users | Where-Object {$_.Name -eq 1}).Count)
                $UsersDES = ($Usrs.Users | Where-Object {$_.Name -eq 21}).Count
                $UsersReversePWD = ($Usrs.Users | Where-Object {$_.Name -eq 7}).Count
                $UsersPWDNotReq = ($Usrs.Users | Where-Object {$_.Name -eq 5}).Count
                $UsersPWDNeverExpire = ($Usrs.Users | Where-Object {$_.Name -eq 16}).Count

                Write-Host ('Analyzing and Reporting: ') -NoNewline
                Write-Host $AllUsers -NoNewline -ForegroundColor Magenta
                Write-Host ' User Accounts in the Domain: ' -NoNewline
                Write-Host $Domain -ForegroundColor Magenta

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Inventoring User Accounts in the Domain: "+$UsDomain)
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Total users found: "+$AllUsers)

                Add-Content $report "          <tr>"
                Add-Content $report "            <td>$Domain</td>"
                Add-Content $report "            <td>$AllUsers</td>"
                Add-Content $report "            <td>$UsersEnabled</td>"
                Add-Content $report "            <td>$UsersDisabled</td>"

                if ($UsersReversePWD -eq 0) { Add-Content $report "            <td bgcolor=$TableSuccessColor>0</td>" }
                else { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$UsersReversePWD</font></td>" }

                if ($UsersPWDNotReq -eq 0) { Add-Content $report "            <td bgcolor=$TableSuccessColor>0</td>" }
                else { Add-Content $report "            <td bgcolor=$TableMeadiumColor>$UsersPWDNotReq</td>" }

                if ($UsersPWDNeverExpire -eq 0) { Add-Content $report "            <td bgcolor=$TableSuccessColor>0</td>" }
                else { Add-Content $report "            <td bgcolor=$TableMeadiumColor>$UsersPWDNeverExpire</td>" }

                if ($UsersDES -eq 0) { Add-Content $report "            <td bgcolor=$TableSuccessColor>0</td>" }
                else { Add-Content $report "            <td bgcolor=$TableMeadiumColor>$UsersDES</td>" }

                Add-Content $report "          </tr>"
            }
        Catch 
            { 
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - ------------- Errors were found  -------------")
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during reporting: "+$_.Exception.Message)
            }
    }

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - User Accounts Reporting finished")
Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - End of User Account phase.")

Add-Content $report "          </tbody></table>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='note-box'>Per <a href='https://docs.microsoft.com/en-us/azure-advanced-threat-protection/atp-cas-isp-unsecure-account-attributes' target='_blank' rel='external'>Security assessment: Unsecure account attributes</a>, all security counters should be <strong>0</strong> or as low as possible.</div>"

#---------------------------------------------------------------------------------------------------[Computer Accounts]--------------------------------------------------------

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Computer Accounts reporting")

Add-Content $report "      <p class='subsection-title'>Computer Accounts</p>"
Add-Content $report "      <div class='table-wrap'>"
Add-Content $report "        <table>"
Add-Content $report "          <thead><tr>"
Add-Content $report "            <th>Domain</th>"
Add-Content $report "            <th>Total Computers</th>"
Add-Content $report "            <th>Workstations</th>"
Add-Content $report "            <th>Servers</th>"
Add-Content $report "            <th title='Computers running unsupported OS. Windows Vista and older are out of support.'>Unsupported Workstations</th>"
Add-Content $report "            <th title='Servers running unsupported OS. Windows Server 2008 R2 and older are out of support.'>Unsupported Servers</th>"
Add-Content $report "          </tr></thead>"
Add-Content $report "          <tbody>"

Foreach ($Domain in $Global:DomainNames) 
    {
        Try
            {
                $PC = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Domain_'+$Domain+'.xml')
                $PCAll = $PC.Computers
                $PCAll = [System.Collections.ArrayList]$PCAll
                $PCAll.RemoveAt(0)
                $PCAllC = $PCAll.Count

                Write-Host ('Analyzing and Reporting: ') -NoNewline
                Write-Host $PCAllC -NoNewline -ForegroundColor Magenta
                Write-Host ' Computer Accounts in the Domain: ' -NoNewline
                Write-Host $Domain -ForegroundColor Magenta
                
                $PCServer = ($PCAll | Where-Object {$_ -like '* Server*'}).Count
                $PCWS = ($PCAll | Where-Object {$_ -notlike '* Server*'}).Count
                $PCServerUnsupp = ($PCAll | Where-Object {$_ -like '* Server*'} | Where-Object {$_ -like '* NT*' -or $_ -like '*2000*' -or $_ -like '*2003*' -or $_ -like '*2008*'}).Count
                $PCWSUnsupp = ($PCAll | Where-Object {$_ -notlike '* Server*'} | Where-Object {$_ -like '* NT*' -or $_ -like '*2000*' -or $_ -like '* 95*' -or $_ -like '* 7*' -or $_ -like '* 8 *' -or $_ -like '* 98*' -or $_ -like '*XP*' -or $_ -like '* Vista*'}).Count

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Reporting Computer Accounts in the Domain: "+$Domain)
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Total Computers found: "+$PCAllC)

                Add-Content $report "          <tr>"
                Add-Content $report "            <td>$Domain</td>"
                Add-Content $report "            <td>$PCAllC</td>"
                Add-Content $report "            <td>$PCWS</td>"
                Add-Content $report "            <td>$PCServer</td>"

                if ($PCWSUnsupp -eq '' -or $PCWSUnsupp -eq 0) { Add-Content $report "            <td bgcolor=$TableSuccessColor>0</td>" }
                else { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$PCWSUnsupp</font></td>" }

                if ($PCServerUnsupp -eq '' -or $PCServerUnsupp -eq 0) { Add-Content $report "            <td bgcolor=$TableSuccessColor>0</td>" }
                else { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$PCServerUnsupp</font></td>" }

                Add-Content $report "          </tr>"
            }
        Catch 
            { 
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - ------------- Errors were found  -------------")
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during reporting: "+$_.Exception.Message)
            }
    }

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Computer Accounts Reporting finished")
Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - End of Computer Account phase.")

Add-Content $report "          </tbody></table>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='note-box'>Verify unsupported versions of Windows. See: <a href='https://docs.microsoft.com/en-us/lifecycle/overview/product-end-of-support-overview' target='_blank' rel='external'>Product end of support overview</a> and <a href='https://support.microsoft.com/en-us/help/13853/windows-lifecycle-fact-sheet' target='_blank' rel='external'>Windows lifecycle fact sheet</a>.</div>"

#---------------------------------------------------------------------------------------------------[Tiering]--------------------------------------------------------

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Groups Reporting")

Add-Content $report "      <p class='subsection-title'>Active Directory Tier 0 Group Members</p>"
Add-Content $report "      <div class='table-wrap'>"
Add-Content $report "        <table>"
Add-Content $report "          <thead><tr>"
Add-Content $report "            <th>Domain</th>"
Add-Content $report "            <th>Group Name</th>"
Add-Content $report "            <th title='Principle of least privilege: Users should only have permissions necessary for their duties.'>Members</th>"
Add-Content $report "          </tr></thead>"
Add-Content $report "          <tbody>"

$Groups = @('Domain Admins','Schema Admins','Enterprise Admins','Server Operators','Account Operators','Administrators','Backup Operators','Print Operators','Domain Controllers','Read-only Domain Controllers','Group Policy Creator Owners','Cryptographic Operators','Distributed COM Users')

Foreach ($Domain in $Global:DomainNames) 
    {
        Try
            {
                $Grp = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Domain_'+$Domain+'.xml')
                $Grp = $Grp.AdminGroups

                Foreach ($gp in $Groups)
                    {
                        $GpTemp = 0
                        $GpTemp = $Grp.($gp)
                        $CritGrp = 0

                        if ($gp -in ('Schema Admins','Domain Controllers','Read-only Domain Controllers','Cryptographic Operators','Distributed COM Users')) {$CritGrp ++}
                        $GCounter = $GpTemp
                        $GName = $gp

                        Add-Content $report "          <tr>"
                        Add-Content $report "            <td>$Domain</td>"
                        Add-Content $report "            <td>$GName</td>"

                        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Inventoring Group: "+$GName)
                        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Total members found: "+$GCounter)

                        if ($GCounter -ge 1 -and $CritGrp -ge 1) {
                            Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$GCounter</font></td>"
                        } elseif ($GCounter -ge 2 -and $CritGrp -eq 0) {
                            Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$GCounter</font></td>"
                        } else {
                            Add-Content $report "            <td>$GCounter</td>"
                        }
                        Add-Content $report "          </tr>"
                    } 
            }
        Catch 
            { 
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - ------------- Errors were found -------------")
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during reporting: "+$_.Exception.Message)
            }
    }

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Domain Groups Inventory finished")
Add-Content $report "          </tbody></table>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='note-box'>Schema Admins should remain empty until a schema change is required, then cleared immediately after. Review <a href='https://docs.microsoft.com/en-us/windows-server/identity/ad-ds/plan/security-best-practices/implementing-least-privilege-administrative-models' target='_blank' rel='external'>Implementing Least-Privilege Administrative Models</a>.</div>"

#---------------------------------------------------------------------------------------------------[GPOs]--------------------------------------------------------

Add-Content $report "      <div class='section-header' style='margin-top:40px'>"
Add-Content $report "        <h2>Group Policy Objects</h2>"
Add-Content $report "        <p>Ensure GPO conflicts are avoided and backups are taken regularly. Use <a href='https://docs.microsoft.com/en-us/powershell/module/grouppolicy/backup-gpo?view=win10-ps' target='_blank' rel='external'>Backup-GPO</a> on a schedule.</p>"
Add-Content $report "      </div>"

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting GPOs Reporting")

Foreach ($Domain in $Global:DomainNames) 
    {
        Try
            {
                [xml]$XmlDocument = Get-Content -Path ('C:\Temp\Canopy\Discovery\GPOs_'+$Domain+'.XML')
                $Gpos = $XmlDocument.report.gpo
                $GPOall = $Gpos.count

                Write-Host ('Analyzing and Reporting: ') -NoNewline
                Write-Host $GPOall -NoNewline -ForegroundColor Magenta
                Write-Host ' GPOs in the Domain: ' -NoNewline
                Write-Host $Domain -ForegroundColor Magenta

                Add-Content $report "      <p class='subsection-title'>$Domain &mdash; $GPOall Group Policy Objects</p>"
                Add-Content $report "      <div class='table-wrap'>"
                Add-Content $report "        <table>"
                Add-Content $report "          <thead><tr>"
                Add-Content $report "            <th>Domain</th>"
                Add-Content $report "            <th>GPO Name</th>"
                Add-Content $report "            <th title='Empty GPOs waste resources and contribute to environment disorganisation.'>No Settings</th>"
                Add-Content $report "            <th title='Unlinked GPOs are replicated across all DCs unnecessarily.'>Unlinked</th>"
                Add-Content $report "            <th title='Disabling a GPO link stops it from being processed. Delete the link instead.'>Disabled Link</th>"
                Add-Content $report "            <th title='Only the Default Domain Policy should be set at the domain level.'>Linked at Domain Level</th>"
                Add-Content $report "            <th title='Disable Computer/User configuration if the GPO contains no settings for those resources.'>Useless Config Enabled</th>"
                Add-Content $report "            <th>Last Modified</th>"
                Add-Content $report "          </tr></thead>"
                Add-Content $report "          <tbody>"

                Foreach ($gpo in $gpos)
                    {
                        $GpoName = $Gpo.Name
                        $GpoADVer0 = $Gpo | Where-Object {$_.User.VersionDirectory -eq 0 -and $_.Computer.VersionDirectory -eq 0}
                        $GposNoLink = $GPO | Where-Object {!$_.LinksTo}
                        $GPOLinkRoot = $GPO | Where-Object {$_.Linksto.SOMPath -eq $Domain}
                        $GPOUserEnabled = $GPO | Where-Object {$_.User.enabled -eq 'true' -and !$_.User.ExtensionData} 
                        $GPODisabledLink = $GPO | Where-Object {$_.LinksTo.Enabled -eq $false}
                        $GPOComputerEnabled = $GPO | Where-Object {$_.Computer.enabled -eq 'true' -and !$_.Computer.ExtensionData}
                        $GpoModDate = [Convert]::ToDateTime($Gpo.ModifiedTime, [System.Globalization.DateTimeFormatInfo]::CurrentInfo)
                            
                        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Inventoring the Following GPO: "+$GpoName)

                        if($GpoADVer0 -or $GposNoLink -or $GPOLinkRoot -or $GPOUserEnabled -or $GPOComputerEnabled)
                            {
                                Add-Content $report "          <tr>"
                                Add-Content $report "            <td>$Domain</td>"
                                Add-Content $report "            <td>$GpoName</td>"

                                if($GpoADVer0) { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>Yes</font></td>" }
                                else { Add-Content $report "            <td bgcolor=$TableSuccessColor>No</td>" }

                                if($GposNoLink) { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>Yes</font></td>" }
                                else { Add-Content $report "            <td bgcolor=$TableSuccessColor>No</td>" }

                                if($GPODisabledLink) { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>Yes</font></td>" }
                                else { Add-Content $report "            <td bgcolor=$TableSuccessColor>No</td>" }

                                if($GPOLinkRoot) { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>Yes</font></td>" }
                                else { Add-Content $report "            <td bgcolor=$TableSuccessColor>No</td>" }

                                if($GPOUserEnabled) { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>User</font></td>" }
                                elseif($GPOComputerEnabled) { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>Computer</font></td>" }
                                else { Add-Content $report "            <td>&mdash;</td>" }

                                Add-Content $report "            <td>$GpoModDate</td>"
                                Add-Content $report "          </tr>"
                            }
                    }

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - GPOs Inventory finished")
            }
        Catch 
            { 
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - ------------- Errors were found during the GPO Inventoring -------------")
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during reporting: "+$_.Exception.Message)
            }
        Finally
            {
                Add-Content $report "          </tbody></table>"
                Add-Content $report "      </div>"
                Add-Content $report "      <div class='note-box'>Investigate and resolve issues listed above. For guidance, see <a href='https://activedirectorypro.com/group-policy-best-practices/' target='_blank' rel='external'>15 Group Policy Best Practices</a>.</div>"
            }
    }

Add-Content $report "      <div class='section-footer'><a href='#top' class='back-button'>Back to top</a></div>"
Add-Content $report "    </div>"

#---------------------------------------------------------------------------------------------------[Domain Controllers Tab]--------------------------------------------------------

Add-Content $report "    <div id='DomainControllers' class='tabcontent' style='display:none'>"
Add-Content $report "      <div class='section-header'>"
Add-Content $report "        <h2>Domain Controller Health</h2>"
Add-Content $report "        <p>Detailed view of Domain Controller health. Investigate and resolve any issues here first, as DC health is vital to the entire environment.</p>"
Add-Content $report "      </div>"

#---------------------------------------------------------------------------------------------------[Domain Controller]--------------------------------------------------------

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Domain Controllers Reporting")

Add-Content $report "      <p class='subsection-title'>Domain Controllers &mdash; $Forest</p>"
Add-Content $report "      <div class='table-wrap'>"
Add-Content $report "        <table>"
Add-Content $report "          <thead><tr>"
Add-Content $report "            <th>Domain</th>"
Add-Content $report "            <th>Hostname</th>"
Add-Content $report "            <th>Type</th>"
Add-Content $report "            <th>IPv4 Address</th>"
Add-Content $report "            <th>SMB v1</th>"
Add-Content $report "            <th>Global Catalog</th>"
Add-Content $report "            <th>Operating System</th>"
Add-Content $report "            <th>Build</th>"
Add-Content $report "            <th>FSMO Roles</th>"
Add-Content $report "            <th>Site</th>"
Add-Content $report "          </tr></thead>"
Add-Content $report "          <tbody>"

$svcchannel = 0

Write-Host 'Analyzing and Reporting: ' -NoNewline
Write-Host $Global:DCs.Count -ForegroundColor Magenta -NoNewline
Write-Host ' Domain Controllers..'

foreach ($DC in $Global:DCs)
    {
        Try
            {
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Start Reporting of: "+$DC)

                $DCD = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$DC+'.xml')    

                Remove-Variable DCReadOnly -ErrorAction SilentlyContinue
                Remove-Variable DCIP -ErrorAction SilentlyContinue
                Remove-Variable SMBv1 -ErrorAction SilentlyContinue
                Remove-Variable DCGC -ErrorAction SilentlyContinue
                Remove-Variable DCOS -ErrorAction SilentlyContinue
                Remove-Variable DCOSD -ErrorAction SilentlyContinue
                Remove-Variable FSMO -ErrorAction SilentlyContinue
                Remove-Variable Site -ErrorAction SilentlyContinue

                $Domain = $DCD.Domain
                $DCHostName = $DC
                $DCReadOnly = if($DC -in $Global:RODCs){$true}else{$false}
                $DCIP = $DCD.IPv4Address
                $SMBv1 = $DCD.InstalledFeatures
                $DCGC = $DCD.IsGlobalCatalog
                $DCOS = $DCD.OperatingSystem
                $DCOSD = $DCD.OperatingSystemVersion
                $FSMO = $DCD.OperationMasterRoles
                $Site = $DCD.Site

                Add-Content $report "          <tr>"
                Add-Content $report "            <td>$Domain</td>"
                Add-Content $report "            <td>$DCHostName</td>"

                if($DCReadOnly -eq '1') { Add-Content $report "            <td>RODC</td>" }
                else { Add-Content $report "            <td>Full DC</td>" }

                Add-Content $report "            <td>$DCIP</td>"

                if (!$SMBv1 -or $SMBv1 -eq 'False' -or $SMBv1 -eq $false -or $SMBv1.EnableSMB1Protocol -eq 'False' -or !$SMBv1.EnableSMB1Protocol) {
                    Add-Content $report "            <td bgcolor=$TableSuccessColor>Disabled</td>"
                } else {
                    Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>Enabled</font></td>"
                }

                Add-Content $report "            <td>$DCGC</td>"
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Reporting Operating System Version of: "+$DCHostName)

                if ($DCOS -like '* NT*' -or $DCOS -like '* 2000*' -or $DCOS -like '* 2003*' -or $DCOS -like '* 2008*') {
                    Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$DCOS</font></td>"
                } elseif ($DCOS -like '* 2012*' -or $DCOS -like '* 2016*') {
                    Add-Content $report "            <td bgcolor=$TableMeadiumColor>$DCOS</td>"
                } elseif ($DCOS -like '* 2019*' -or $DCOS -like '* 2022*') {
                    Add-Content $report "            <td bgcolor=$TableSuccessColor>$DCOS</td>"
                } else {
                    Add-Content $report "            <td>$DCOS</td>"
                }

                if (($DCOS -eq 'Windows Server Standard' -or $DCOS -eq 'Windows Server Datacenter') -and $DCOSD -notin $SupBuilds) {
                    $svcchannel ++
                    Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$DCOSD</font></td>"
                } elseif (($DCOS -eq 'Windows Server Standard' -or $DCOS -eq 'Windows Server Datacenter') -and $DCOSD -in $SupBuilds) {
                    $svcchannel ++
                    Add-Content $report "            <td bgcolor=$TableSuccessColor>$DCOSD</td>"
                } else {
                    Add-Content $report "            <td>$DCOSD</td>"
                }

                Add-Content $report "            <td>$FSMO</td>"
                Add-Content $report "            <td>$Site</td>"
                Add-Content $report "          </tr>"
            }
        Catch 
            { 
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - ------------- Errors found -------------")
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during reporting: "+$_.Exception.Message)    
            }
    }

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Domain Controllers Reporting finished")
Add-Content $report "          </tbody></table>"
Add-Content $report "      </div>"

if ($SvcChannel -ge 1) {
    Add-Content $report "      <div class='warn-box'>Domain Controllers running the Semi-Annual Servicing Channel were found. These have a significantly shorter lifecycle. See <a href='https://docs.microsoft.com/en-us/windows-server/get-started-19/servicing-channels-19' target='_blank' rel='external'>Windows Server servicing channels</a>.</div>"
}
Add-Content $report "      <div class='note-box'>Keep a reasonable number of Domain Controllers and maintain supported Windows versions. Unsupported OS versions increase the attack surface of Active Directory.</div>"

#---------------------------------------------------------------------------------------------------[NTP]--------------------------------------------------------

Write-Host 'Analyzing and Reporting NTP settings..'
Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting NTP Reporting")

Add-Content $report "      <p class='subsection-title'>NTP Configuration &mdash; $Forest</p>"
Add-Content $report "      <div class='table-wrap'>"
Add-Content $report "        <table>"
Add-Content $report "          <thead><tr>"
Add-Content $report "            <th>Domain</th>"
Add-Content $report "            <th>Domain Controller</th>"
Add-Content $report "            <th>FSMO</th>"
Add-Content $report "            <th>NTP Source</th>"
Add-Content $report "            <th>Last Successful Sync</th>"
Add-Content $report "            <th>Stratum</th>"
Add-Content $report "            <th>Type</th>"
Add-Content $report "          </tr></thead>"
Add-Content $report "          <tbody>"

foreach ($DC in $Global:DCs)
    {
        Try 
            {
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Start NTP Reporting of: "+$DC)

                $DCD = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$DC+'.xml')

                $Domain = $DCD.Domain
                $DCHostName = $DC
                $DCNTPStatus = $DCD.NTPStatus
                $DCNTPConf = $DCD.NTPConf

                $DCNTPSource = ($DCNTPStatus | Select-String -Pattern 'Source:').ToString().replace('Source: ','')
                $DCNTPLastSync = [string]($DCNTPStatus | Select-String -Pattern 'Last Successful Sync Time:')
                $DCNTPLastSync = [string]$DCNTPLastSync.replace('Last Successful Sync Time:','')
                $DCNTPStratum = ($DCNTPStatus | Select-String -Pattern 'Stratum:').ToString().replace('Stratum: ','')
                $DCNTPType = ($DCNTPConf | Select-String -Pattern 'Type:').ToString().replace('Type: ','')

                Add-Content $report "          <tr>"
                Add-Content $report "            <td>$Domain</td>"
                Add-Content $report "            <td>$DCHostName</td>"

                if ($DCD.OperationMasterRoles -like '*PDC*') { Add-Content $report "            <td>PDC Emulator</td>" }
                else { Add-Content $report "            <td>&mdash;</td>" }

                Add-Content $report "            <td>$DCNTPSource</td>"
                Add-Content $report "            <td>$DCNTPLastSync</td>"
                Add-Content $report "            <td>$DCNTPStratum</td>"
                Add-Content $report "            <td>$DCNTPType</td>"
                Add-Content $report "          </tr>"
            }
        Catch 
            { 
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - ------------- Errors found -------------")
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during reporting: "+$_.Exception.Message)
            }
    }

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - NTP Reporting finished")
Add-Content $report "          </tbody></table>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='note-box'>Active Directory health depends on accurate time synchronisation. Ensure W32TM is correctly configured, especially on the PDC Emulator.</div>"

#---------------------------------------------------------------------------------------------------[SYSVOL Replication Type]--------------------------------------------------------

Write-Host 'Analyzing and Reporting SYSVOL Replication and AD Replication Health..'
Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting SYSVOL Replication Type Reporting")

Add-Content $report "      <div class='section-header' style='margin-top:40px'>"
Add-Content $report "        <h2>Replication Health</h2>"
Add-Content $report "        <p>SYSVOL replication mechanism per Domain Controller and AD replication partner health. FRS is legacy and should be migrated to DFSR. Replication failures indicate AD convergence issues.</p>"
Add-Content $report "      </div>"

# SYSVOL Migration State (forest-wide from dfsrmig)
$ForestDataRepl = Import-Clixml -Path 'C:\Temp\Canopy\Discovery\Forest.xml' -ErrorAction SilentlyContinue
if ($ForestDataRepl.SysVolMigration) {
    $MigState = ($ForestDataRepl.SysVolMigration | Select-String -Pattern 'Eliminated|Redirected|Prepared|Start|Error').ToString()
    Add-Content $report "      <p class='subsection-title'>SYSVOL Migration State (Forest-wide)</p>"
    Add-Content $report "      <div class='table-wrap' style='max-width:720px'>"
    Add-Content $report "        <table class='vertical-table'>"
    if ($MigState -like '*Eliminated*') {
        Add-Content $report "          <tr><th>Migration State</th><td bgcolor=$TableSuccessColor>Eliminated (Full DFSR)</td></tr>"
    } elseif ($MigState -like '*Redirected*') {
        Add-Content $report "          <tr><th>Migration State</th><td bgcolor=$TableMeadiumColor>Redirected (DFSR active, FRS not yet removed)</td></tr>"
    } elseif ($MigState -like '*Prepared*') {
        Add-Content $report "          <tr><th>Migration State</th><td bgcolor=$TableMeadiumColor>Prepared (FRS still primary)</td></tr>"
    } elseif ($MigState -like '*Start*') {
        Add-Content $report "          <tr><th>Migration State</th><td bgcolor=$TableErrorColor><font color=$TableFontOnError>Start (FRS - migration not begun)</font></td></tr>"
    } else {
        Add-Content $report "          <tr><th>Migration State</th><td>$MigState</td></tr>"
    }
    Add-Content $report "        </table>"
    Add-Content $report "      </div>"
}

# Per-DC SYSVOL Replication Type
Add-Content $report "      <p class='subsection-title'>SYSVOL Replication Type per Domain Controller</p>"
Add-Content $report "      <div class='table-wrap'>"
Add-Content $report "        <table>"
Add-Content $report "          <thead><tr>"
Add-Content $report "            <th>Domain</th>"
Add-Content $report "            <th>Domain Controller</th>"
Add-Content $report "            <th title='DFSR is the modern SYSVOL replication mechanism. FRS is legacy and should be migrated.'>SYSVOL Replication</th>"
Add-Content $report "          </tr></thead>"
Add-Content $report "          <tbody>"

foreach ($DC in $Global:DCs)
    {
        Try
            {
                $DCD = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$DC+'.xml')
                $SysVolReplType = $DCD.SysVolRepl
                $Domain = $DCD.Domain

                Add-Content $report "          <tr>"
                Add-Content $report "            <td>$Domain</td>"
                Add-Content $report "            <td>$DC</td>"

                if ([string]::IsNullOrEmpty($SysVolReplType) -or $SysVolReplType -eq 'Unknown') {
                    Add-Content $report "            <td>Unknown</td>"
                } elseif ($SysVolReplType -like 'DFSR*') {
                    Add-Content $report "            <td bgcolor=$TableSuccessColor>$SysVolReplType</td>"
                } elseif ($SysVolReplType -like 'FRS*') {
                    Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$SysVolReplType (Legacy - migrate to DFSR)</font></td>"
                } else {
                    Add-Content $report "            <td>$SysVolReplType</td>"
                }
                Add-Content $report "          </tr>"
            }
        Catch
            {
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - SYSVOL Repl Type error for "+$DC+": "+$_.Exception.Message)
            }
    }

Add-Content $report "          </tbody></table>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='note-box'>All Domain Controllers should show DFSR. Migrate FRS-based SYSVOL using <a href='https://docs.microsoft.com/en-us/windows-server/storage/dfs-replication/migrate-sysvol-to-dfsr' target='_blank' rel='external'>dfsrmig</a> as soon as possible.</div>"

#---------------------------------------------------------------------------------------------------[AD Replication Partner Health]--------------------------------------------------------

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting AD Replication Partner Health Reporting")

Add-Content $report "      <p class='subsection-title'>AD Replication Partner Health</p>"
Add-Content $report "      <div class='table-wrap'>"
Add-Content $report "        <table>"
Add-Content $report "          <thead><tr>"
Add-Content $report "            <th>Domain Controller</th>"
Add-Content $report "            <th>Partner</th>"
Add-Content $report "            <th>Partner Type</th>"
Add-Content $report "            <th>Last Success</th>"
Add-Content $report "            <th>Last Attempt</th>"
Add-Content $report "            <th title='0 = Success. Any other value is a Win32 error code.'>Last Result</th>"
Add-Content $report "            <th title='Number of consecutive replication failures with this partner.'>Consec. Failures</th>"
Add-Content $report "          </tr></thead>"
Add-Content $report "          <tbody>"

$ReplRowCount = 0
foreach ($DC in $Global:DCs)
    {
        Try
            {
                $DCD = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$DC+'.xml')
                $ReplPartners = $DCD.ReplMeta

                if ($ReplPartners)
                    {
                        foreach ($Partner in $ReplPartners)
                            {
                                $ReplRowCount++
                                $PartnerShort = $Partner.Partner -replace '^CN=NTDS Settings,CN=', '' -replace ',.*$', ''
                                $LastSuccess  = if ($Partner.LastReplicationSuccess) { $Partner.LastReplicationSuccess.ToString('yyyy-MM-dd HH:mm') } else { 'Never' }
                                $LastAttempt  = if ($Partner.LastReplicationAttempt) { $Partner.LastReplicationAttempt.ToString('yyyy-MM-dd HH:mm') } else { 'Never' }
                                $LastResult   = $Partner.LastReplicationResult
                                $ConsecFails  = $Partner.ConsecutiveReplicationFailures

                                Add-Content $report "          <tr>"
                                Add-Content $report "            <td>$DC</td>"
                                Add-Content $report "            <td>$PartnerShort</td>"
                                Add-Content $report "            <td>$($Partner.PartnerType)</td>"

                                if ($LastSuccess -eq 'Never') {
                                    Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>Never</font></td>"
                                } else {
                                    $DaysSince = (New-TimeSpan -Start $Partner.LastReplicationSuccess -End (Get-Date)).TotalDays
                                    if ($DaysSince -ge 2) { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$LastSuccess</font></td>" }
                                    elseif ($DaysSince -ge 1) { Add-Content $report "            <td bgcolor=$TableMeadiumColor>$LastSuccess</td>" }
                                    else { Add-Content $report "            <td bgcolor=$TableSuccessColor>$LastSuccess</td>" }
                                }

                                Add-Content $report "            <td>$LastAttempt</td>"

                                if ($LastResult -eq 0) {
                                    Add-Content $report "            <td bgcolor=$TableSuccessColor>0 (Success)</td>"
                                } else {
                                    Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$LastResult</font></td>"
                                }

                                if ($ConsecFails -eq 0) {
                                    Add-Content $report "            <td bgcolor=$TableSuccessColor>0</td>"
                                } elseif ($ConsecFails -le 5) {
                                    Add-Content $report "            <td bgcolor=$TableMeadiumColor>$ConsecFails</td>"
                                } else {
                                    Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$ConsecFails</font></td>"
                                }

                                Add-Content $report "          </tr>"
                            }
                    }
            }
        Catch
            {
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - Replication metadata error for "+$DC+": "+$_.Exception.Message)
            }
    }

if ($ReplRowCount -eq 0) {
    Add-Content $report "          <tr><td colspan='7' style='text-align:center'>No replication partner data collected. Requires AD module and appropriate permissions.</td></tr>"
}

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - AD Replication Partner Health Reporting finished")
Add-Content $report "          </tbody></table>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='note-box'>Replication failures prevent AD changes from propagating across the forest. Investigate any non-zero failure counts immediately. Use <code>repadmin /showrepl</code> and <code>repadmin /replsummary</code> for deeper diagnostics. Last replication over 24 hours ago is highlighted orange; over 48 hours is red.</div>"

#---------------------------------------------------------------------------------------------------[DNS Server]--------------------------------------------------------

Write-Host 'Analyzing and Reporting DNS Configuration..'
Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting DNS Server Reporting")

Add-Content $report "      <p class='subsection-title'>DNS Servers</p>"
Add-Content $report "      <div class='table-wrap'>"
Add-Content $report "        <table>"
Add-Content $report "          <thead><tr>"
Add-Content $report "            <th>Server Name</th>"
Add-Content $report "            <th>Server Scavenging</th>"
Add-Content $report "            <th title='Microsoft recommends no more than 2 forwarders due to RecursionTimeout defaults.'>Forwarders</th>"
Add-Content $report "            <th>Zone Scavenging</th>"
Add-Content $report "            <th>Suspicious Root Hints</th>"
Add-Content $report "            <th>SRV Records</th>"
Add-Content $report "            <th>Recursion Enabled</th>"
Add-Content $report "            <th>Bind Secondaries</th>"
Add-Content $report "            <th title='Socket pool randomises source ports. Recommended minimum 2500 (CVE-2008-1447).'>Socket Pool</th>"
Add-Content $report "            <th title='Cache locking prevents overwrite of cached records. Should be 100.'>Cache Lock %</th>"
Add-Content $report "          </tr></thead>"
Add-Content $report "          <tbody>"

$Global:FullDCs = @()
foreach ($DC in $Global:DCs)
    {
        if($DC -notin $Global:RODCs)
            {
                $Global:FullDCs += $DC
            }
    }

foreach ($DC in $Global:DCs)
    {
        Try 
            {
                Remove-Variable ldapRR -ErrorAction SilentlyContinue
                Remove-Variable DNS -ErrorAction SilentlyContinue

                $DCD = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$DC+'.xml')
                $DNS = $DCD.DNS

                if(![string]::IsNullOrEmpty($DNS))
                    {          
                        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Reporting DNS Server: "+$DC)

                        $ldapRR = $DCD.ldapRR
                        $DNSSRVRR = if([string]::IsNullOrEmpty($ldapRR)){'Missing Inventory'}else{'Ok'}
                        Foreach ($DCOne in $ldapRR.RecordData.DomainName)
                            {
                                if ($DCOne.Substring(0,$DCOne.Length-1) -notin $Global:FullDCs)
                                    { $DNSSRVRR = 'Missing' }
                            }

                        $DNSRootHintC = @()
                        Foreach ($dd in $dns.ServerRootHint.NameServer.RecordData) 
                            {
                                if ($dd.NameServer -notlike '*.root-servers.net.')
                                    { $DNSRootHintC += $dd.NameServer }
                            }

                        $DNSName        = $DC
                        $DNSZoneScavenge = ($dns.ServerZoneAging | Where-Object {$_.AgingEnabled -eq $True }).ToString.Count
                        $DNSBindSec     = $DNS.ServerSetting.BindSecondaries
                        $DNSSca         = $DNS.ServerScavenging.ScavengingState
                        $DNSRecur       = $DNS.ServerRecursion.Enable
                        $DNSFWCount     = $DCD.DNS.ServerForwarder.IPAddress.count
                        $DNSRootC       = $DNSRootHintC.Count
                        $DNSForwarders  = $DCD.DNS.ServerForwarder.IPAddress
                        $DNSSocketPool  = $DNS.ServerSetting.SocketPoolSize
                        $DNSCacheLock   = $DNS.ServerCache.LockingPercent

                        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Validating DNS Server: "+$DNSName)

                        Add-Content $report "          <tr>"
                        Add-Content $report "            <td>$DNSName</td>"

                        if ($DNSSca -eq $true) { Add-Content $report "            <td bgcolor=$TableSuccessColor>$DNSSca</td>" }
                        else { Add-Content $report "            <td bgcolor=$TableMeadiumColor>$DNSSca</td>" }

                        if($DNSFWCount -ge 3) { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$DNSForwarders</font></td>" }
                        else { Add-Content $report "            <td bgcolor=$TableSuccessColor>$DNSForwarders</td>" }

                        Add-Content $report "            <td>$DNSZoneScavenge</td>"

                        if ($DNSRootC -eq '' -or $DNSRootC -eq 0) { Add-Content $report "            <td bgcolor=$TableSuccessColor>0</td>" }
                        else { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$DNSRootC</font></td>" }

                        if ($DNSSRVRR -eq 'Missing') { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$DNSSRVRR</font></td>" }
                        elseif($DNSSRVRR -eq 'Missing Inventory') { Add-Content $report "            <td>$DNSSRVRR</td>" }
                        else { Add-Content $report "            <td bgcolor=$TableSuccessColor>Ok</td>" }

                        if ($DNSRecur -eq $false) { Add-Content $report "            <td bgcolor=$TableSuccessColor>$DNSRecur</td>" }
                        else { Add-Content $report "            <td bgcolor=$TableMeadiumColor>$DNSRecur</td>" }

                        Add-Content $report "            <td>$DNSBindSec</td>"

                        if ([string]::IsNullOrEmpty($DNSSocketPool)) { Add-Content $report "            <td>N/A</td>" }
                        elseif ($DNSSocketPool -lt 2500) { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$DNSSocketPool</font></td>" }
                        else { Add-Content $report "            <td bgcolor=$TableSuccessColor>$DNSSocketPool</td>" }

                        if ([string]::IsNullOrEmpty($DNSCacheLock)) { Add-Content $report "            <td>N/A</td>" }
                        elseif ($DNSCacheLock -lt 100) { Add-Content $report "            <td bgcolor=$TableMeadiumColor>$DNSCacheLock</td>" }
                        else { Add-Content $report "            <td bgcolor=$TableSuccessColor>$DNSCacheLock</td>" }

                        Add-Content $report "          </tr>"
                    }
            }
        Catch 
            { 
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - ------------- Errors found -------------")
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during reporting: "+$_.Exception.Message)
            }
    }

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - DNS Servers Reporting finished")
Add-Content $report "          </tbody></table>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='note-box'>DNS is critical to AD health. Disable recursion per <a href='https://support.microsoft.com/hr-ba/help/2678371/microsoft-dns-server-vulnerability-to-dns-server-cache-snooping-attack' target='_blank' rel='external'>MS guidance</a>, enable Scavenging, verify forwarders and SRV records regularly. Socket Pool &lt; 2500 and Cache Lock &lt; 100 indicate missing hardening. Full DNS detail is available in the <strong>DNS</strong> tab.</div>"

#---------------------------------------------------------------------------------------------------[DC Diag Header]--------------------------------------------------------

Write-Host 'Running DCDiag Report Phase..'
Add-Content $report "      <div class='section-header' style='margin-top:40px'>"
Add-Content $report "        <h2>DCDiag &mdash; Domain Controller Diagnostic</h2>"
Add-Content $report "        <p>Detailed validation results from the DCDiag tool for each Domain Controller in the forest.</p>"
Add-Content $report "      </div>"

#---------------------------------------------------------------------------------------------------[DC Diag]--------------------------------------------------------

if ($Global:DCs.Count -ge 50) 
    {
        Add-Content $report "      <div class='table-wrap'>"
        Add-Content $report "        <table>"
        Add-Content $report "          <thead><tr>"
        Add-Content $report "            <th>Domain</th><th>DC</th><th>Connectivity</th><th>VerifyRefs</th><th>Advertising</th>"
        Add-Content $report "            <th>FrsEvent</th><th>DFSREvent</th><th>SysVolCheck</th><th>KccEvent</th>"
        Add-Content $report "            <th>KnowsOfRoleHolders</th><th>MachineAccount</th><th>NCSecDesc</th>"
        Add-Content $report "            <th>NetLogons</th><th>ObjectsReplicated</th><th>Replications</th>"
        Add-Content $report "            <th>RidManager</th><th>Services</th><th>SystemLog</th>"
        Add-Content $report "          </tr></thead>"
        Add-Content $report "          <tbody>"

        ForEach ($DC in $Global:DCs)
            {
                Try 
                    {
                        $DCHostName = $DC
                        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting DCDiag Reporting of: "+$DC.Name)
                        $DCD = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$DC+'.xml')
                        $Domain = $DCD.Domain
                        $DC = $DC.ToString()
                        $DC = $DC.split('.')
                        $DC = $DC[0]

                        Add-Content $report "          <tr>"
                        Add-Content $report "            <td>$Domain</td>"
                        Add-Content $report "            <td>$DCHostName</td>"

                        $Tests = @('Connectivity','VerifyReferences','Advertising','FrsEvent','DFSREvent','SysVolCheck','KccEvent','KnowsOfRoleHolders','MachineAccount','NCSecDesc','NetLogons','ObjectsReplicated','Replications','RidManager','Services','SystemLog')
                        $HighImpact = @('VerifyReferences','Advertising','SysVolCheck','KccEvent','KnowsOfRoleHolders','MachineAccount','NetLogons','ObjectsReplicated','Replications','RidManager','Services')

                        foreach ($Test in $Tests) {
                            if(($DCD.DCDiag | Select-String -Pattern ($DC +' passed test '+$Test)).Count -eq 1) {
                                Add-Content $report "            <td bgcolor=$TableSuccessColor>Pass</td>"
                            } elseif(($DCD.DCDiag | Select-String -Pattern ($DC +' failed test '+$Test)).Count -eq 1) {
                                if ($Test -in $HighImpact) { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>Fail</font></td>" }
                                else { Add-Content $report "            <td bgcolor=$TableMeadiumColor>Fail</td>" }
                            } else {
                                if ($Test -in $HighImpact) { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>N/A</font></td>" }
                                else { Add-Content $report "            <td bgcolor=$TableMeadiumColor>N/A</td>" }
                            }
                        }

                        Add-Content $report "          </tr>"
                    }
                Catch 
                    { 
                        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - ------------- Errors found -------------")
                        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during reporting: "+$_.Exception.Message)
                    }
            }

        Add-Content $report "          </tbody></table>"
        Add-Content $report "      </div>"
        Add-Content $report "      <div class='note-box'>For environments with 50+ DCs, condensed results are shown. See <a href='https://blogs.technet.microsoft.com/askds/2011/03/22/what-does-dcdiag-actually-do/' target='_blank' rel='external'>What does DCDiag actually do</a> for details.</div>"

        Add-Content $report "      <div class='section-footer'><a href='#top' class='back-button'>Back to top</a></div>"
    }
else
    {

        ForEach ($DC in $Global:DCs)
            {
                Try 
                    {
                        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting DCDiag Reporting of: "+$DC)
                        $DCD = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$DC+'.xml')

                        Add-Content $report "      <h4 class='dc-label'>$DC</h4>"
                        Add-Content $report "      <div class='table-wrap'>"
                        Add-Content $report "        <table>"
                        Add-Content $report "          <thead><tr>"
                        Add-Content $report "            <th style='width:40%'>Test</th>"
                        Add-Content $report "            <th style='width:8%'>Result</th>"
                        Add-Content $report "            <th style='width:8%'>Impact</th>"
                        Add-Content $report "            <th>Description</th>"
                        Add-Content $report "          </tr></thead>"
                        Add-Content $report "          <tbody>"

                        $DCShort = $DC.ToString().split('.')[0]

                        # Helper for diag rows - define test data
                        $DiagTests = @(
                            @{Name='Connectivity';    Impact='Medium'; Desc='Initial connection validation. Checks DC location in DNS, ICMP ping, LDAP binding, and RPC connection. Requires ICMP, LDAP, DNS, and RPC connectivity.'},
                            @{Name='VerifyReferences';Impact='High';   Desc='Validates that several required attributes are present for the domain in the DC objects and sub-containers.'},
                            @{Name='Advertising';     Impact='High';   Desc='Validates this DC can be correctly located through the KDC service.'},
                            @{Name='FrsEvent';        Impact='Medium'; Desc='Checks for errors in event logs regarding FRS replication. Can be ignored if SYSVOL is already migrated to DFSR.'},
                            @{Name='DFSREvent';       Impact='Medium'; Desc='Checks for errors in event logs regarding DFSR replication. Can be ignored if SYSVOL still uses FRS.'},
                            @{Name='SysVolCheck';     Impact='High';   Desc="Validates that HKLM\System\CurrentControlSet\Services\Netlogon\Parameters\SysvolReady=1 exists. Required for SYSVOL to be advertised."},
                            @{Name='KccEvent';        Impact='High';   Desc='Validates through KCC that no errors occurred in the Directory Services event log in the past 15 minutes.'},
                            @{Name='KnowsOfRoleHolders';Impact='High'; Desc='Checks if this DC is aware of which DC holds each FSMO role.'},
                            @{Name='MachineAccount';  Impact='High';   Desc='Checks that this computer account exists in AD with correct attributes. Use /RecreateMachineAccount or /FixMachineAccount to remediate.'},
                            @{Name='NCSecDesc';       Impact='Medium'; Desc='Validates that permissions are correctly set for all naming contexts, directly affecting replication health.'},
                            @{Name='NetLogons';       Impact='High';   Desc='Validates that core security groups can access NETLOGON and SYSVOL shares, and validates IPC$ access.'},
                            @{Name='ObjectsReplicated';Impact='High';  Desc='Checks the replication health of core objects and attributes.'},
                            @{Name='Replications';    Impact='High';   Desc='Deep validation of replication for all naming contexts on this DC.'},
                            @{Name='RidManager';      Impact='High';   Desc='Validates this DC can locate and contact the RID Master FSMO. Skipped on RODCs.'},
                            @{Name='Services';        Impact='High';   Desc='Validates that core AD services are running: RPCSS, EVENTSYSTEM, DNSCACHE, ISMSERV, KDC, SAMSS, W32TIME, NETLOGON, NTDS, DFSR.'},
                            @{Name='SystemLog';       Impact='Low';    Desc='Checks for errors in the System event log in the past 60 minutes. May produce false positives; impact is marked Low.'}
                        )
                        $HighImpactTests = @('VerifyReferences','Advertising','SysVolCheck','KccEvent','KnowsOfRoleHolders','MachineAccount','NetLogons','ObjectsReplicated','Replications','RidManager','Services')

                        foreach ($DiagTest in $DiagTests) {
                            $TestName = $DiagTest.Name
                            $TestImpact = $DiagTest.Impact
                            $TestDesc = $DiagTest.Desc

                            # Special case for RidManager on RODC
                            $isRODC = ($DCHostName -in $Global:RODCs)

                            Add-Content $report "          <tr>"

                            if(($DCD.DCDiag | Select-String -Pattern ($DCShort +' passed test '+$TestName)).Count -eq 1) {
                                $Status = $DCD.DCDiag | Select-String -Pattern ($DCShort +' passed test '+$TestName)
                                Add-Content $report "            <td bgcolor=$TableSuccessColor>$Status</td>"
                            } elseif(($DCD.DCDiag | Select-String -Pattern ($DCShort +' failed test '+$TestName)).Count -eq 1) {
                                $Status = $DCD.DCDiag | Select-String -Pattern ($DCShort +' failed test '+$TestName)
                                if ($TestName -eq 'RidManager' -and $isRODC) {
                                    Add-Content $report "            <td bgcolor=$TableSuccessColor>$DCShort (RODC &mdash; skipped)</td>"
                                } elseif ($TestName -in $HighImpactTests) {
                                    Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$Status</font></td>"
                                } else {
                                    Add-Content $report "            <td bgcolor=$TableMeadiumColor>$Status</td>"
                                }
                            } else {
                                if ($TestName -eq 'RidManager' -and $isRODC) {
                                    Add-Content $report "            <td bgcolor=$TableSuccessColor>$DCShort (RODC &mdash; skipped)</td>"
                                } elseif ($TestName -in $HighImpactTests) {
                                    Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$DCShort missing test $TestName</font></td>"
                                } else {
                                    Add-Content $report "            <td bgcolor=$TableMeadiumColor>$DCShort missing test $TestName</td>"
                                }
                            }

                            Add-Content $report "            <td><strong>$TestImpact</strong></td>"
                            Add-Content $report "            <td>$TestDesc</td>"
                            Add-Content $report "          </tr>"
                        }

                    }
                Catch 
                    { 
                        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - ------------- Errors found -------------")
                        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during reporting: "+$_.Exception.Message)
                    }
                Finally
                    {
                        Add-Content $report "          </tbody></table>"
                        Add-Content $report "        </div>"
                    }
            }

        Add-Content $report "      <div class='note-box'>For detailed information on DCDiag tests, see <a href='https://docs.microsoft.com/en-us/previous-versions/windows/it-pro/windows-server-2012-r2-and-2012/cc731968(v%3Dws.11)' target='_blank' rel='external'>DCDiag Reference</a> and <a href='https://blogs.technet.microsoft.com/askds/2011/03/22/what-does-dcdiag-actually-do/' target='_blank' rel='external'>What does DCDiag actually do</a>.</div>"
        Add-Content $report "      <div class='section-footer'><a href='#top' class='back-button'>Back to top</a></div>"
    }

Add-Content $report "    </div>"

#---------------------------------------------------------------------------------------------------[Security Tab]--------------------------------------------------------

Add-Content $report "    <div id='Security' class='tabcontent' style='display:none'>"
Add-Content $report "      <div class='section-header'>"
Add-Content $report "        <h2>Domain Controller Security</h2>"
Add-Content $report "        <p>Security posture analysis based on Microsoft best practices and recommendations for Domain Controllers.</p>"
Add-Content $report "      </div>"

#---------------------------------------------------------------------------------------------------[Backups]--------------------------------------------------------

Write-Host 'Reporting Domain Controllers Backup Status..'
Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Begining Domain Controller's Backup Reporting.")

Add-Content $report "      <p class='subsection-title'>Active Directory Backups &mdash; $Forest</p>"
Add-Content $report "      <div class='table-wrap' style='max-width:720px'>"
Add-Content $report "        <table>"
Add-Content $report "          <thead><tr>"
Add-Content $report "            <th>Domain</th>"
Add-Content $report "            <th>Domain Controller</th>"
Add-Content $report "            <th>Latest Backup Date</th>"
Add-Content $report "          </tr></thead>"
Add-Content $report "          <tbody>"

$CritEvents = 0
$NoBackups = 0
Remove-Variable Backups -ErrorAction SilentlyContinue

foreach ($DC in $Global:DCs) 
    {
        Try
            {
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Begining Reporting of Active Backups:"+$DC)
                $DCD = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$DC+'.xml')
                $Backup = (($DCD.Backup | Select-String -Pattern [datetime])[2]).ToString().split() | Select-String -Pattern "\d{4}-\d{2}-\d{2}"
                $Backup = [datetime]::parseexact($Backup, 'yyyy-MM-dd',$null)
                $oldbkp = 0
                if ((New-TimeSpan -Start $Backup -End (Get-Date)).Days -ge 30) {$oldbkp = 1}
                $Backup = $Backup.tostring('MM-dd-yyyy')
                $Domain = $DCD.Domain
                $DCHostName = $DC
                if (!$Backup) {$NoBackups ++}
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Latest backup on: '+$DCHostName +'. was on:"+$Backup)

                Add-Content $report "          <tr>"
                Add-Content $report "            <td>$Domain</td>"
                Add-Content $report "            <td>$DCHostName</td>"
                if ($oldbkp -eq 1) {
                    $CritEvents ++
                    Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$Backup</font></td>"
                } else {
                    Add-Content $report "            <td bgcolor=$TableSuccessColor>$Backup</td>"
                }
                Add-Content $report "          </tr>"
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - End of BackUp for server:"+$DC)
            }
        Catch {
            Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during reporting: "+$_.Exception.Message)
        }
    }

Add-Content $report "          </tbody></table>"
Add-Content $report "      </div>"

if ($CritEvents -ge 1) { Add-Content $report "      <div class='err-box'>Outdated backups detected. Verify and ensure backups are running on the Domain Controllers listed above.</div>" }
if ($NoBackups -ge 1)  { Add-Content $report "      <div class='err-box'>No backups found at all! Review backup policies immediately and ensure this environment is being backed up correctly.</div>" }

Add-Content $report "      <div class='note-box'>Keep regular Full Server Backups. Windows Server Backup is built into Windows Server (not enabled by default). See <a href='https://docs.microsoft.com/en-us/windows-server/identity/ad-ds/manage/ad-forest-recovery-backing-up-a-full-server' target='_blank' rel='external'>AD Forest Recovery &mdash; Backing up a full server</a>.</div>"

#---------------------------------------------------------------------------------------------------[Print Spooler]--------------------------------------------------------

Write-Host 'Reporting DCs Print Spooler Status..'
Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Begining Domain Controller's Print Spooler Reporting.")

Add-Content $report "      <p class='subsection-title'>Print Spooler Service</p>"
Add-Content $report "      <div class='table-wrap' style='max-width:780px'>"
Add-Content $report "        <table>"
Add-Content $report "          <thead><tr>"
Add-Content $report "            <th>Domain</th>"
Add-Content $report "            <th>Domain Controller</th>"
Add-Content $report "            <th>Spooler Status</th>"
Add-Content $report "            <th>Startup Mode</th>"
Add-Content $report "          </tr></thead>"
Add-Content $report "          <tbody>"

foreach ($DC in $Global:DCs) 
    {
        Try
            {
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Begining Print Spooler Reporting of:"+$DC)
                $DCD = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$DC+'.xml')
                $State = $DCD.Spooler_State
                $Startup = $DCD.Spooler_StartMode
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Print Spooler Status:"+$State)
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Print Spooler Startup Mode:"+$Startup)
                $Domain = $DCD.Domain
                $DCHostName = $DC

                Add-Content $report "          <tr>"
                Add-Content $report "            <td>$Domain</td>"
                Add-Content $report "            <td>$DCHostName</td>"
                if ($State -eq 'Running') {
                    Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$State</font></td>"
                    Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$Startup</font></td>"
                } else {
                    Add-Content $report "            <td bgcolor=$TableSuccessColor>$State</td>"
                    Add-Content $report "            <td bgcolor=$TableSuccessColor>$Startup</td>"
                }
                Add-Content $report "          </tr>"
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - End of Print Spooler Reporting for server:"+$DC)
            }
        Catch {
            Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during reporting: "+$_.Exception.Message)
        }
    }

Add-Content $report "          </tbody></table>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='note-box'>Any authenticated user can remotely connect to a DC's print spooler and request updates or send notification to systems with unconstrained delegation. See <a href='https://docs.microsoft.com/en-us/azure-advanced-threat-protection/atp-cas-isp-print-spooler' target='_blank' rel='external'>Security assessment: Domain controllers with Print spooler service available</a>.</div>"

#---------------------------------------------------------------------------------------------------[HotFix]--------------------------------------------------------

Write-Host 'Reporting Domain Controllers HotFix Status..'
Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Begining Domain Controller's Hotfix Reporting.")

Add-Content $report "      <p class='subsection-title'>Latest Installed HotFix</p>"
Add-Content $report "      <div class='table-wrap' style='max-width:780px'>"
Add-Content $report "        <table>"
Add-Content $report "          <thead><tr>"
Add-Content $report "            <th>Domain</th>"
Add-Content $report "            <th>Domain Controller</th>"
Add-Content $report "            <th>Latest HotFix</th>"
Add-Content $report "            <th>Installation Date</th>"
Add-Content $report "          </tr></thead>"
Add-Content $report "          <tbody>"

$CritEvents = 0

foreach ($DC in $Global:DCs)
    {
        Try
            {
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Begining HotFix Inventory of:"+$DC)
                $DCD = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$DC+'.xml')
                $Update = $DCD.Hotfix
                $Result = $Update[0] 
                $HFDate = $Result.InstalledOn.ToShortDateString()
                $HFID = $Result.HotFixID
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Latest Hotfix installed on:"+$HFDate)
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Latest Hotfix installed:"+$HFID)
                $Domain = $DCD.Domain
                $DCHostName = $DC

                Add-Content $report "          <tr>"
                Add-Content $report "            <td>$Domain</td>"
                Add-Content $report "            <td>$DCHostName</td>"
                if ((New-TimeSpan -Start $HFDate -End (Get-Date)).Days -ge 60) {
                    $CritEvents ++
                    Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$HFID</font></td>"
                    Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$HFDate</font></td>"
                } else {
                    Add-Content $report "            <td bgcolor=$TableSuccessColor>$HFID</td>"
                    Add-Content $report "            <td bgcolor=$TableSuccessColor>$HFDate</td>"
                }
                Add-Content $report "          </tr>"
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - End of Hotfix Inventory for server:"+$DC)
            }
        Catch {
            Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during catcher: "+$_.Exception.Message)
        }
    }

Add-Content $report "          </tbody></table>"
Add-Content $report "      </div>"

if ($CritEvents -ge 1) { Add-Content $report "      <div class='err-box'>Outdated Domain Controllers detected. Microsoft provides monthly rollup updates since 2015. Update the reported servers immediately.</div>" }
Add-Content $report "      <div class='note-box'>Keeping Windows Servers updated is critical for security. See <a href='https://support.microsoft.com/en-us/help/4464619' target='_blank' rel='external'>Windows Server 2019/2022 update history</a> and <a href='https://support.microsoft.com/en-us/help/4009470' target='_blank' rel='external'>Windows Server 2012 R2 update history</a>.</div>"

#---------------------------------------------------------------------------------------------------[Security GPO]--------------------------------------------------------

$SecOptions = 'MACHINE\System\CurrentControlSet\Control\Lsa\MSV1_0\NTLMMinServerSec','MACHINE\System\CurrentControlSet\Control\Lsa\MSV1_0\allownullsessionfallback','MACHINE\System\CurrentControlSet\Services\LDAP\LDAPClientIntegrity','MACHINE\System\CurrentControlSet\Control\Lsa\RestrictAnonymousSAM','MACHINE\Software\Microsoft\Windows\CurrentVersion\Policies\System\ConsentPromptBehaviorAdmin','MACHINE\System\CurrentControlSet\Services\Netlogon\Parameters\sealsecurechannel','MACHINE\Software\Microsoft\Windows NT\CurrentVersion\Winlogon\ScRemoveOption','MACHINE\Software\Microsoft\Windows\CurrentVersion\Policies\System\EnableVirtualization','MACHINE\System\CurrentControlSet\Control\Lsa\LmCompatibilityLevel','MACHINE\System\CurrentControlSet\Services\NTDS\Parameters\LDAPServerIntegrity','MACHINE\System\CurrentControlSet\Services\LanManServer\Parameters\requiresecuritysignature','MACHINE\System\CurrentControlSet\Control\Lsa\MSV1_0\NTLMMinClientSec','MACHINE\Software\Microsoft\Windows\CurrentVersion\Policies\System\InactivityTimeoutSecs','MACHINE\System\CurrentControlSet\Services\LanManServer\Parameters\RestrictNullSessAccess','MACHINE\System\CurrentControlSet\Services\LanmanWorkstation\Parameters\EnablePlainTextPassword','MACHINE\Software\Microsoft\Windows\CurrentVersion\Policies\System\ConsentPromptBehaviorUser','MACHINE\System\CurrentControlSet\Control\Lsa\NoLMHash','MACHINE\System\CurrentControlSet\Control\Lsa\SCENoApplyLegacyAuditPolicy','MACHINE\System\CurrentControlSet\Services\LanmanWorkstation\Parameters\RequireSecuritySignature','MACHINE\Software\Microsoft\Windows\CurrentVersion\Policies\System\FilterAdministratorToken','MACHINE\System\CurrentControlSet\Control\Session Manager\ProtectionMode','MACHINE\System\CurrentControlSet\Services\Netlogon\Parameters\signsecurechannel','MACHINE\System\CurrentControlSet\Services\Netlogon\Parameters\requirestrongkey','MACHINE\Software\Microsoft\Windows\CurrentVersion\Policies\System\EnableInstallerDetection','MACHINE\System\CurrentControlSet\Services\Netlogon\Parameters\requiresignorseal','MACHINE\System\CurrentControlSet\Control\Lsa\LimitBlankPasswordUse','MACHINE\System\CurrentControlSet\Control\Lsa\RestrictAnonymous','MACHINE\Software\Microsoft\Windows\CurrentVersion\Policies\System\EnableSecureUIAPaths','MACHINE\Software\Microsoft\Windows\CurrentVersion\Policies\System\EnableLUA'
$SecPolicies = 'Prevent enabling lock screen camera','Prevent enabling lock screen slide show','Configure SMB v1 client driver','Configure SMB v1 server','Enable Structured Exception Handling Overwrite Protection (SEHOP)','Extended Protection for LDAP Authentication (Domain Controllers only)','NetBT NodeType configuration','WDigest Authentication (disabling may require KB2871997)','MSS: (DisableIPSourceRouting IPv6) IP source routing protection level (protects against packet spoofing)','MSS: (DisableIPSourceRouting) IP source routing protection level (protects against packet spoofing)','MSS: (EnableICMPRedirect) Allow ICMP redirects to override OSPF generated routes','MSS: (NoNameReleaseOnDemand) Allow the computer to ignore NetBIOS name release requests except from WINS servers','Turn off multicast name resolution','Enable insecure guest logons','Windows Defender Firewall: Protect all network connections','Hardened UNC Paths','Encryption Oracle Remediation','Remote host allows delegation of non-exportable credentials','Boot-Start Driver Initialization Policy','Configure registry policy processing','Enumeration policy for external devices incompatible with Kernel DMA Protection','Disallow Autoplay for non-volume devices','Set the default behavior for AutoRun','Turn off Autoplay','Configure enhanced anti-spoofing','Specify the maximum log file size (KB)','Do not allow passwords to be saved','Do not allow drive redirection','Always prompt for password upon connection','Require secure RPC communication','Set client connection encryption level','Prevent downloading of enclosures','Allow indexing of encrypted files','Configure Windows Defender SmartScreen','Allow Windows Ink Workspace','Allow user control over installs','Always install with elevated privileges','Sign-in and lock last interactive user automatically after a restart','Turn on PowerShell Script Block Logging','Allow Basic authentication','Allow unencrypted traffic','Disallow Digest authentication','Allow Basic authentication','Allow unencrypted traffic','Disallow WinRM from storing RunAs credentials'
$SecUsrR = 'SeCreateGlobalPrivilege','SeImpersonatePrivilege','SeCreateTokenPrivilege','SeTakeOwnershipPrivilege','SeRestorePrivilege','SeDebugPrivilege','SeInteractiveLogonRight','SeCreatePagefilePrivilege','SeLockMemoryPrivilege','SeNetworkLogonRight','SeCreatePermanentPrivilege','SeTcbPrivilege','SeRemoteShutdownPrivilege','SeBackupPrivilege','SeEnableDelegationPrivilege','SeSystemEnvironmentPrivilege','SeRemoteInteractiveLogonRight','SeLoadDriverPrivilege','SeTrustedCredManAccessPrivilege','SeProfileSingleProcessPrivilege','SeManageVolumePrivilege'
$SecReg = 'SYSTEM\CurrentControlSet\Policies\EarlyLaunch','Software\Policies\Microsoft\Windows\NetworkProvider\HardenedPaths','Software\Policies\Microsoft\Windows\WinRM\Service','SYSTEM\CurrentControlSet\Services\Netbt\Parameters','SYSTEM\CurrentControlSet\Control\Session Manager\kernel','Software\Policies\Microsoft\Windows\LanmanWorkstation','Software\Policies\Microsoft\Windows\WinRM\Client','Software\Policies\Microsoft\WindowsFirewall\PublicProfile','Software\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging','Software\Policies\Microsoft\Internet Explorer\Feeds','Software\Policies\Microsoft\WindowsFirewall\DomainProfile','Software\Microsoft\Windows\CurrentVersion\Policies\System','Software\Policies\Microsoft\Windows\Installer','SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters','Software\Policies\Microsoft\Windows NT\Terminal Services','Software\Policies\Microsoft\Windows\Kernel DMA Protection','Software\Policies\Microsoft\Windows\CredentialsDelegation','Software\Policies\Microsoft\Windows\System','SYSTEM\CurrentControlSet\Services\Tcpip\Parameters','Software\Policies\Microsoft\WindowsFirewall\PrivateProfile','Software\Policies\Microsoft\WindowsInkWorkspace','Software\Policies\Microsoft\Windows\Group Policy\{35378EAC-683F-11D2-A89A-00C04FBBCFA2}','Software\Policies\Microsoft\Windows\Personalization','Software\Policies\Microsoft\WindowsFirewall','SYSTEM\CurrentControlSet\Services\NTDS\Parameters','Software\Policies\Microsoft\Windows\EventLog\Security','Software\Policies\Microsoft\Windows\Windows Search','Software\Microsoft\Windows\CurrentVersion\Policies\System\CredSSP\Parameters','SYSTEM\CurrentControlSet\Services\MrxSmb10','Software\Policies\Microsoft\Windows\Safer','Software\Policies\Microsoft\Windows\EventLog\Application','Software\Policies\Microsoft\Windows\Explorer','Software\Policies\Microsoft\Biometrics\FacialFeatures','SYSTEM\CurrentControlSet\Control\SecurityProviders\WDigest','Software\Policies\Microsoft\Windows\EventLog\System','Software\Microsoft\Windows\CurrentVersion\Policies\Explorer','SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters'
$SecAud = 'Audit Audit Policy Change','Audit Other Object Access Events','Audit Process Creation','Audit MPSSVC Rule-Level Policy Change','Audit Security State Change','Audit Directory Service Changes','Audit Sensitive Privilege Use','Audit System Integrity','Audit Computer Account Management','Audit Other System Events','Audit Security Group Management','Audit Kerberos Service Ticket Operations','Audit Directory Service Access','Audit Other Policy Change Events','Audit Authentication Policy Change','Audit File Share','Audit Account Lockout','Audit Special Logon','Audit Security System Extension','Audit Removable Storage','Audit Kerberos Authentication Service','Audit Logon','Audit Detailed File Share','Audit Other Account Management Events','Audit Credential Validation','Audit User Account Management','Audit Other Logon/Logoff Events'
$UsrRRec = 'SeDenyBatchLogonRight','SeDenyRemoteInteractiveLogonRight','SeDenyNetworkLogonRight','SeDenyServiceLogonRight'

Write-Host 'Reporting Domain Controllers Security Policies..'

Add-Content $report "      <p class='subsection-title'>Security Group Policies &mdash; $Forest</p>"
Add-Content $report "      <div class='table-wrap'>"
Add-Content $report "        <table>"
Add-Content $report "          <thead><tr>"
Add-Content $report "            <th>Domain</th>"
Add-Content $report "            <th>Domain Controller</th>"
Add-Content $report "            <th>Missing Security Options</th>"
Add-Content $report "            <th>Missing Policies</th>"
Add-Content $report "            <th>Missing Audit</th>"
Add-Content $report "            <th>Missing User Rights</th>"
Add-Content $report "            <th>Missing Registry</th>"
Add-Content $report "            <th>Firewall Issues</th>"
Add-Content $report "          </tr></thead>"
Add-Content $report "          <tbody>"

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Domain Controller Security Policies Reporting")

foreach ($DC in $Global:DCs)
    {
        Try 
            {
                $DCD = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$DC+'.xml')
                $Domain = $DCD.Domain
                $DCHostName = $DC
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Reading RSOP result for: " +$DC)
                [xml]$XmlDocument = Get-Content -Path ("C:\Temp\Canopy\Discovery\RSOP_"+$DC+".xml")

                Add-Content $report "          <tr>"
                Add-Content $report "            <td>$Domain</td>"
                Add-Content $report "            <td>$DCHostName</td>"

                $SecCount = 0
                $secs = $XmlDocument.Rsop.ComputerResults.ExtensionData.Extension.SecurityOptions.KeyName
                Foreach($sec in $SecOptions) { if($sec -notin $secs) { $SecCount ++ } }

                $PolCount = 0
                $Pols = $XmlDocument.Rsop.ComputerResults.ExtensionData.Extension.Policy.Name
                Foreach($Pol in $SecPolicies) { if($Pol -notin $Pols) { $PolCount ++ } }

                $UsrRCount = 0
                $UsrRs = $XmlDocument.Rsop.ComputerResults.ExtensionData.Extension.UserRightsAssignment.Name
                Foreach($UsrR in $SecUsrR) { if($UsrR -notin $UsrRs) { $UsrRCount ++ } }

                $RegCount = 0
                $Regs = $XmlDocument.Rsop.ComputerResults.ExtensionData.Extension.RegistrySetting.KeyPath
                Foreach ($reg in $SecReg) { if ($reg -notin $Regs) { $RegCount ++ } }

                $AudCount = 0
                $Auds = $XmlDocument.Rsop.ComputerResults.ExtensionData.Extension.AuditSetting.SubCategoryName
                Foreach($aud in $SecAud) { if($aud -notin $Auds) { $AudCount ++ } }

                $FWCount = 0
                $DomFirewall = $XmlDocument.Rsop.ComputerResults.ExtensionData.Extension.DomainProfile.EnableFirewall.Value
                $PubFirewall = $XmlDocument.Rsop.ComputerResults.ExtensionData.Extension.PublicProfile.EnableFirewall.Value
                $PriFirewall = $XmlDocument.Rsop.ComputerResults.ExtensionData.Extension.PrivateProfile.EnableFirewall.Value
                if ($DomFirewall -ne $True) { $FWCount ++ }
                if ($PubFirewall -ne $True) { $FWCount ++ }
                if ($PriFirewall -ne $True) { $FWCount ++ }

                if ($SecCount -ge 1) { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$SecCount</font></td>" }
                else { Add-Content $report "            <td bgcolor=$TableSuccessColor>$SecCount</td>" }

                if ($PolCount -ge 1) { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$PolCount</font></td>" }
                else { Add-Content $report "            <td bgcolor=$TableSuccessColor>$PolCount</td>" }

                if ($AudCount -ge 1) { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$AudCount</font></td>" }
                else { Add-Content $report "            <td bgcolor=$TableSuccessColor>$AudCount</td>" }

                if ($UsrRCount -ge 1) { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$UsrRCount</font></td>" }
                else { Add-Content $report "            <td bgcolor=$TableSuccessColor>$UsrRCount</td>" }

                if ($RegCount -ge 1) { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$RegCount</font></td>" }
                else { Add-Content $report "            <td bgcolor=$TableSuccessColor>$RegCount</td>" }

                if ($FWCount -ge 1) { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$FWCount</font></td>" }
                else { Add-Content $report "            <td bgcolor=$TableSuccessColor>$FWCount</td>" }

                Add-Content $report "          </tr>"
            }
        Catch {
            Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - ------------- Errors found -------------")
            Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during reporting: "+$_.Exception.Message)
        }
    }

Add-Content $report "          </tbody></table>"
Add-Content $report "      </div>"

if ($SecCount -ge 1 -or $PolCount -ge 1 -or $UsrRCount -ge 1 -or $RegCount -ge 1 -or $FWCount -ge 1) {
    Add-Content $report "      <div class='warn-box'>Some Microsoft-recommended security policies were not found. Download and apply the latest Security Baseline: <a href='https://www.microsoft.com/en-us/download/details.aspx?id=55319' target='_blank' rel='external'>Microsoft Security Compliance Toolkit 1.0</a>. Test thoroughly before applying to production.</div>"
}
Add-Content $report "      <div class='note-box'>Analysis is based on the Resultant Set of Policies vs Microsoft baseline security standards. See <a href='https://techcommunity.microsoft.com/t5/microsoft-security-baselines/security-baseline-for-windows-10-version-21h2/ba-p/3042703' target='_blank' rel='external'>Security baseline for Windows 10/Server</a>.</div>"

#---------------------------------------------------------------------------------------------------[User Rights Assignment]--------------------------------------------------------

Add-Content $report "      <p class='subsection-title'>User Rights Assignments</p>"
Add-Content $report "      <div class='table-wrap'>"
Add-Content $report "        <table>"
Add-Content $report "          <thead><tr>"
Add-Content $report "            <th>Domain</th>"
Add-Content $report "            <th>Domain Controller</th>"
Add-Content $report "            <th>Deny Network Access</th>"
Add-Content $report "            <th>Deny Batch Job Logon</th>"
Add-Content $report "            <th>Deny Service Logon</th>"
Add-Content $report "            <th>Deny RDP Logon</th>"
Add-Content $report "          </tr></thead>"
Add-Content $report "          <tbody>"

Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Domain Controller User Rights Assignments reporting")

foreach($DC in $Global:DCs)
    {
        Try 
            {
                $DCD = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$DC+'.xml')
                $Domain = $DCD.Domain
                $DCHostName = $DC
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Domain Controller User Rights Assignments on the server: "+$DC)
                [xml]$XmlDocument = Get-Content -Path ("C:\Temp\Canopy\Discovery\RSOP_"+$DC+".xml")
                $us = $XmlDocument.Rsop.ComputerResults.ExtensionData.Extension.UserRightsAssignment | Where-Object {$_.Name -eq 'SeDenyRemoteInteractiveLogonRight' -or $_.Name -eq 'SeDenyBatchLogonRight' -or $_.Name -eq 'SeDenyNetworkLogonRight' -or $_.Name -eq 'SeDenyServiceLogonRight'}

                $dnsvc = ''; $dnnet = ''; $dnbat = ''; $dnrdp = ''
                $dnsvc = ($us | Where-Object {$_.Name -eq 'SeDenyServiceLogonRight'}).Member.Name.'#text'
                $dnnet = ($us | Where-Object {$_.Name -eq 'SeDenyNetworkLogonRight'}).Member.Name.'#text'
                $dnbat = ($us | Where-Object {$_.Name -eq 'SeDenyBatchLogonRight'}).Member.Name.'#text'
                $dnrdp = ($us | Where-Object {$_.Name -eq 'SeDenyRemoteInteractiveLogonRight'}).Member.Name.'#text'

                Add-Content $report "          <tr>"
                Add-Content $report "            <td>$Domain</td>"
                Add-Content $report "            <td>$DCHostName</td>"

                if ($dnnet -like '*\Administrator') { Add-Content $report "            <td bgcolor=$TableSuccessColor>$dnnet</td>" }
                else { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$dnnet</font></td>" }

                if ($dnbat -like '*\Administrator') { Add-Content $report "            <td bgcolor=$TableSuccessColor>$dnbat</td>" }
                else { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$dnbat</font></td>" }

                if ($dnsvc -like '*\Administrator') { Add-Content $report "            <td bgcolor=$TableSuccessColor>$dnsvc</td>" }
                else { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$dnsvc</font></td>" }

                if ($dnrdp -like '*\Administrator') { Add-Content $report "            <td bgcolor=$TableSuccessColor>$dnrdp</td>" }
                else { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$dnrdp</font></td>" }

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Ending Domain Controller User Rights Assignments for: "+$DC)
                Add-Content $report "          </tr>"
            }
        Catch {
            Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - ------------- Errors found -------------")
            Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during reporting: "+$_.Exception.Message)
        }
    }

Add-Content $report "          </tbody></table>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='note-box'>Per <a href='https://docs.microsoft.com/en-us/windows-server/identity/ad-ds/plan/security-best-practices/appendix-d--securing-built-in-administrator-accounts-in-active-directory' target='_blank' rel='external'>Appendix D: Securing Built-In Administrator Accounts</a>, the built-in Administrator account should be denied network logon, RDP logon, batch job logon, and service logon on all DCs.</div>"

Add-Content $report "      <div class='section-footer'><a href='#top' class='back-button'>Back to top</a></div>"
Add-Content $report "    </div>"

#---------------------------------------------------------------------------------------------------[Inventory Tab]--------------------------------------------------------

Add-Content $report "    <div id='Inventory' class='tabcontent' style='display:none'>"
Add-Content $report "      <div class='section-header'>"
Add-Content $report "        <h2>Hardware &amp; Software Inventory</h2>"
Add-Content $report "        <p>Hardware specifications and installed software inventory across all Domain Controllers. For AD-specific details, password policies, groups, and OUs see the <strong>Directory Structure & Policies</strong> tab.</p>"
Add-Content $report "      </div>"

#---------------------------------------------------------------------------------------------------[Hardware]--------------------------------------------------------

Write-Host 'Analyzing and Reporting Domain Controllers Hardware..'
Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Begining Domain Controller's Hardware Reporting.")

Add-Content $report "      <p class='subsection-title'>Hardware Overview</p>"
Add-Content $report "      <div class='table-wrap'>"
Add-Content $report "        <table>"
Add-Content $report "          <thead><tr>"
Add-Content $report "            <th>Domain</th>"
Add-Content $report "            <th>Domain Controller</th>"
Add-Content $report "            <th>Physical Memory</th>"
Add-Content $report "            <th>CPU Cores</th>"
Add-Content $report "            <th>% Free Space (C:)</th>"
Add-Content $report "            <th>Last Boot</th>"
Add-Content $report "            <th>Install Date</th>"
Add-Content $report "            <th>BIOS Version</th>"
Add-Content $report "          </tr></thead>"
Add-Content $report "          <tbody>"

Foreach($DC in $Global:DCs) 
    {
        Try
            {
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Begining Hardware Reporting of:"+$DC)
                $DCD = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$DC+'.xml')
                $Domain = $DCD.Domain
                $DCHostName = $DC
                $Proc = $DCD.HW_LogicalProc
                $FreeSpace = ($DCD.HW_FreeSpace | Where-Object {$_.InstanceName -eq 'c:'}).CookedValue.ToString('###.##')
                $InvMem = $DCD.HW_Mem
                $InvBoot = $DCD.HW_Boot
                $InvInst = $DCD.HW_Install
                $InvBios = $DCD.HW_BIOS
                $InvBiosDate = ($InvBios.Split(",")[(($InvBios.Split(",").count)-1)])
                $InvBiosDate = [Convert]::ToDateTime($InvBiosDate, [System.Globalization.DateTimeFormatInfo]::CurrentInfo)

                Add-Content $report "          <tr>"
                Add-Content $report "            <td>$Domain</td>"
                Add-Content $report "            <td>$DCHostName</td>"
                Add-Content $report "            <td>$InvMem</td>"
                Add-Content $report "            <td>$Proc</td>"

                if($FreeSpace -le 10) { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$FreeSpace %</font></td>" }
                else { Add-Content $report "            <td>$FreeSpace %</td>" }

                Add-Content $report "            <td>$InvBoot</td>"
                Add-Content $report "            <td>$InvInst</td>"

                if((New-TimeSpan -Start $InvBiosDate -End (Get-Date)).TotalDays -ge 365 -and (New-TimeSpan -Start $InvBiosDate -End (Get-Date)).TotalDays -le 900) {
                    Add-Content $report "            <td bgcolor=$TableMeadiumColor>$InvBios</td>"
                } elseif((New-TimeSpan -Start $InvBiosDate -End (Get-Date)).TotalDays -gt 900) {
                    Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$InvBios</font></td>"
                } else {
                    Add-Content $report "            <td>$InvBios</td>"
                }
                Add-Content $report "          </tr>"
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - End of Hardware Reporting for server:"+$DC)
            }
        Catch {
            Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during reporting: "+$_.Exception.Message)
        }
    }

Add-Content $report "          </tbody></table>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='note-box'>Schedule regular server restarts and keep firmware and drivers updated to maintain security and compatibility.</div>"

#---------------------------------------------------------------------------------------------------[Software]--------------------------------------------------------

Write-Host 'Analyzing and Reporting Domain Controllers Software..'
Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Begining Domain Controller's Installed Software Reporting.")

Add-Content $report "      <p class='subsection-title'>Installed Software</p>"
Add-Content $report "      <div class='note-box' style='margin-bottom:16px'>Less is more on Domain Controllers. Remove any software that is not strictly necessary. Non-Microsoft software is highlighted below. Regularly verify installed software for known vulnerabilities.</div>"

Foreach($DC in $Global:DCs) 
    {
        Add-Content $report "      <h4 class='dc-label'>$DC</h4>"
        Add-Content $report "      <div class='table-wrap'>"
        Add-Content $report "        <table>"
        Add-Content $report "          <thead><tr>"
        Add-Content $report "            <th>Domain</th>"
        Add-Content $report "            <th>Domain Controller</th>"
        Add-Content $report "            <th>Software Name</th>"
        Add-Content $report "            <th>Arch</th>"
        Add-Content $report "            <th>Version</th>"
        Add-Content $report "            <th>Publisher</th>"
        Add-Content $report "            <th>CVE Search</th>"
        Add-Content $report "          </tr></thead>"
        Add-Content $report "          <tbody>"
        Try
            {
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Begining Software Reporting of:"+$DC)
                $DCD = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$DC+'.xml')
                $Software64 = $DCD.InstalledSoftwaresx64   
                $Software86 = $DCD.InstalledSoftwaresx86
                $Domain = $DCD.Domain
                $DCHostName = $DC

                Foreach ($sw in $Software64)
                    {
                        If ($sw.DisplayName)
                            {
                                $SWD = $sw.DisplayName
                                $SWDV = $sw.DisplayVersion
                                $SWDP = $sw.Publisher
                                $SWDLink = $SWD.replace(' ','+')
                                $SWDVLink = $SWDV.replace(' ','+')
                                $SWDPLink = $SWDP.replace(' ','+')

                                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Reporting of:"+$SWD)

                                Add-Content $report "          <tr>"
                                Add-Content $report "            <td>$Domain</td>"
                                Add-Content $report "            <td>$DCHostName</td>"

                                if ($SWDP -like '*Microsoft*') { Add-Content $report "            <td>$SWD</td>" }
                                else { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$SWD</font></td>" }

                                Add-Content $report "            <td>x64</td>"
                                Add-Content $report "            <td>$SWDV</td>"

                                if ($SWDP -like '*Microsoft*') { Add-Content $report "            <td>$SWDP</td>" }
                                else { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$SWDP</font></td>" }

                                Add-Content $report "            <td><a href='https://www.cvedetails.com/version-search.php?vendor=$SWDPLink&product=$SWDLink&version=$SWDVLink' target='_blank' rel='external'>Search CVE</a></td>"
                                Add-Content $report "          </tr>"
                            }
                    }

                Foreach ($sw in $Software86)
                    {
                        If($sw.DisplayName)
                            {
                                $SWD = $sw.DisplayName
                                $SWDV = $sw.DisplayVersion
                                $SWDP = $sw.Publisher
                                $SWDLink = $SWD.replace(' ','+')
                                $SWDVLink = $SWDV.replace(' ','+')
                                $SWDPLink = $SWDP.replace(' ','+')

                                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Reporting of:"+$SWD)

                                Add-Content $report "          <tr>"
                                Add-Content $report "            <td>$Domain</td>"
                                Add-Content $report "            <td>$DCHostName</td>"

                                if ($SWDP -like '*Microsoft*') { Add-Content $report "            <td>$SWD</td>" }
                                else { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$SWD</font></td>" }

                                Add-Content $report "            <td>x86</td>"
                                Add-Content $report "            <td>$SWDV</td>"

                                if ($SWDP -like '*Microsoft*') { Add-Content $report "            <td>$SWDP</td>" }
                                else { Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$SWDP</font></td>" }

                                Add-Content $report "            <td><a href='https://www.cvedetails.com/version-search.php?vendor=$SWDPLink&product=$SWDLink&version=$SWDVLink' target='_blank' rel='external'>Search CVE</a></td>"
                                Add-Content $report "          </tr>"
                            }
                    }

                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - End of Software Reporting for server:"+$DC)
            }
        Catch {
            Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - The following error ocurred during Reporting: "+$_.Exception.Message)
        }
        Finally {
            Add-Content $report "          </tbody></table>"
            Add-Content $report "      </div>"
        }
    }

Add-Content $report "      <div class='section-footer'><a href='#top' class='back-button'>Back to top</a></div>"
Add-Content $report "    </div>"


#===============================================================================================[Directory Structure & Policies Tab]
Write-Host 'Reporting Directory Structure & Policies..'
Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Directory Structure & Policy Reporting")

Add-Content $report "    <div id='ADDetails' class='tabcontent' style='display:none'>"
Add-Content $report "      <div class='section-header'>"
Add-Content $report "        <h2>Active Directory Details</h2>"
Add-Content $report "        <p>Detailed inventory of AD Groups, Organisational Units, Password Policies, Replication Topology, and Schema version.</p>"
Add-Content $report "      </div>"

#--- Schema Version
$ForestData = Import-Clixml -Path 'C:\Temp\Canopy\Discovery\Forest.xml' -ErrorAction SilentlyContinue

# Check if Forest.xml has the new fields (requires re-run with updated script)
if (-not $ForestData -or (-not $ForestData.SchemaVersion -and -not $ForestData.ReplSites -and -not $ForestData.AllGroups)) {
    Add-Content $report "      <div class='warn-box'>Directory Structure & Policy data not available. Please run the script again to collect this data. Old discovery files have been cleared automatically.</div>"
}

Add-Content $report "      <p class='subsection-title'>Forest &amp; Schema</p>"
Add-Content $report "      <div class='table-wrap' style='max-width:520px'>"
Add-Content $report "        <table class='vertical-table'>"
Add-Content $report "          <tr><th>Forest Name</th><td>$($ForestData.ForestName)</td></tr>"

$SchemaNum = $ForestData.SchemaVersion
if ($SchemaNum) {
    $SchemaName = switch ($SchemaNum) {
        13  { 'Windows Server 2000' }
        30  { 'Windows Server 2003' }
        31  { 'Windows Server 2003 R2' }
        44  { 'Windows Server 2008' }
        47  { 'Windows Server 2008 R2' }
        56  { 'Windows Server 2012' }
        69  { 'Windows Server 2012 R2' }
        87  { 'Windows Server 2016' }
        88  { 'Windows Server 2019' }
        91  { 'Windows Server 2022' }
        default { 'Unknown' }
    }
    Add-Content $report "          <tr><th>Schema Version</th><td style='font-family:var(--font-mono)'>$SchemaNum &nbsp;<span style='color:var(--text-muted)'>($SchemaName)</span></td></tr>"
}

Add-Content $report "        </table>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='note-box'>Keep the AD Schema updated. Raising the schema version unlocks new features and security improvements.</div>"

#--- Replication Sites
if ($ForestData.ReplSites) {
    Add-Content $report "      <p class='subsection-title'>Replication Sites</p>"
    Add-Content $report "      <div class='table-wrap'>"
    Add-Content $report "        <table>"
    Add-Content $report "          <thead><tr><th>#</th><th>Site Name</th><th>Distinguished Name</th></tr></thead>"
    Add-Content $report "          <tbody>"
    $siteNum = 1
    foreach ($site in $ForestData.ReplSites) {
        Add-Content $report "          <tr><td>$siteNum</td><td>$($site.Name)</td><td style='font-family:var(--font-mono);font-size:11px'>$($site.DistinguishedName)</td></tr>"
        $siteNum++
    }
    Add-Content $report "          </tbody></table>"
    Add-Content $report "      </div>"
}

#--- Replication Subnets
if ($ForestData.ReplSubnets) {
    Add-Content $report "      <p class='subsection-title'>Replication Subnets</p>"
    Add-Content $report "      <div class='table-wrap'>"
    Add-Content $report "        <table>"
    Add-Content $report "          <thead><tr><th>Subnet</th><th>Site</th><th>Location</th><th>Description</th></tr></thead>"
    Add-Content $report "          <tbody>"
    foreach ($subnet in $ForestData.ReplSubnets) {
        Add-Content $report "          <tr><td style='font-family:var(--font-mono)'>$($subnet.Name)</td><td>$($subnet.Site)</td><td>$($subnet.Location)</td><td>$($subnet.Description)</td></tr>"
    }
    Add-Content $report "          </tbody></table>"
    Add-Content $report "      </div>"
}

#--- Replication Site Links
if ($ForestData.ReplSiteLinks) {
    Add-Content $report "      <p class='subsection-title'>Replication Site Links</p>"
    Add-Content $report "      <div class='table-wrap'>"
    Add-Content $report "        <table>"
    Add-Content $report "          <thead><tr><th>Name</th><th>Protocol</th><th>Cost</th><th>Frequency (min)</th><th>Sites Included</th></tr></thead>"
    Add-Content $report "          <tbody>"
    foreach ($link in $ForestData.ReplSiteLinks) {
        $sitesStr = ($link.SitesIncluded -join ', ')
        Add-Content $report "          <tr><td>$($link.Name)</td><td style='font-family:var(--font-mono)'>$($link.InterSiteTransportProtocol)</td><td>$($link.Cost)</td><td>$($link.ReplicationFrequencyInMinutes)</td><td style='font-size:12px'>$sitesStr</td></tr>"
    }
    Add-Content $report "          </tbody></table>"
    Add-Content $report "      </div>"
    Add-Content $report "      <div class='note-box'>Review site link costs and replication frequency. Ensure all sites are connected and replication intervals are appropriate for your environment.</div>"
}

#--- Per-Domain: Groups, OUs, Password Policies
Foreach ($DomName in $Global:DomainNames) {

    $DomData = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Domain_'+$DomName+'.xml') -ErrorAction SilentlyContinue
    if (-not $DomData) { continue }

    # Load new data from dedicated XML files (saved directly by discovery jobs)
    $AllGrpsXml = $null
    $OUsXml     = $null
    $PwdPolXml  = $null
    $FGPwdXml   = $null
    if (Test-Path ('C:\Temp\Canopy\Discovery\AllGroups_'+$DomName+'.xml')) {
        $AllGrpsXml = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\AllGroups_'+$DomName+'.xml') -ErrorAction SilentlyContinue
    }
    if (Test-Path ('C:\Temp\Canopy\Discovery\OUs_'+$DomName+'.xml')) {
        $OUsXml = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\OUs_'+$DomName+'.xml') -ErrorAction SilentlyContinue
    }
    if (Test-Path ('C:\Temp\Canopy\Discovery\PwdPolicy_'+$DomName+'.xml')) {
        $PwdPolXml = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\PwdPolicy_'+$DomName+'.xml') -ErrorAction SilentlyContinue
    }
    if (Test-Path ('C:\Temp\Canopy\Discovery\FGPwd_'+$DomName+'.xml')) {
        $FGPwdXml = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\FGPwd_'+$DomName+'.xml') -ErrorAction SilentlyContinue
    }

    Add-Content $report "      <div class='section-header' style='margin-top:40px'>"
    Add-Content $report "        <h2>$DomName</h2>"
    Add-Content $report "        <p>Groups, Organisational Units, and Password Policies for this domain.</p>"
    Add-Content $report "      </div>"

    #--- Default Password Policy
    $PwdPol = $PwdPolXml
    if ($PwdPol) {
        Add-Content $report "      <p class='subsection-title'>Default Domain Password Policy</p>"
        Add-Content $report "      <div class='table-wrap vertical-table-wrap'>"
        Add-Content $report "        <table class='vertical-table'>"
        Add-Content $report "          <tr><th>Min Password Length</th>"
        if ($PwdPol.MinPasswordLength -lt 8) { Add-Content $report "          <td bgcolor='#C0392B'><font color='#FFFFFF'>$($PwdPol.MinPasswordLength) characters</font></td></tr>" }
        elseif ($PwdPol.MinPasswordLength -lt 12) { Add-Content $report "          <td bgcolor='#E67E22'>$($PwdPol.MinPasswordLength) characters</td></tr>" }
        else { Add-Content $report "          <td bgcolor='#27AE60'>$($PwdPol.MinPasswordLength) characters</td></tr>" }
        Add-Content $report "          <tr><th>Password History</th><td>$($PwdPol.PasswordHistoryCount) passwords remembered</td></tr>"
        Add-Content $report "          <tr><th>Max Password Age</th><td>$($PwdPol.MaxPasswordAge.Days) days</td></tr>"
        Add-Content $report "          <tr><th>Min Password Age</th><td>$($PwdPol.MinPasswordAge.Days) days</td></tr>"
        Add-Content $report "          <tr><th>Complexity Enabled</th>"
        if ($PwdPol.ComplexityEnabled) { Add-Content $report "          <td bgcolor='#27AE60'>Yes</td></tr>" }
        else { Add-Content $report "          <td bgcolor='#C0392B'><font color='#FFFFFF'>No</font></td></tr>" }
        Add-Content $report "          <tr><th>Reversible Encryption</th>"
        if ($PwdPol.ReversibleEncryptionEnabled) { Add-Content $report "          <td bgcolor='#C0392B'><font color='#FFFFFF'>Enabled</font></td></tr>" }
        else { Add-Content $report "          <td bgcolor='#27AE60'>Disabled</td></tr>" }
        Add-Content $report "          <tr><th>Lockout Threshold</th>"
        if ($PwdPol.LockoutThreshold -eq 0) { Add-Content $report "          <td bgcolor='#C0392B'><font color='#FFFFFF'>0 (never lockout)</font></td></tr>" }
        else { Add-Content $report "          <td bgcolor='#27AE60'>$($PwdPol.LockoutThreshold) attempts</td></tr>" }
        Add-Content $report "          <tr><th>Lockout Duration</th><td>$($PwdPol.LockoutDuration.Minutes) minutes</td></tr>"
        Add-Content $report "          <tr><th>Lockout Observation Window</th><td>$($PwdPol.LockoutObservationWindow.Minutes) minutes</td></tr>"
        Add-Content $report "        </table>"
        Add-Content $report "      </div>"
    }

    #--- Fine-Grained Password Policies
    $FGPwd = $FGPwdXml
    if ($FGPwd) {
        Add-Content $report "      <p class='subsection-title'>Fine-Grained Password Policies ($(@($FGPwd).Count) found)</p>"
        Add-Content $report "      <div class='table-wrap'>"
        Add-Content $report "        <table>"
        Add-Content $report "          <thead><tr><th>Name</th><th>Precedence</th><th>Min Length</th><th>Max Age</th><th>Complexity</th><th>Lockout</th><th>Applies To</th></tr></thead>"
        Add-Content $report "          <tbody>"
        foreach ($fg in $FGPwd) {
            $appStr = ($fg.AppliesTo -join ', ')
            Add-Content $report "          <tr><td>$($fg.Name)</td><td>$($fg.Precedence)</td><td>$($fg.MinPasswordLength)</td><td>$($fg.MaxPasswordAge.Days)d</td>"
            if ($fg.ComplexityEnabled) { Add-Content $report "          <td bgcolor='#27AE60'>Yes</td>" }
            else { Add-Content $report "          <td bgcolor='#C0392B'><font color='#FFFFFF'>No</font></td>" }
            Add-Content $report "          <td>$($fg.LockoutThreshold)</td><td style='font-size:11.5px'>$appStr</td></tr>"
        }
        Add-Content $report "          </tbody></table>"
        Add-Content $report "      </div>"
    } else {
        Add-Content $report "      <p class='subsection-title'>Fine-Grained Password Policies</p>"
        Add-Content $report "      <div class='note-box'>No fine-grained password policies found in $DomName. Consider creating them for privileged accounts such as service accounts and administrators.</div>"
    }

    #--- All Groups
    $AllGrps = $AllGrpsXml
    if ($AllGrps) {
        $totalGroups   = @($AllGrps).Count
        $secGlobal     = @($AllGrps | Where-Object {$_.GroupCategory -eq 'Security'   -and $_.GroupScope -eq 'Global'}).Count
        $secUniversal  = @($AllGrps | Where-Object {$_.GroupCategory -eq 'Security'   -and $_.GroupScope -eq 'Universal'}).Count
        $secDomLocal   = @($AllGrps | Where-Object {$_.GroupCategory -eq 'Security'   -and $_.GroupScope -eq 'DomainLocal'}).Count
        $distGroups    = @($AllGrps | Where-Object {$_.GroupCategory -eq 'Distribution'}).Count
        $emptyGroups   = @($AllGrps | Where-Object {$_.MemberCount   -eq 0}).Count

        Add-Content $report "      <p class='subsection-title'>AD Groups &mdash; $totalGroups Total</p>"
        Add-Content $report "      <div class='table-wrap' style='max-width:680px'>"
        Add-Content $report "        <table class='vertical-table'>"
        Add-Content $report "          <tr><th>Total Groups</th><td>$totalGroups</td></tr>"
        Add-Content $report "          <tr><th>Security &mdash; Global</th><td>$secGlobal</td></tr>"
        Add-Content $report "          <tr><th>Security &mdash; Universal</th><td>$secUniversal</td></tr>"
        Add-Content $report "          <tr><th>Security &mdash; Domain Local</th><td>$secDomLocal</td></tr>"
        Add-Content $report "          <tr><th>Distribution Groups</th><td>$distGroups</td></tr>"
        Add-Content $report "          <tr><th>Empty Groups (0 members)</th>"
        if ($emptyGroups -gt 0) { Add-Content $report "          <td bgcolor='#E67E22'>$emptyGroups</td></tr>" }
        else { Add-Content $report "          <td bgcolor='#27AE60'>$emptyGroups</td></tr>" }
        Add-Content $report "        </table>"
        Add-Content $report "      </div>"

        # Top 30 groups by member count table
        $TopGroups = $AllGrps | Sort-Object MemberCount -Descending | Select-Object -First 30
        Add-Content $report "      <p class='subsection-title' style='margin-top:24px'>Top Groups by Member Count</p>"
        Add-Content $report "      <div class='table-wrap'>"
        Add-Content $report "        <table>"
        Add-Content $report "          <thead><tr><th>Group Name</th><th>SamAccountName</th><th>Category</th><th>Scope</th><th>Members</th></tr></thead>"
        Add-Content $report "          <tbody>"
        foreach ($grp in $TopGroups) {
            Add-Content $report "          <tr><td>$($grp.Name)</td><td style='font-family:var(--font-mono);font-size:12px'>$($grp.SamAccountName)</td><td>$($grp.GroupCategory)</td><td>$($grp.GroupScope)</td><td>$($grp.MemberCount)</td></tr>"
        }
        Add-Content $report "          </tbody></table>"
        Add-Content $report "      </div>"
        Add-Content $report "      <div class='note-box'>Review empty groups and remove stale ones. Large universal security groups can impact logon token size and performance.</div>"
    }

    #--- Organisational Units
    $OUsData = $OUsXml
    if ($OUsData) {
        $totalOUs  = @($OUsData).Count
        $emptyOUs  = @($OUsData | Where-Object {$_.ChildCount -eq 0}).Count
        $unprotOUs = @($OUsData | Where-Object {$_.ProtectedFromAccidentalDeletion -eq $false}).Count

        Add-Content $report "      <p class='subsection-title'>Organisational Units &mdash; $totalOUs Total</p>"
        Add-Content $report "      <div class='table-wrap' style='max-width:680px'>"
        Add-Content $report "        <table class='vertical-table'>"
        Add-Content $report "          <tr><th>Total OUs</th><td>$totalOUs</td></tr>"
        Add-Content $report "          <tr><th>Empty OUs (no child objects)</th>"
        if ($emptyOUs -gt 0) { Add-Content $report "          <td bgcolor='#E67E22'>$emptyOUs</td></tr>" }
        else { Add-Content $report "          <td bgcolor='#27AE60'>0</td></tr>" }
        Add-Content $report "          <tr><th>Unprotected from Accidental Deletion</th>"
        if ($unprotOUs -gt 0) { Add-Content $report "          <td bgcolor='#E67E22'>$unprotOUs</td></tr>" }
        else { Add-Content $report "          <td bgcolor='#27AE60'>0</td></tr>" }
        Add-Content $report "        </table>"
        Add-Content $report "      </div>"

        Add-Content $report "      <div class='table-wrap'>"
        Add-Content $report "        <table>"
        Add-Content $report "          <thead><tr><th>OU Name</th><th>Child Objects</th><th>Protected from Deletion</th><th>Distinguished Name</th></tr></thead>"
        Add-Content $report "          <tbody>"
        foreach ($ou in ($OUsData | Sort-Object ChildCount -Descending)) {
            $protCell = if ($ou.ProtectedFromAccidentalDeletion) { "bgcolor='#27AE60'>Yes" } else { "bgcolor='#E67E22'>No" }
            Add-Content $report "          <tr><td>$($ou.Name)</td><td>$($ou.ChildCount)</td><td $protCell</td><td style='font-family:var(--font-mono);font-size:11px'>$($ou.DistinguishedName)</td></tr>"
        }
        Add-Content $report "          </tbody></table>"
        Add-Content $report "      </div>"
        Add-Content $report "      <div class='note-box'>Enable protection from accidental deletion on all OUs. Clean up empty OUs to maintain a clear and manageable directory structure.</div>"
    }
}

Add-Content $report "      <div class='section-footer'><a href='#top' class='back-button'>Back to top</a></div>"
Add-Content $report "    </div>"

#===============================================================================================[DHCP Tab]
Write-Host 'Reporting DHCP..'
Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting DHCP Reporting")

Add-Content $report "    <div id='DHCP' class='tabcontent' style='display:none'>"
Add-Content $report "      <div class='section-header'>"
Add-Content $report "        <h2>DHCP</h2>"
Add-Content $report "        <p>DHCP server configuration, scope summary, failover, DNS dynamic update settings, and exclusion ranges. Run from a DHCP server or with DHCP admin rights.</p>"
Add-Content $report "      </div>"

# DHCP Servers registered in AD
$ForestData2 = Import-Clixml -Path 'C:\Temp\Canopy\Discovery\Forest.xml' -ErrorAction SilentlyContinue
if ($ForestData2.DHCPServers) {
    Add-Content $report "      <p class='subsection-title'>DHCP Servers Registered in AD</p>"
    Add-Content $report "      <div class='table-wrap' style='max-width:680px'>"
    Add-Content $report "        <table>"
    Add-Content $report "          <thead><tr><th>DNS Name</th><th>IP Address</th></tr></thead>"
    Add-Content $report "          <tbody>"
    foreach ($srv in $ForestData2.DHCPServers) {
        Add-Content $report "          <tr><td>$($srv.DnsName)</td><td style='font-family:var(--font-mono)'>$($srv.IPAddress)</td></tr>"
    }
    Add-Content $report "          </tbody></table>"
    Add-Content $report "      </div>"
}

$DHCPData = $null
if (Test-Path 'C:\Temp\Canopy\Discovery\DHCP.xml') {
    $DHCPData = Import-Clixml -Path 'C:\Temp\Canopy\Discovery\DHCP.xml' -ErrorAction SilentlyContinue
}

if ($DHCPData) {

    # Server Settings
    $DS = $DHCPData.Settings
    if ($DS) {
        Add-Content $report "      <p class='subsection-title'>Server Settings</p>"
        Add-Content $report "      <div class='table-wrap vertical-table-wrap'>"
        Add-Content $report "        <table class='vertical-table'>"
        Add-Content $report "          <tr><th>Dynamic DNS Updates</th><td>$($DS.DynamicDnsQueueLength)</td></tr>"
        Add-Content $report "          <tr><th>Conflict Detection</th><td>$($DS.ConflictDetectionAttempts)</td></tr>"
        Add-Content $report "          <tr><th>Audit Log Enabled</th>"
        if ($DS.IsAuditLogEnabled) { Add-Content $report "          <td bgcolor='#27AE60'>Yes</td></tr>" }
        else { Add-Content $report "          <td bgcolor='#E67E22'>No</td></tr>" }
        Add-Content $report "          <tr><th>NPS Unreachable Action</th><td>$($DS.NpsUnreachableAction)</td></tr>"
        Add-Content $report "          <tr><th>Active Scopes</th><td bgcolor='#27AE60'>$($DHCPData.ActiveScopes)</td></tr>"
        Add-Content $report "          <tr><th>Inactive Scopes</th>"
        if ($DHCPData.InactiveScopes -gt 0) { Add-Content $report "          <td bgcolor='#E67E22'>$($DHCPData.InactiveScopes)</td></tr>" }
        else { Add-Content $report "          <td>$($DHCPData.InactiveScopes)</td></tr>" }
        Add-Content $report "        </table>"
        Add-Content $report "      </div>"
    }

    # DNS Settings
    $DnsSet = $DHCPData.DnsSetting
    if ($DnsSet) {
        Add-Content $report "      <p class='subsection-title'>DNS Dynamic Update Settings</p>"
        Add-Content $report "      <div class='table-wrap vertical-table-wrap'>"
        Add-Content $report "        <table class='vertical-table'>"
        Add-Content $report "          <tr><th>Dynamic Updates</th><td>$($DnsSet.DynamicUpdates)</td></tr>"
        Add-Content $report "          <tr><th>Delete DNS on Lease Expiry</th>"
        if ($DnsSet.DeleteDnsRROnLeaseExpiry) { Add-Content $report "          <td bgcolor='#27AE60'>Yes</td></tr>" }
        else { Add-Content $report "          <td bgcolor='#E67E22'>No</td></tr>" }
        Add-Content $report "          <tr><th>Update DNS Only for DHCP Clients</th><td>$($DnsSet.UpdateDnsRRForOlderClients)</td></tr>"
        Add-Content $report "          <tr><th>Disable DNS PTR Updates</th><td>$($DnsSet.DisableDnsPtrRRUpdate)</td></tr>"
        Add-Content $report "        </table>"
        Add-Content $report "      </div>"
    }

    # Failover
    $Failover = $DHCPData.Failover
    if ($Failover) {
        Add-Content $report "      <p class='subsection-title'>Failover Configuration</p>"
        Add-Content $report "      <div class='table-wrap'>"
        Add-Content $report "        <table>"
        Add-Content $report "          <thead><tr><th>Name</th><th>Mode</th><th>Partner Server</th><th>State</th><th>Max Client Lead Time</th><th>Reserve %</th></tr></thead>"
        Add-Content $report "          <tbody>"
        foreach ($fo in $Failover) {
            $foState = $fo.State
            $stateColor = if ($foState -eq 'Normal') { "bgcolor='#27AE60'" } elseif ($foState -eq 'CommunicationInterrupted') { "bgcolor='#C0392B'" } else { "bgcolor='#E67E22'" }
            Add-Content $report "          <tr><td>$($fo.Name)</td><td>$($fo.Mode)</td><td style='font-family:var(--font-mono)'>$($fo.PartnerServer)</td><td $stateColor>$foState</td><td>$($fo.MaxClientLeadTime)</td><td>$($fo.ReservePercent)%</td></tr>"
        }
        Add-Content $report "          </tbody></table>"
        Add-Content $report "      </div>"
    } else {
        Add-Content $report "      <p class='subsection-title'>Failover Configuration</p>"
        Add-Content $report "      <div class='note-box'>No DHCP failover configured. Consider configuring DHCP failover for high availability.</div>"
    }

    # Scope Summary
    $Scopes = $DHCPData.AllScopes
    if ($Scopes) {
        Add-Content $report "      <p class='subsection-title'>Scope Summary ($(@($Scopes).Count) scopes)</p>"
        Add-Content $report "      <div class='table-wrap'>"
        Add-Content $report "        <table>"
        Add-Content $report "          <thead><tr><th>Scope ID</th><th>Name</th><th>Subnet Mask</th><th>Start Range</th><th>End Range</th><th>Lease (days)</th><th>State</th></tr></thead>"
        Add-Content $report "          <tbody>"
        foreach ($scope in $Scopes) {
            $stateCol = if ($scope.State -eq 'Active') { "bgcolor='#27AE60'" } else { "bgcolor='#E67E22'" }
            Add-Content $report "          <tr><td style='font-family:var(--font-mono)'>$($scope.ScopeId)</td><td>$($scope.Name)</td><td style='font-family:var(--font-mono)'>$($scope.SubnetMask)</td><td style='font-family:var(--font-mono)'>$($scope.StartRange)</td><td style='font-family:var(--font-mono)'>$($scope.EndRange)</td><td>$($scope.LeaseDuration.Days)</td><td $stateCol>$($scope.State)</td></tr>"
        }
        Add-Content $report "          </tbody></table>"
        Add-Content $report "      </div>"
    }

    # Exclusion Ranges
    $Excl = $DHCPData.ExclusionRanges
    if ($Excl) {
        Add-Content $report "      <p class='subsection-title'>Exclusion Ranges</p>"
        Add-Content $report "      <div class='table-wrap'>"
        Add-Content $report "        <table>"
        Add-Content $report "          <thead><tr><th>Scope ID</th><th>Start Range</th><th>End Range</th></tr></thead>"
        Add-Content $report "          <tbody>"
        foreach ($ex in $Excl) {
            Add-Content $report "          <tr><td style='font-family:var(--font-mono)'>$($ex.ScopeId)</td><td style='font-family:var(--font-mono)'>$($ex.StartRange)</td><td style='font-family:var(--font-mono)'>$($ex.EndRange)</td></tr>"
        }
        Add-Content $report "          </tbody></table>"
        Add-Content $report "      </div>"
    }

    # Audit Log
    $AuditLog = $DHCPData.AuditLog
    if ($AuditLog) {
        Add-Content $report "      <p class='subsection-title'>Audit Log Configuration</p>"
        Add-Content $report "      <div class='table-wrap vertical-table-wrap'>"
        Add-Content $report "        <table class='vertical-table'>"
        Add-Content $report "          <tr><th>Enable</th>"
        if ($AuditLog.Enable) { Add-Content $report "          <td bgcolor='#27AE60'>Yes</td></tr>" }
        else { Add-Content $report "          <td bgcolor='#E67E22'>No</td></tr>" }
        Add-Content $report "          <tr><th>Path</th><td style='font-family:var(--font-mono)'>$($AuditLog.Path)</td></tr>"
        Add-Content $report "          <tr><th>Max Size (MB)</th><td>$($AuditLog.MaxMBFileSize)</td></tr>"
        Add-Content $report "          <tr><th>Disk Check Interval</th><td>$($AuditLog.DiskCheckInterval)</td></tr>"
        Add-Content $report "        </table>"
        Add-Content $report "      </div>"
    }

    Add-Content $report "      <div class='note-box'>Ensure DHCP audit logging is enabled, failover is configured for HA, and all inactive scopes are reviewed or removed.</div>"

} else {
    Add-Content $report "      <div class='note-box'>DHCP data not collected. Run this script on a DHCP server or with DHCP administrator privileges to populate this section.</div>"
}

Add-Content $report "      <div class='section-footer'><a href='#top' class='back-button'>Back to top</a></div>"
Add-Content $report "    </div>"

#===============================================================================================[DNS Tab]
Write-Host 'Reporting DNS..'
Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting DNS Tab Reporting")

Add-Content $report "    <div id='DNS' class='tabcontent' style='display:none'>"
Add-Content $report "      <div class='section-header'>"
Add-Content $report "        <h2>DNS</h2>"
Add-Content $report "        <p>DNS server security settings, zone inventory, conditional forwarders, response rate limiting, and diagnostic logging configuration across all Domain Controllers.</p>"
Add-Content $report "      </div>"

#--- DNS Security Settings (Socket Pool, Cache Locking, Debug Logging, Listening IPs)
Add-Content $report "      <p class='subsection-title'>DNS Server Security Settings</p>"
Add-Content $report "      <div class='table-wrap'>"
Add-Content $report "        <table>"
Add-Content $report "          <thead><tr>"
Add-Content $report "            <th>Domain Controller</th>"
Add-Content $report "            <th title='Socket pool randomises source ports to mitigate cache poisoning (CVE-2008-1447). Recommended minimum: 2500.'>Socket Pool</th>"
Add-Content $report "            <th title='Cache locking prevents cached records from being overwritten while still valid. Should be 100.'>Cache Lock %</th>"
Add-Content $report "            <th title='Max TTL for cached records. Unusually high values increase poisoning risk.'>Max Cache TTL</th>"
Add-Content $report "            <th title='Round robin rotates response order for load balancing.'>Round Robin</th>"
Add-Content $report "            <th title='Returns IPs in the same subnet as the querying client first.'>Local Net Priority</th>"
Add-Content $report "            <th title='Debug logging to file has a performance impact. Should be disabled in production.'>Debug Logging</th>"
Add-Content $report "            <th title='DNS should not listen on all interfaces. Restrict to DC IP only.'>Listening IPs</th>"
Add-Content $report "          </tr></thead>"
Add-Content $report "          <tbody>"

foreach ($DC in $Global:DCs)
    {
        Try
            {
                $DCD = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$DC+'.xml')
                $DDNS = $DCD.DNS
                if (![string]::IsNullOrEmpty($DDNS))
                    {
                        $DNSDiagDat  = $DCD.DNSDiag
                        $SocketPool  = $DDNS.ServerSetting.SocketPoolSize
                        $CacheLock   = $DDNS.ServerCache.LockingPercent
                        $MaxCacheTTL = $DDNS.ServerCache.MaxTTL
                        $RoundRobin  = $DDNS.ServerSetting.RoundRobin
                        $LocalNetPri = $DDNS.ServerSetting.LocalNetPriority
                        $ListenIPs   = ($DDNS.ServerSetting.ListeningIPAddress -join ', ')
                        $DebugLog    = if ($DNSDiagDat) { $DNSDiagDat.EnableLoggingToFile } else { $null }

                        Add-Content $report "          <tr>"
                        Add-Content $report "            <td>$DC</td>"

                        if ([string]::IsNullOrEmpty($SocketPool)) {
                            Add-Content $report "            <td>N/A</td>"
                        } elseif ($SocketPool -lt 2500) {
                            Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$SocketPool</font></td>"
                        } else {
                            Add-Content $report "            <td bgcolor=$TableSuccessColor>$SocketPool</td>"
                        }

                        if ([string]::IsNullOrEmpty($CacheLock)) {
                            Add-Content $report "            <td>N/A</td>"
                        } elseif ($CacheLock -lt 100) {
                            Add-Content $report "            <td bgcolor=$TableMeadiumColor>$CacheLock</td>"
                        } else {
                            Add-Content $report "            <td bgcolor=$TableSuccessColor>$CacheLock</td>"
                        }

                        Add-Content $report "            <td>$MaxCacheTTL</td>"
                        Add-Content $report "            <td>$RoundRobin</td>"
                        Add-Content $report "            <td>$LocalNetPri</td>"

                        if ($DebugLog -eq $true) {
                            Add-Content $report "            <td bgcolor=$TableMeadiumColor>Enabled</td>"
                        } elseif ($DebugLog -eq $false) {
                            Add-Content $report "            <td bgcolor=$TableSuccessColor>Disabled</td>"
                        } else {
                            Add-Content $report "            <td>N/A</td>"
                        }

                        if ([string]::IsNullOrEmpty($ListenIPs)) {
                            Add-Content $report "            <td>All Interfaces</td>"
                        } else {
                            Add-Content $report "            <td style='font-family:var(--font-mono);font-size:12px'>$ListenIPs</td>"
                        }

                        Add-Content $report "          </tr>"
                    }
            }
        Catch
            {
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - DNS Security Settings error for "+$DC+": "+$_.Exception.Message)
            }
    }

Add-Content $report "          </tbody></table>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='note-box'>Socket Pool below 2500 increases vulnerability to cache poisoning. Cache Lock should always be 100. Disable debug logging in production as it impacts performance. See <a href='https://support.microsoft.com/en-us/help/2678371' target='_blank' rel='external'>DNS Server vulnerability to cache snooping</a>.</div>"

#--- DNS Response Rate Limiting
Add-Content $report "      <p class='subsection-title'>Response Rate Limiting (RRL)</p>"
Add-Content $report "      <div class='table-wrap'>"
Add-Content $report "        <table>"
Add-Content $report "          <thead><tr>"
Add-Content $report "            <th>Domain Controller</th>"
Add-Content $report "            <th title='LogOnly = logging without enforcement. Enable = active RRL. Disabled = no protection.'>Mode</th>"
Add-Content $report "            <th>Responses/sec</th>"
Add-Content $report "            <th>Errors/sec</th>"
Add-Content $report "            <th>Window (sec)</th>"
Add-Content $report "            <th title='1 in N queries are allowed through to prevent false-positive drops.'>Leak Rate</th>"
Add-Content $report "            <th title='1 in N queries get a truncated response to trigger TCP fallback.'>Truncate Rate</th>"
Add-Content $report "          </tr></thead>"
Add-Content $report "          <tbody>"

foreach ($DC in $Global:DCs)
    {
        Try
            {
                $DCD = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$DC+'.xml')
                $RRLDat = $DCD.DNSRRL
                Add-Content $report "          <tr>"
                Add-Content $report "            <td>$DC</td>"
                if (![string]::IsNullOrEmpty($RRLDat))
                    {
                        if ($RRLDat.Mode -eq 'Enable') {
                            Add-Content $report "            <td bgcolor=$TableSuccessColor>$($RRLDat.Mode)</td>"
                        } elseif ($RRLDat.Mode -eq 'LogOnly') {
                            Add-Content $report "            <td bgcolor=$TableMeadiumColor>LogOnly</td>"
                        } else {
                            Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$($RRLDat.Mode)</font></td>"
                        }
                        Add-Content $report "            <td>$($RRLDat.ResponsesPerSec)</td>"
                        Add-Content $report "            <td>$($RRLDat.ErrorsPerSec)</td>"
                        Add-Content $report "            <td>$($RRLDat.WindowInSec)</td>"
                        Add-Content $report "            <td>$($RRLDat.LeakRate)</td>"
                        Add-Content $report "            <td>$($RRLDat.TruncateRate)</td>"
                    }
                else
                    {
                        Add-Content $report "            <td bgcolor=$TableMeadiumColor>Not Configured</td>"
                        Add-Content $report "            <td colspan='5'>&mdash;</td>"
                    }
                Add-Content $report "          </tr>"
            }
        Catch
            {
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - DNS RRL error for "+$DC+": "+$_.Exception.Message)
            }
    }

Add-Content $report "          </tbody></table>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='note-box'>Enable RRL on all DNS servers to prevent DNS amplification attacks. Start with LogOnly mode to baseline traffic before switching to Enable. See <a href='https://docs.microsoft.com/en-us/previous-versions/windows/it-pro/windows-server-2012-r2-and-2012/dn593608(v=ws.11)' target='_blank' rel='external'>DNS Response Rate Limiting</a>.</div>"

#--- DNS Zone Inventory
Add-Content $report "      <p class='subsection-title'>DNS Zone Inventory</p>"
Add-Content $report "      <div class='note-box' style='margin-bottom:16px'>Primary zones not integrated with AD are shown in red &mdash; they lack replication and have a single point of failure. Forward zones with Dynamic Update disabled are flagged orange.</div>"

foreach ($DC in $Global:DCs)
    {
        $DCD = $null
        Try
            {
                $DCD = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$DC+'.xml')
                $ZonesData = $DCD.DNSZones
                if ($ZonesData)
                    {
                        $ForwardZones  = @($ZonesData | Where-Object { !$_.IsReverseLookupZone -and $_.ZoneType -ne 'Forwarder' -and $_.ZoneName -ne '.' })
                        $ReverseZones  = @($ZonesData | Where-Object { $_.IsReverseLookupZone })
                        $TotalZones    = @($ZonesData | Where-Object { $_.ZoneName -ne '.' }).Count

                        Add-Content $report "      <h4 class='dc-label'>$DC &mdash; $TotalZones zones</h4>"
                        Add-Content $report "      <div class='table-wrap'>"
                        Add-Content $report "        <table>"
                        Add-Content $report "          <thead><tr>"
                        Add-Content $report "            <th>Zone Name</th>"
                        Add-Content $report "            <th>Type</th>"
                        Add-Content $report "            <th>Dynamic Update</th>"
                        Add-Content $report "            <th>Replication</th>"
                        Add-Content $report "            <th>AD Integrated</th>"
                        Add-Content $report "            <th>Reverse</th>"
                        Add-Content $report "            <th>DNSSEC Signed</th>"
                        Add-Content $report "            <th>Aging</th>"
                        Add-Content $report "          </tr></thead>"
                        Add-Content $report "          <tbody>"

                        foreach ($Zone in ($ZonesData | Where-Object { $_.ZoneName -ne '.' } | Sort-Object IsReverseLookupZone, ZoneName))
                            {
                                Add-Content $report "          <tr>"

                                # Zone name -- flag non-AD-integrated primaries
                                if ($Zone.ZoneType -eq 'Primary' -and !$Zone.IsDsIntegrated) {
                                    Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$($Zone.ZoneName)</font></td>"
                                } else {
                                    Add-Content $report "            <td style='font-family:var(--font-mono);font-size:12px'>$($Zone.ZoneName)</td>"
                                }

                                Add-Content $report "            <td>$($Zone.ZoneType)</td>"

                                # Dynamic Update -- NonsecureAndSecure is a risk
                                if ($Zone.DynamicUpdate -eq 'NonsecureAndSecure') {
                                    Add-Content $report "            <td bgcolor=$TableErrorColor><font color=$TableFontOnError>$($Zone.DynamicUpdate)</font></td>"
                                } elseif ($Zone.DynamicUpdate -eq 'Secure') {
                                    Add-Content $report "            <td bgcolor=$TableSuccessColor>$($Zone.DynamicUpdate)</td>"
                                } elseif ($Zone.DynamicUpdate -eq 'None' -and !$Zone.IsReverseLookupZone) {
                                    Add-Content $report "            <td bgcolor=$TableMeadiumColor>$($Zone.DynamicUpdate)</td>"
                                } else {
                                    Add-Content $report "            <td>$($Zone.DynamicUpdate)</td>"
                                }

                                Add-Content $report "            <td>$($Zone.ReplicationScope)</td>"

                                if ($Zone.IsDsIntegrated) {
                                    Add-Content $report "            <td bgcolor=$TableSuccessColor>Yes</td>"
                                } else {
                                    Add-Content $report "            <td bgcolor=$TableMeadiumColor>No</td>"
                                }

                                Add-Content $report "            <td>$(if($Zone.IsReverseLookupZone){'Yes'}else{'No'})</td>"

                                if ($Zone.IsSigned -eq $true) {
                                    Add-Content $report "            <td bgcolor=$TableSuccessColor>Yes</td>"
                                } else {
                                    Add-Content $report "            <td>No</td>"
                                }

                                if ($Zone.AgingEnabled -eq $true) {
                                    Add-Content $report "            <td bgcolor=$TableSuccessColor>Enabled</td>"
                                } else {
                                    Add-Content $report "            <td bgcolor=$TableMeadiumColor>Disabled</td>"
                                }

                                Add-Content $report "          </tr>"
                            }

                        Add-Content $report "          </tbody></table>"
                        Add-Content $report "      </div>"
                    }
            }
        Catch
            {
                Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Err - DNS Zone Inventory error for "+$DC+": "+$_.Exception.Message)
            }
    }

Add-Content $report "      <div class='note-box'>All forward zones should be AD-integrated with Secure dynamic updates. Enable aging on all zones to prevent stale record buildup. Avoid NonsecureAndSecure dynamic updates as they allow unauthenticated DNS registrations.</div>"

#--- Conditional Forwarders
Add-Content $report "      <p class='subsection-title'>Conditional Forwarders</p>"
Add-Content $report "      <div class='table-wrap'>"
Add-Content $report "        <table>"
Add-Content $report "          <thead><tr>"
Add-Content $report "            <th>Domain Controller</th>"
Add-Content $report "            <th>Target Domain</th>"
Add-Content $report "            <th>Master Servers</th>"
Add-Content $report "            <th>AD Integrated</th>"
Add-Content $report "            <th>Replication</th>"
Add-Content $report "          </tr></thead>"
Add-Content $report "          <tbody>"

$CondFwdCount = 0
foreach ($DC in $Global:DCs)
    {
        Try
            {
                $DCD = Import-Clixml -Path ('C:\Temp\Canopy\Discovery\Inv_'+$DC+'.xml')
                $CondZones = $DCD.DNSZones | Where-Object { $_.ZoneType -eq 'Forwarder' }
                foreach ($cz in $CondZones)
                    {
                        $CondFwdCount++
                        # Master servers come from Get-DnsServerZone MasterServers (not in our PSCustomObject above)
                        # We surface what we have: ZoneName, IsDsIntegrated, ReplicationScope
                        Add-Content $report "          <tr>"
                        Add-Content $report "            <td>$DC</td>"
                        Add-Content $report "            <td style='font-family:var(--font-mono)'>$($cz.ZoneName)</td>"
                        Add-Content $report "            <td>&mdash;</td>"
                        if ($cz.IsDsIntegrated) {
                            Add-Content $report "            <td bgcolor=$TableSuccessColor>Yes</td>"
                        } else {
                            Add-Content $report "            <td bgcolor=$TableMeadiumColor>No</td>"
                        }
                        Add-Content $report "            <td>$($cz.ReplicationScope)</td>"
                        Add-Content $report "          </tr>"
                    }
            }
        Catch { }
    }

if ($CondFwdCount -eq 0) {
    Add-Content $report "          <tr><td colspan='5' style='text-align:center'>No conditional forwarders found.</td></tr>"
}

Add-Content $report "          </tbody></table>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='note-box'>Conditional forwarders are used for name resolution across trusts and split-brain DNS. Ensure they are AD-integrated so they replicate to all DCs automatically.</div>"

Add-Content $report "      <div class='section-footer'><a href='#top' class='back-button'>Back to top</a></div>"
Add-Content $report "    </div>"

Add-Content $report "    <div id='Metadata' class='tabcontent'>"
Add-Content $report "      <div class='section-header'>"
Add-Content $report "        <h2>Report Metadata</h2>"
Add-Content $report "        <p>Details about the script version, runtime environment, and execution context for this report.</p>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='meta-properties'>"
Add-Content $report "        <div class='meta-property-row'>"
Add-Content $report "          <div class='meta-prop-label'><svg width='14' height='14' viewBox='0 0 16 16' fill='currentColor'><path d='M4 1h8a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V2a1 1 0 0 1 1-1zm0 1v12h8V2H4zm1 2h6v1H5V4zm0 2h6v1H5V6zm0 2h4v1H5V8z'/></svg>Script Version</div>"
Add-Content $report "          <div class='meta-prop-value'>$Ver</div>"
Add-Content $report "        </div>"
Add-Content $report "        <div class='meta-property-row'>"
Add-Content $report "          <div class='meta-prop-label'><svg width='14' height='14' viewBox='0 0 16 16' fill='currentColor'><path d='M6 0l1.5 3H11a1 1 0 0 1 1 1v9a1 1 0 0 1-1 1H2a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h2.5L6 0zm0 1.7L4.9 4H2v9h9V4H8.1L7 1.7H6zM3.5 7h.7l.8 2 .8-2h.7v3h-.6V8.3l-.7 1.7h-.4l-.7-1.7V10H3.5V7zm4.1 0h1.3c.7 0 1.1.4 1.1 1s-.4 1-1.1 1H8.2V10h-.6V7zm.6.5v1h.6c.4 0 .6-.2.6-.5s-.2-.5-.6-.5h-.6z'/></svg>Runtime Environment</div>"
Add-Content $report "          <div class='meta-prop-value'>$MetaPSVersion</div>"
Add-Content $report "        </div>"
Add-Content $report "        <div class='meta-property-row'>"
Add-Content $report "          <div class='meta-prop-label'><svg width='14' height='14' viewBox='0 0 16 16' fill='currentColor'><path d='M8 0a8 8 0 1 1 0 16A8 8 0 0 1 8 0zm0 1a7 7 0 1 0 0 14A7 7 0 0 0 8 1zm.5 3v4.3l3 1.7-.5.9-3.5-2V4h1z'/></svg>Report Generated On</div>"
Add-Content $report "          <div class='meta-prop-value'>$(($Global:MetaStartTime).ToString('dd MMM yyyy  HH:mm:ss'))</div>"
Add-Content $report "        </div>"
Add-Content $report "        <div class='meta-property-row'>"
Add-Content $report "          <div class='meta-prop-label'><svg width='14' height='14' viewBox='0 0 16 16' fill='currentColor'><path d='M8 1a7 7 0 1 1 0 14A7 7 0 0 1 8 1zm0 1a6 6 0 1 0 0 12A6 6 0 0 0 8 2zm0 2a.5.5 0 0 1 .5.5v4a.5.5 0 0 1-.146.354l-2 2a.5.5 0 0 1-.708-.708L7.5 8.293V4.5A.5.5 0 0 1 8 4z'/></svg>Total Execution Time</div>"
Add-Content $report "          <div id='meta-exec-seconds' class='meta-prop-value'>Calculating...</div>"
Add-Content $report "        </div>"
Add-Content $report "        <div class='meta-property-row'>"
Add-Content $report "          <div class='meta-prop-label'><svg width='14' height='14' viewBox='0 0 16 16' fill='currentColor'><path d='M11 2a3 3 0 0 1 3 3v6a3 3 0 0 1-3 3H5a3 3 0 0 1-3-3V5a3 3 0 0 1 3-3h6zm0 1H5a2 2 0 0 0-2 2v6a2 2 0 0 0 2 2h6a2 2 0 0 0 2-2V5a2 2 0 0 0-2-2zm-1 2v1H6V5h4zm1 2v1H5V7h6zm0 2v1H5V9h6z'/></svg>Executed On (FQDN)</div>"
Add-Content $report "          <div class='meta-prop-value'>$MetaDevice</div>"
Add-Content $report "        </div>"
Add-Content $report "        <div class='meta-property-row'>"
Add-Content $report "          <div class='meta-prop-label'><svg width='14' height='14' viewBox='0 0 16 16' fill='currentColor'><path d='M8 8a3 3 0 1 0 0-6 3 3 0 0 0 0 6zm0 1c-2.7 0-5 1.3-5 3v1h10v-1c0-1.7-2.3-3-5-3z'/></svg>Executed By (User Account)</div>"
Add-Content $report "          <div class='meta-prop-value'>$MetaUser</div>"
Add-Content $report "        </div>"
Add-Content $report "        <div class='meta-property-row'>"
Add-Content $report "          <div class='meta-prop-label'><svg width='14' height='14' viewBox='0 0 16 16' fill='currentColor'><path d='M13 2H3a1 1 0 0 0-1 1v10a1 1 0 0 0 1 1h10a1 1 0 0 0 1-1V3a1 1 0 0 0-1-1zm0 11H3V3h10v10zM5 7h6v1H5V7zm0 2h4v1H5V9zM5 5h6v1H5V5z'/></svg>Report File Size</div>"
Add-Content $report "          <div id='meta-file-size' class='meta-prop-value'>Calculating...</div>"
Add-Content $report "        </div>"
Add-Content $report "      </div>"
Add-Content $report "      <div class='section-footer'><a href='#top' class='back-button'>Back to top</a></div>"
Add-Content $report "    </div>"

Add-Content $report "  </main>"

#---------------------------------------------------------------------------------------------------[Report Footer]--------------------------------------------------------

Add-Content $report "  <footer class='report-footer' style='display: flex; justify-content: center; align-items: center; flex-wrap: wrap; gap: 8px;'>"
Add-Content $report "     <span style='color: #888;'>Generated by Canopy</span> <span style='color: #888;'>&bull;</span> Authors:"
Add-Content $report "    <span class='social-links'>"
Add-Content $report "      <a href='#' class='b64-link'"
Add-Content $report "           data-url='aHR0cHM6Ly93d3cubGlua2VkaW4uY29tL2luL2F0aGFydmFkYWx2aTE1Lw=='"
Add-Content $report "           data-name='QXRoYXJ2YSBEYWx2aQ=='"
Add-Content $report "           target='_blank' style='text-decoration: none;'></a>"
Add-Content $report "      <span style='margin: 0 8px; color: #ccc;'>|</span>"
Add-Content $report "      <a href='#' class='b64-link'"
Add-Content $report "           data-url='aHR0cHM6Ly93d3cubGlua2VkaW4uY29tL2luL3NhaXJhai1taGF0cmUv'"
Add-Content $report "           data-name='U2FpcmFqIE1oYXRyZQ=='"
Add-Content $report "           target='_blank' style='text-decoration: none;'></a>"
Add-Content $report "    </span>"
Add-Content $report "    <span id='footer-time'></span>"
Add-Content $report "  </footer>"

#---------------------------------------------------------------------------------------------------[JavaScript]--------------------------------------------------------

Add-Content $report "  <script>"
Add-Content $report "        document.querySelectorAll('.b64-link').forEach(link => {"            
Add-Content $report "            const decodedUrl = atob(link.getAttribute('data-url'));"
Add-Content $report "            const decodedName = atob(link.getAttribute('data-name'));"           
Add-Content $report "            link.setAttribute('href', decodedUrl);"
Add-Content $report "            link.textContent = decodedName;"
Add-Content $report "        });"

Add-Content $report "    function openTab(pageName, btn) {"
Add-Content $report "      var tabs = document.getElementsByClassName('tabcontent');"
Add-Content $report "      for (var i = 0; i < tabs.length; i++) { tabs[i].classList.remove('active-tab'); tabs[i].style.display = 'none'; }"
Add-Content $report "      var btns = document.getElementsByClassName('tablink');"
Add-Content $report "      for (var i = 0; i < btns.length; i++) { btns[i].classList.remove('active'); }"
Add-Content $report "      document.getElementById(pageName).classList.add('active-tab');"
Add-Content $report "      document.getElementById(pageName).style.display = 'block';"
Add-Content $report "      if (btn) btn.classList.add('active');"
Add-Content $report "    }"
Add-Content $report "    document.getElementById('OpenFirst').click();"
Add-Content $report "    var now = new Date();"
Add-Content $report "    var opts = { year:'numeric', month:'long', day:'numeric', hour:'2-digit', minute:'2-digit' };"
Add-Content $report "    var dateStr = now.toLocaleDateString('en-GB', opts);"
Add-Content $report "    var genDateEl = document.getElementById('gen-date');"
Add-Content $report "    if (genDateEl) { genDateEl.textContent = dateStr; }"
Add-Content $report "    document.getElementById('footer-time').textContent = ' \u00b7 ' + dateStr;"
Add-Content $report "    function toggleTheme() {"
Add-Content $report "      var isDark = document.getElementById('themeToggle').checked;"
Add-Content $report "      document.documentElement.setAttribute('data-theme', isDark ? 'dark' : 'light');"
Add-Content $report "      document.getElementById('theme-label').textContent = isDark ? 'Light Mode' : 'Dark Mode';"
Add-Content $report "      try { localStorage.setItem('canopy-theme', isDark ? 'dark' : 'light'); } catch(e) {}"
Add-Content $report "    }"
Add-Content $report "    (function() {"
Add-Content $report "      try {"
Add-Content $report "        var saved = localStorage.getItem('canopy-theme');"
Add-Content $report "        if (saved === 'dark') {"
Add-Content $report "          document.getElementById('themeToggle').checked = true;"
Add-Content $report "          document.documentElement.setAttribute('data-theme', 'dark');"
Add-Content $report "          document.getElementById('theme-label').textContent = 'Light Mode';"
Add-Content $report "        }"
Add-Content $report "      } catch(e) {}"
Add-Content $report "    })();"

Add-Content $report "    (function() {"
Add-Content $report "      document.querySelectorAll('.note-box, .warn-box, .err-box').forEach(function(box) {"
Add-Content $report "        var wrapper = document.createElement('span');"
Add-Content $report "        while (box.firstChild) { wrapper.appendChild(box.firstChild); }"
Add-Content $report "        box.appendChild(wrapper);"
Add-Content $report "      });"
Add-Content $report "    })();"

Add-Content $report "    (function() {"
Add-Content $report "      var ICON_CHEVRON = '<svg viewBox=`"0 0 24 24`" fill=`"none`" stroke=`"currentColor`" stroke-width=`"2.5`" stroke-linecap=`"round`" stroke-linejoin=`"round`"><polyline points=`"6 9 12 15 18 9`"></polyline></svg>';"
Add-Content $report "      var ICON_COPY = '<svg viewBox=`"0 0 24 24`" fill=`"none`" stroke=`"currentColor`" stroke-width=`"2`" stroke-linecap=`"round`" stroke-linejoin=`"round`"><rect x=`"9`" y=`"9`" width=`"12`" height=`"12`" rx=`"2`"></rect><path d=`"M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1`"></path></svg>';"
Add-Content $report "      var ICON_CHECK = '<svg viewBox=`"0 0 24 24`" fill=`"none`" stroke=`"currentColor`" stroke-width=`"2.5`" stroke-linecap=`"round`" stroke-linejoin=`"round`"><polyline points=`"20 6 9 17 4 12`"></polyline></svg>';"
Add-Content $report "      var ICON_FAIL = '<svg viewBox=`"0 0 24 24`" fill=`"none`" stroke=`"currentColor`" stroke-width=`"2.5`" stroke-linecap=`"round`" stroke-linejoin=`"round`"><line x1=`"18`" y1=`"6`" x2=`"6`" y2=`"18`"></line><line x1=`"6`" y1=`"6`" x2=`"18`" y2=`"18`"></line></svg>';"
Add-Content $report ""
Add-Content $report "      function tableTitleFor(wrap, idx) {"
Add-Content $report "        var el = wrap.previousElementSibling, hops = 0;"
Add-Content $report "        while (el && hops < 3) {"
Add-Content $report "          if (el.classList && (el.classList.contains('subsection-title') || el.classList.contains('dc-label') || el.tagName === 'H2' || el.tagName === 'H3')) {"
Add-Content $report "            return (el.textContent || '').replace(/\s+/g,' ').trim();"
Add-Content $report "          }"
Add-Content $report "          hops++; el = el.previousElementSibling;"
Add-Content $report "        }"
Add-Content $report "        return 'Table ' + (idx + 1);"
Add-Content $report "      }"
Add-Content $report ""
Add-Content $report "      function tableToTSV(table) {"
Add-Content $report "        var rows = table.querySelectorAll('tr'), lines = [];"
Add-Content $report "        rows.forEach(function(row) {"
Add-Content $report "          var cells = row.querySelectorAll('th,td'), vals = [];"
Add-Content $report "          cells.forEach(function(cell) {"
Add-Content $report "            vals.push((cell.textContent || '').replace(/\s+/g,' ').trim().replace(/\t/g,' '));"
Add-Content $report "          });"
Add-Content $report "          lines.push(vals.join('\t'));"
Add-Content $report "        });"
Add-Content $report "        return lines.join('\n');"
Add-Content $report "      }"
Add-Content $report ""
Add-Content $report "      function flashCopyBtn(btn, ok) {"
Add-Content $report "        var original = btn.innerHTML;"
Add-Content $report "        btn.innerHTML = (ok ? ICON_CHECK : ICON_FAIL) + '<span>' + (ok ? 'Copied' : 'Failed') + '</span>';"
Add-Content $report "        btn.classList.add(ok ? 'tt-copied' : 'tt-copy-failed');"
Add-Content $report "        setTimeout(function() {"
Add-Content $report "          btn.innerHTML = original;"
Add-Content $report "          btn.classList.remove('tt-copied', 'tt-copy-failed');"
Add-Content $report "        }, 1700);"
Add-Content $report "      }"
Add-Content $report ""
Add-Content $report "      function legacyCopyHtml(html, tsv, btn) {"
Add-Content $report "        try {"
Add-Content $report "          var box = document.createElement('div');"
Add-Content $report "          box.setAttribute('contenteditable', 'true');"
Add-Content $report "          box.style.position = 'fixed'; box.style.top = '0'; box.style.left = '0';"
Add-Content $report "          box.style.opacity = '0'; box.style.pointerEvents = 'none'; box.style.zIndex = '-1';"
Add-Content $report "          box.innerHTML = html;"
Add-Content $report "          document.body.appendChild(box);"
Add-Content $report "          var range = document.createRange();"
Add-Content $report "          range.selectNodeContents(box);"
Add-Content $report "          var sel = window.getSelection();"
Add-Content $report "          sel.removeAllRanges(); sel.addRange(range);"
Add-Content $report "          var ok = document.execCommand('copy');"
Add-Content $report "          sel.removeAllRanges();"
Add-Content $report "          document.body.removeChild(box);"
Add-Content $report "          if (ok) { flashCopyBtn(btn, true); return; }"
Add-Content $report "          throw new Error('execCommand failed');"
Add-Content $report "        } catch (e) {"
Add-Content $report "          if (navigator.clipboard && navigator.clipboard.writeText) {"
Add-Content $report "            navigator.clipboard.writeText(tsv).then(function() { flashCopyBtn(btn, true); }).catch(function() { flashCopyBtn(btn, false); });"
Add-Content $report "          } else { flashCopyBtn(btn, false); }"
Add-Content $report "        }"
Add-Content $report "      }"
Add-Content $report ""
Add-Content $report "      function copyTable(table, btn) {"
Add-Content $report "        var html = '<table>' + table.innerHTML + '</table>';"
Add-Content $report "        var tsv = tableToTSV(table);"
Add-Content $report "        if (navigator.clipboard && window.ClipboardItem) {"
Add-Content $report "          try {"
Add-Content $report "            var item = new ClipboardItem({"
Add-Content $report "              'text/html': new Blob([html], { type: 'text/html' }),"
Add-Content $report "              'text/plain': new Blob([tsv], { type: 'text/plain' })"
Add-Content $report "            });"
Add-Content $report "            navigator.clipboard.write([item]).then(function() { flashCopyBtn(btn, true); }).catch(function() { legacyCopyHtml(html, tsv, btn); });"
Add-Content $report "            return;"
Add-Content $report "          } catch (e) { legacyCopyHtml(html, tsv, btn); return; }"
Add-Content $report "        }"
Add-Content $report "        legacyCopyHtml(html, tsv, btn);"
Add-Content $report "      }"
Add-Content $report ""
Add-Content $report "      function setCollapsed(wrap, toolbar, toggleBtn, collapsed) {"
Add-Content $report "        wrap.classList.toggle('tt-hidden', collapsed);"
Add-Content $report "        toolbar.classList.toggle('tt-collapsed', collapsed);"
Add-Content $report "        toggleBtn.classList.toggle('tt-is-collapsed', collapsed);"
Add-Content $report "        toggleBtn.setAttribute('aria-expanded', collapsed ? 'false' : 'true');"
Add-Content $report "        toggleBtn.title = collapsed ? 'Expand table' : 'Collapse table';"
Add-Content $report "      }"
Add-Content $report ""
Add-Content $report "      document.querySelectorAll('.table-wrap').forEach(function(wrap, idx) {"
Add-Content $report "        var table = wrap.querySelector('table');"
Add-Content $report "        if (!table) { return; }"
Add-Content $report "        var tableId = 'canopyTbl' + idx;"
Add-Content $report "        table.id = tableId;"
Add-Content $report ""
Add-Content $report "        var rowCount = table.querySelectorAll('tbody tr').length;"
Add-Content $report "        var title = tableTitleFor(wrap, idx);"
Add-Content $report ""
Add-Content $report "        var toolbar = document.createElement('div');"
Add-Content $report "        toolbar.className = 'table-toolbar';"
Add-Content $report "        if (wrap.style.maxWidth) { toolbar.style.maxWidth = wrap.style.maxWidth; }"
Add-Content $report ""
Add-Content $report "        var left = document.createElement('div');"
Add-Content $report "        left.className = 'tt-left';"
Add-Content $report ""
Add-Content $report "        var toggleBtn = document.createElement('button');"
Add-Content $report "        toggleBtn.type = 'button';"
Add-Content $report "        toggleBtn.className = 'tt-toggle-btn';"
Add-Content $report "        toggleBtn.innerHTML = ICON_CHEVRON;"
Add-Content $report "        toggleBtn.setAttribute('aria-label', 'Toggle table');"
Add-Content $report ""
Add-Content $report "        var titleSpan = document.createElement('span');"
Add-Content $report "        titleSpan.className = 'tt-title';"
Add-Content $report "        titleSpan.textContent = title;"
Add-Content $report ""
Add-Content $report "        var countSpan = document.createElement('span');"
Add-Content $report "        countSpan.className = 'tt-rowcount';"
Add-Content $report "        countSpan.textContent = rowCount + (rowCount === 1 ? ' row' : ' rows');"
Add-Content $report ""
Add-Content $report "        left.appendChild(toggleBtn); left.appendChild(titleSpan); left.appendChild(countSpan);"
Add-Content $report ""
Add-Content $report "        var right = document.createElement('div');"
Add-Content $report "        right.className = 'tt-right';"
Add-Content $report ""
Add-Content $report "        var copyBtn = document.createElement('button');"
Add-Content $report "        copyBtn.type = 'button';"
Add-Content $report "        copyBtn.className = 'tt-copy-btn';"
Add-Content $report "        copyBtn.innerHTML = ICON_COPY + '<span>Copy</span>';"
Add-Content $report "        copyBtn.title = 'Copy table to clipboard';"
Add-Content $report "        copyBtn.addEventListener('click', function() { copyTable(table, copyBtn); });"
Add-Content $report ""
Add-Content $report "        right.appendChild(copyBtn);"
Add-Content $report "        toolbar.appendChild(left); toolbar.appendChild(right);"
Add-Content $report "        wrap.parentNode.insertBefore(toolbar, wrap);"
Add-Content $report ""
Add-Content $report "        toggleBtn.addEventListener('click', function() {"
Add-Content $report "          setCollapsed(wrap, toolbar, toggleBtn, !wrap.classList.contains('tt-hidden'));"
Add-Content $report "        });"
Add-Content $report "        toolbar.querySelector('.tt-left').addEventListener('click', function(e) {"
Add-Content $report "          if (e.target === toggleBtn || toggleBtn.contains(e.target)) { return; }"
Add-Content $report "          toggleBtn.click();"
Add-Content $report "        });"
Add-Content $report ""
Add-Content $report "        setCollapsed(wrap, toolbar, toggleBtn, rowCount > 10);"
Add-Content $report "      });"
Add-Content $report "    })();"

Add-Content $report "  </script>"
Add-Content $report "</body>"
Add-Content $report "</html>"

}



#---------------------------------------[End of Functions]---------------------------------------------------




#------------------------------------------[Functions]-------------------------------------------------------



if($Global:Option -eq 1 -or $Global:Option -eq 2 -or $Global:Option -eq 3 -or $Global:Option -eq 4)
    {
        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Forest Pre Inventory")
        $Global:Forest = [system.directoryservices.activedirectory.Forest]::GetCurrentForest()
        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Domains Pre Inventory")
        $Global:Domains = $Global:Forest.domains
        $Global:DomainNames = $Global:Domains.name
        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Domain Controllers Pre Inventory")
        $Global:DCs = $Global:Forest.domains | ForEach-Object {$_.DomainControllers}

        Discovery

        $Global:DCs = $Global:DCs.Name

        Start-Sleep 10
        Report
    }
elseif($Global:Option -eq 5)
    {
        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Forest Pre Inventory")
        $Global:Forest = [system.directoryservices.activedirectory.Forest]::GetCurrentForest()
        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Domains Pre Inventory")
        $Global:Domains = $Global:Forest.domains
        $Global:DomainNames = $Global:Domains.name
        Add-Content $CanopyLog ((get-date -Format 'MM-dd-yyyy  HH:mm:ss')+" - Info - Starting Domain Controllers Pre Inventory")
        $Global:DCs = $Global:Forest.domains | ForEach-Object {$_.DomainControllers}

        Discovery

        Compress-Archive -Path 'C:\Temp\Canopy\Discovery' -DestinationPath 'C:\Temp\Canopy\Canopy.zip'

    }
elseif($Global:Option -eq 6)
    {
        $Fore = Import-Clixml -Path C:\Temp\Canopy\Discovery\Forest.xml
        $Global:Forest = $Fore.ForestName
        $Global:DomainNames = $Fore.Domains        
        $DomainControllers = Get-ChildItem -Path 'C:\Temp\Canopy\Discovery\' -Recurse
        $DomainControllers = $DomainControllers | Where-Object {$_.Name -like 'inv_*'}
        $Global:DCs = @()
        foreach($DC in $DomainControllers)
            {
                $Global:DCs += $DC.Name.replace('Inv_','').replace('.xml','')
            }
        Report
    }



#----------------------------------------------------------------[Adding Timing]--------------------------------------------------------

}
$Measure = $Runtime.Totalminutes.ToString('#######.##')
$MeasureSeconds = [math]::Round($Runtime.TotalSeconds, 2)

# Only patch and open the report when it was actually generated (not for option 5 - collect only)
if($Global:Option -ne 5)
    {
        $index = Get-Content $report
        for ($i = 0; $i -lt $index.Count; $i++) {
            if ($index[$i] -match "<div id='exec-time'></div>") {
                $index[$i] = "    <div id='exec-time'><span>&#9201; Execution: <strong>$Measure minutes</strong></span></div>"
                break
            }
        }
        $index | out-file $report

        # Patch Metadata tab: total execution seconds and report file size
        $FileSizeBytes = (Get-Item $report).Length
        $FileSizeStr   = if ($FileSizeBytes -ge 1MB) { "{0:N2} MB" -f ($FileSizeBytes / 1MB) } else { "{0:N2} KB" -f ($FileSizeBytes / 1KB) }

        $indexFinal = Get-Content $report
        for ($i = 0; $i -lt $indexFinal.Count; $i++) {
            if ($indexFinal[$i] -match "id='meta-exec-seconds'") { $indexFinal[$i] = $indexFinal[$i] -replace '>Calculating\.\.\.<', ">$MeasureSeconds seconds<" }
            if ($indexFinal[$i] -match "id='meta-file-size'")    { $indexFinal[$i] = $indexFinal[$i] -replace '>Calculating\.\.\.<', ">$FileSizeStr<" }
        }
        $indexFinal | out-file $report

        Write-Host ('Report Complete. Report saved at: ') -NoNewline
        Write-Host $report -ForegroundColor Green -BackgroundColor Red
        Start-Sleep 5
        Invoke-Item $report
    }
else
    {
        Write-Host 'Inventory Complete. Collected files at: ' -NoNewline
        Write-Host 'C:\Temp\Canopy\Canopy.zip' -BackgroundColor Red
    }
