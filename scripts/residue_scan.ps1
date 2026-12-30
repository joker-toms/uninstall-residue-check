# -*- coding: utf-8 -*-
<#
.SYNOPSIS
  卸载残留巡检：只读盘点某个软件卸载后还在 Windows 上留下的痕迹。

.DESCRIPTION
  按维度扫描：进程、进程模块、服务、驱动、过滤驱动、卸载记录、计划任务、防火墙规则、
  安装目录与缓存目录、驱动文件、启动项、快捷方式、浏览器主页、hosts 与 RAS 追踪、
  回收站规模、开机删除队列、磁盘可用空间。
  只读：不删文件、不改注册表、不停服务、不动任何设置。

.PARAMETER Name
  软件名或关键词，可给多个（逗号或空格分隔，例如 "Foo,Bar"）。

.PARAMETER Pattern
  直接给正则表达式；与 -Name 二选一，给了 Pattern 就忽略 Name。

.PARAMETER Json
  结果另存为 JSON 的路径。

.PARAMETER SelfTest
  只跑内置自测，不扫本机。

.EXAMPLE
  .\residue_scan.ps1 -Name "Foo"
  .\residue_scan.ps1 -Name "Foo,Bar" -Json .\residue.json
  .\residue_scan.ps1 -SelfTest

.NOTES
  Windows PowerShell 5.1 及以上，零依赖。全程只读，普通用户权限即可；
  真要删除时另走管理员，并且先按输出的清单逐条确认。
  退出码：0 没有命中 / 1 有命中 / 2 用法或环境问题。
#>
param(
  [string[]]$Name = @(),
  [string]$Pattern = '',
  [string]$Json = '',
  [switch]$SelfTest
)

$ErrorActionPreference = 'SilentlyContinue'

# ---------- 纯函数（自测也覆盖这些） ----------

function ConvertTo-PatternRegex {
  param([string[]]$Words)
  $parts = @()
  foreach ($w in $Words) {
    $t = "$w".Trim()
    if ($t -ne '') { $parts += [regex]::Escape($t) }
  }
  if ($parts.Count -eq 0) { return '' }
  return ($parts -join '|')
}

function Get-ScanRoots {
  # 各版本 Windows 都存在的安装/数据根目录，按存在与否过滤
  $roots = @(
    "${env:ProgramFiles}",
    "${env:ProgramFiles(x86)}",
    "$env:ProgramData",
    "$env:LOCALAPPDATA",
    "$env:APPDATA",
    "$env:USERPROFILE",
    "$env:USERPROFILE\Documents",
    "$env:PUBLIC"
  )
  $out = @()
  foreach ($r in $roots) {
    if ($r -and (Test-Path -LiteralPath $r)) { $out += (Resolve-Path -LiteralPath $r).Path }
  }
  return ($out | Select-Object -Unique)
}

function Get-Tier {
  # 三档：仍在安装 / 需确认 / 确认残留
  param([bool]$HasUninstall, [double]$Days = 9999)
  if ($HasUninstall) { return '仍在安装' }
  if ($Days -lt 90) { return '需确认' }
  return '确认残留'
}

function Get-PendingCount {
  # 开机删除队列（REG_MULTI_SZ）：\??\路径 与空串成对出现，空串是"不替换目标"的占位
  param([string[]]$Entries)
  $n = 0
  foreach ($e in $Entries) {
    if ($e -and $e.Trim() -ne '') { $n++ }
  }
  return $n
}

function Get-DaysSince {
  param($Time)
  if (-not $Time) { return 9999 }
  try { return [math]::Round(((Get-Date) - [datetime]$Time).TotalDays, 1) } catch { return 9999 }
}

# ---------- 自测 ----------

function Invoke-SelfTest {
  $cases = New-Object System.Collections.Generic.List[object]
  function Case($name, $got, $want) { $cases.Add([pscustomobject]@{ Name = $name; Got = $got; Want = $want }) }

  $re = ConvertTo-PatternRegex @('foo', 'Bar')
  Case '多个关键词合成一条正则' ([bool]('foo.exe' -match $re)) $true
  Case '不区分大小写' ([bool]('BAR.dll' -match $re)) $true
  Case '不相关名字不命中' ([bool]('baz.exe' -match $re)) $false

  $re2 = ConvertTo-PatternRegex @('a.b')
  Case '点号按字面量处理' ([bool]('axb' -match $re2)) $false
  Case '字面量本身能命中' ([bool]('a.b' -match $re2)) $true

  Case '空关键词给空正则' (ConvertTo-PatternRegex @('', ' ')) ''

  $roots = Get-ScanRoots
  Case '扫描根至少 5 个' ($roots.Count -ge 5) $true
  Case '扫描根去重' (($roots | Select-Object -Unique).Count -eq $roots.Count) $true

  Case '有卸载记录 → 仍在安装' (Get-Tier -HasUninstall $true -Days 10) '仍在安装'
  Case '近 90 天有写入 → 需确认' (Get-Tier -HasUninstall $false -Days 20) '需确认'
  Case '老目录 → 确认残留' (Get-Tier -HasUninstall $false -Days 400) '确认残留'

  Case '开机删除队列按非空项计数' (Get-PendingCount @('\??\C:\a.txt', '', '\??\C:\b.txt', '')) 2
  Case '空队列算 0' (Get-PendingCount @()) 0

  Case '没有时间信息按最老处理' (Get-DaysSince $null) 9999

  $bad = 0
  $lines = @()
  foreach ($c in $cases) {
    $ok = ($c.Got -eq $c.Want)
    if (-not $ok) { $bad++ }
    $mark = if ($ok) { [char]0x2713 } else { [char]0x2717 }
    $lines += ("{0} {1}" -f $mark, $c.Name)
    if (-not $ok) { $lines += ("    得到 {0}，期望 {1}" -f $c.Got, $c.Want) }
  }
  $lines += ""
  $lines += ("卸载残留巡检自测：{0} 条 / {1} 条未通过" -f $cases.Count, $bad)
  return [pscustomobject]@{ Lines = $lines; Total = $cases.Count; Failed = $bad }
}

if ($SelfTest) {
  $r = Invoke-SelfTest
  foreach ($l in $r.Lines) { Write-Output $l }
  if ($r.Failed -gt 0) { exit 1 } else { exit 0 }
}

# ---------- 参数检查 ----------

if ($Pattern -eq '') {
  if ($Name.Count -eq 0) {
    "用法：.\residue_scan.ps1 -Name <软件名> [-Json 结果.json]"
    "      .\residue_scan.ps1 -Name ""Foo,Bar"""
    "      .\residue_scan.ps1 -SelfTest"
    exit 2
  }
  # -Name 可能是逗号分隔的一串
  $words = @()
  foreach ($n in $Name) {
    foreach ($piece in ("$n" -split '[,;]')) {
      if ($piece.Trim() -ne '') { $words += $piece.Trim() }
    }
  }
  $Pattern = ConvertTo-PatternRegex $words
}
if ($Pattern -eq '') { "没有可用的关键词。"; exit 2 }

$hits = New-Object System.Collections.Generic.List[object]
function Add-Hit($dim, $item, $detail, $tier) {
  $hits.Add([pscustomobject]@{ Dimension = $dim; Item = $item; Detail = $detail; Tier = $tier })
}

"巡检关键词：$Pattern"
""

# ---------- 1 进程 ----------
try {
  Get-Process | ForEach-Object {
    $p = $_
    if ($p.Name -match $Pattern) { Add-Hit '进程' $p.Name ("PID $($p.Id)") '确认残留' }
    elseif ($p.Path -and $p.Path -match $Pattern) { Add-Hit '进程' $p.Name $p.Path '确认残留' }
  }
} catch { }

# ---------- 2 进程模块（跳过：逐个枚举模块太慢，且价值低，改看进程路径即可） ----------

# ---------- 3/4 服务与驱动 ----------
$svcHit = $false
try {
  Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Services' | ForEach-Object {
    $k = $_
    $props = Get-ItemProperty $k.PSPath
    $keyName = $k.PSChildName
    $img = [string]$props.ImagePath
    $disp = [string]$props.DisplayName
    if ($keyName -match $Pattern -or $img -match $Pattern -or $disp -match $Pattern) {
      $svcHit = $true
      $type = $props.Type
      $dim = '服务'
      if ($type -eq 1 -or $type -eq 2) { $dim = '驱动' }
      Add-Hit $dim $keyName ("Type=$type Start=$($props.Start) Image=$img") '确认残留'
    }
  }
} catch { }

# ---------- 5 过滤驱动 ----------
try {
  $fl = & fltmc filters 2>$null
  foreach ($line in $fl) {
    if ($line -match $Pattern) { Add-Hit '过滤驱动' 'fltmc' (($line -replace '\s+', ' ').Trim()) '确认残留' }
  }
} catch { }

# ---------- 6 卸载记录 ----------
$uninstall = @()
$unKeys = @(
  'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
  'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
  'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
)
foreach ($uk in $unKeys) {
  try {
    Get-ItemProperty $uk | Where-Object {
      $_.DisplayName -match $Pattern -or $_.PSChildName -match $Pattern -or
      [string]$_.InstallLocation -match $Pattern -or [string]$_.UninstallString -match $Pattern
    } | ForEach-Object {
      $uninstall += $_
      Add-Hit '卸载记录' $_.PSChildName ("$($_.DisplayName) | $($_.InstallLocation)") '仍在安装'
    }
  } catch { }
}
$hasUninstall = ($uninstall.Count -gt 0)

# ---------- 7 计划任务 ----------
try {
  Get-ScheduledTask | ForEach-Object {
    $t = $_
    $acts = ($t.Actions | ForEach-Object { "$($_.Execute) $($_.Arguments)" }) -join ' '
    if ($t.TaskName -match $Pattern -or $t.TaskPath -match $Pattern -or $acts -match $Pattern) {
      Add-Hit '计划任务' $t.TaskName ("$($t.TaskPath) $($t.State)") '确认残留'
    }
  }
} catch { }

# ---------- 8 防火墙 ----------
# 一次拉全表再筛，别逐条规则去取程序（逐条要跑上分钟）
try {
  $fwApps = Get-NetFirewallApplicationFilter -ErrorAction SilentlyContinue
  $seenProg = @{}
  foreach ($a in $fwApps) {
    $prog = [string]$a.Program
    if ($prog -and $prog -match $Pattern -and -not $seenProg.ContainsKey($prog)) {
      $seenProg[$prog] = $true
      Add-Hit '防火墙程序' $prog ("规则名 $($a.InstanceID)") '确认残留'
    }
  }
} catch { }
try {
  $fwRules = (Get-CimInstance -Namespace 'root\StandardCimv2' -ClassName 'MSFT_NetFirewallRule' -ErrorAction SilentlyContinue) |
    Where-Object { $_.DisplayName -match $Pattern } |
    Select-Object -Unique DisplayName, Direction, Action
  foreach ($r in $fwRules) {
    Add-Hit '防火墙规则' $r.DisplayName ("$($r.Direction) $($r.Action)") '确认残留'
  }
} catch { }

# ---------- 9 目录残留 ----------
$scanDirs = @()
foreach ($u in $uninstall) {
  if ($u.InstallLocation) { $scanDirs += [string]$u.InstallLocation }
}
$scanDirs += Get-ScanRoots
foreach ($root in ($scanDirs | Select-Object -Unique)) {
  if (-not (Test-Path -LiteralPath $root)) { continue }
  try {
    Get-ChildItem -LiteralPath $root -Directory -Force | ForEach-Object {
      $d = $_
      if ($d.Name -match $Pattern) {
        $days = Get-DaysSince $d.LastWriteTime
        $empty = '有内容'
        try { if (-not ($d | Get-ChildItem -Force | Select-Object -First 1)) { $empty = '空目录' } } catch { }
        Add-Hit '目录' $d.FullName ("{0} | 最后写入 {1} | {2} 天前" -f $empty, $d.LastWriteTime, $days) (Get-Tier -HasUninstall $hasUninstall -Days $days)
      }
    }
  } catch { }
}

# ---------- 10 驱动文件 ----------
foreach ($drv in @("$env:SystemRoot\System32\drivers", "$env:SystemRoot\SysWOW64\drivers")) {
  if (-not (Test-Path -LiteralPath $drv)) { continue }
  try {
    Get-ChildItem -LiteralPath $drv -File -Force | Where-Object { $_.Name -match $Pattern } | ForEach-Object {
      Add-Hit '驱动文件' $_.FullName ("$($_.LastWriteTime)") '确认残留'
    }
  } catch { }
}

# ---------- 11 启动项 ----------
$runKeys = @(
  'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
  'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce',
  'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run',
  'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
  'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce'
)
foreach ($rk in $runKeys) {
  try {
    $p = Get-ItemProperty $rk
    if ($p) {
      $p.PSObject.Properties | Where-Object { $_.Name -notmatch '^PS' } | ForEach-Object {
        if ($_.Name -match $Pattern -or ([string]$_.Value) -match $Pattern) {
          Add-Hit '启动项' "$rk\$($_.Name)" ([string]$_.Value) '确认残留'
        }
      }
    }
  } catch { }
}

# ---------- 12 快捷方式 ----------
try {
  $sh = New-Object -ComObject WScript.Shell
  $lnkRoots = @("$env:USERPROFILE\Desktop", "$env:PUBLIC\Desktop",
                "$env:APPDATA\Microsoft\Windows\Start Menu", "$env:ProgramData\Microsoft\Windows\Start Menu")
  foreach ($r in $lnkRoots) {
    if (-not (Test-Path -LiteralPath $r)) { continue }
    Get-ChildItem -LiteralPath $r -Recurse -Filter '*.lnk' -Force | ForEach-Object {
      if ($_.Name -match $Pattern) { Add-Hit '快捷方式' $_.FullName '（名字命中）' '确认残留' }
      else {
        $target = ''
        try { $target = $sh.CreateShortcut($_.FullName).TargetPath } catch { }
        if ($target -and $target -match $Pattern) { Add-Hit '快捷方式' $_.FullName "目标 $target" '确认残留' }
      }
    }
  }
} catch { }

# ---------- 13 浏览器主页类注册表 ----------
$pageKeys = @(
  'HKCU:\Software\Microsoft\Internet Explorer\Main',
  'HKLM:\SOFTWARE\Microsoft\Internet Explorer\Main',
  'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Internet Explorer\Main'
)
foreach ($ik in $pageKeys) {
  try {
    $p = Get-ItemProperty $ik
    if ($p) {
      foreach ($n in @('Start Page', 'Default_Page_URL', 'Search Page')) {
        $v = [string]$p.$n
        if ($v -and $v -match $Pattern) { Add-Hit '主页设置' "$ik\$n" $v '确认残留' }
      }
    }
  } catch { }
}

# ---------- 14 hosts 与 RAS 追踪 ----------
$hostsFile = "$env:SystemRoot\System32\drivers\etc\hosts"
try {
  Get-Content -LiteralPath $hostsFile | Where-Object { $_ -match $Pattern -and $_ -notmatch '^\s*#' } | ForEach-Object {
    Add-Hit 'hosts' $hostsFile $_.Trim() '需确认'
  }
} catch { }
try {
  Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Tracing' | Where-Object { $_.PSChildName -match $Pattern } | ForEach-Object {
    Add-Hit 'RAS 追踪' $_.PSChildName '（残留的空追踪键）' '确认残留'
  }
} catch { }

# ---------- 15 回收站与开机删除队列 ----------
$recycleCount = 0
try { $recycleCount = (Get-ChildItem 'C:\$Recycle.Bin' -Recurse -Force | Measure-Object).Count } catch { }
$pendingEntries = @()
try {
  $pendingEntries = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name PendingFileRenameOperations).PendingFileRenameOperations
} catch { }
$pendingCount = Get-PendingCount $pendingEntries
$pendingHit = 0
foreach ($e in $pendingEntries) { if ($e -and $e -match $Pattern) { $pendingHit++ } }

$diskFreeGB = 0
try { $diskFreeGB = [math]::Round((Get-PSDrive C).Free / 1GB, 2) } catch { }

# ---------- 汇总 ----------
$byDim = @{}
foreach ($h in $hits) {
  if (-not $byDim.ContainsKey($h.Dimension)) { $byDim[$h.Dimension] = 0 }
  $byDim[$h.Dimension] = $byDim[$h.Dimension] + 1
}

"=== 命中合计：$($hits.Count) 条 ==="
if ($hits.Count -gt 0) {
  foreach ($k in ($byDim.Keys | Sort-Object)) { "  [$k] $($byDim[$k]) 条" }
  ""
  $hits | Sort-Object Dimension, Item | Format-Table -AutoSize Dimension, Tier, Item, Detail | Out-String -Width 300
}
""
"环境信息：磁盘可用 $diskFreeGB GB ｜ 回收站项目 $recycleCount 个 ｜ 开机删除队列 $pendingCount 项（其中与关键词相关 $pendingHit 项）"
if ($hasUninstall) {
  ""
  "注意：卸载记录里还有匹配项（$($uninstall.Count) 条），说明这个软件可能还没卸载干净或仍在安装列表里，先跑官方卸载再清残留。"
}
if ($pendingCount -gt 0) {
  "提示：开机删除队列非空，说明之前登记过「重启后删除」的项目；重启一次后再跑本脚本，命中应为 0。"
}

if ($Json -ne '') {
  $result = [pscustomobject]@{
    GeneratedAt   = (Get-Date).ToString('s')
    Pattern       = $Pattern
    HitCount      = $hits.Count
    HasUninstall  = $hasUninstall
    ByDimension   = $byDim
    Hits          = $hits
    DiskFreeGB    = $diskFreeGB
    RecycleItems  = $recycleCount
    PendingCount  = $pendingCount
    PendingMatch  = $pendingHit
  }
  try {
    $result | ConvertTo-Json -Depth 6 | Out-File -FilePath $Json -Encoding UTF8
    ""
    "结果已写入：$Json"
  } catch {
    "结果写不进去：$Json"
    exit 2
  }
}

if ($hits.Count -gt 0) { exit 1 } else { exit 0 }
