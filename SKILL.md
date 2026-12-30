---
name: uninstall-residue-check
description: 卸载软件后盘点 Windows 上的残留（进程、服务、驱动、过滤驱动、卸载记录、计划任务、防火墙、目录、启动项、快捷方式、hosts、开机删除队列），按「确认残留 / 需确认 / 仍在安装」三档给清单，并在清理后复核到 0 命中。只读扫描，不会擅自删除。Use when the user asks whether a program was really uninstalled, wants to find leftovers of an uninstalled app, or needs a before/after check of a cleanup.
---

# 卸载残留巡检

卸载一个软件只是删掉主程序，服务、驱动、防火墙放行项、计划任务、启动项、缓存目录往往会留下。这个 skill 干三件事：

1. 只读盘出这个软件还在系统里留了什么，按维度列清单；
2. 把每一条分成「确认残留 / 需确认 / 仍在安装」三档，交给用户决定清理力度；
3. 清理后重启再盘一遍，命中为 0 才算收工。

## 环境要求

- Windows 10 / 11，Windows PowerShell 5.1 或 PowerShell 7 均可；
- 零依赖，单个 .ps1 文件，放哪都行；
- 扫描只需普通用户权限（读注册表、读目录、读防火墙需要能读 HKLM）。

## 快速上手

```powershell
# 1. 盘一遍（只读，不动任何东西）
.\scripts\residue_scan.ps1 -Name "软件名"

# 2. 多个关键词一起查，并留一份 JSON 存档
.\scripts\residue_scan.ps1 -Name "软件名,厂商名" -Json .\residue.json

# 3. 自检脚本本身是否正常（14 条，不碰本机）
.\scripts\residue_scan.ps1 -SelfTest
```

参数就三个：

| 参数 | 说明 |
|---|---|
| `-Name` | 软件名、厂商名或目录名片段，可给多个，逗号或空格分隔；按不区分大小写的正则匹配 |
| `-Pattern` | 直接给正则，给了它就不用 `-Name` |
| `-Json` | 结果另存一份 JSON，方便前后对比 |

退出码：`0` 没有命中；`1` 有命中；`2` 用法或写文件出错。没命中就是没命中，别为了"更彻底"再换关键词硬凑命中。

## 扫哪些维度

| 维度 | 看什么 | 为什么算残留 |
|---|---|---|
| 进程 | 进程名或可执行文件路径命中 | 卸载后进程还能跑，说明主程序没删干净 |
| 服务 / 驱动 | `HKLM\SYSTEM\CurrentControlSet\Services` 的键名、ImagePath、DisplayName；Type=1/2 判为驱动 | 服务项留着会在开机时反复拉起不存在的程序 |
| 过滤驱动 | `fltmc filters` 里有匹配项 | 文件系统过滤驱动残留会导致磁盘异常、无法卸载卷 |
| 卸载记录 | 三处 Uninstall 键（HKLM 64 位 / WOW6432Node / HKCU） | 有记录＝还在"已安装程序"列表里，先跑官方卸载 |
| 计划任务 | 任务名、任务路径、动作命令行 | 停用的任务也会被系统定期唤醒 |
| 防火墙 | 程序放行项里的路径、规则名 | 指向已删程序的放行项是多余攻击面 |
| 目录 | 安装目录 + Program Files / ProgramData / AppData / 用户目录下同名一级目录 | 缓存、配置、日志通常留在这些地方 |
| 驱动文件 | `System32\drivers` 与 `SysWOW64\drivers` 下同名 .sys | 驱动文件和注册表服务项要成对清，只清一边会留下坏入口 |
| 启动项 | 五处 Run / RunOnce | 启动项留着会每次开机报错弹窗 |
| 快捷方式 | 桌面、开始菜单里名字或目标命中的 .lnk | 指向已删程序的快捷方式是"坏入口" |
| 主页 / hosts / RAS | IE 主页三处注册表、hosts 非注释行、RAS Tracing 空键 | 推广类软件常改这几处，卸载不一定改回来 |
| 环境 | 磁盘可用空间、回收站项目数、开机删除队列条数 | 用来判断"删掉了但空间没涨"（被拦进回收站）和"上次登记的重启删除还没执行" |

## 三档怎么用

脚本给每条命中打一个档位，不要自己改口径：

- **仍在安装**：卸载记录里还有它。先跑官方卸载程序，别急着删文件。
- **确认残留**：卸载记录里已经没有它，东西却还在。这类可以直接清。
- **需确认**：目录最近 90 天还有写入（可能是近期装的另一版本、或共享目录），或者只命中了名字。清之前跟用户确认。

给用户看的形态是"分档 + 条数 + 能一眼认出的路径"，不是把 JSON 全贴出来。

## 清理流程（用户确认后才做）

1. **先备份注册表**：`reg export` 把要动的键导出一份，出问题能回滚。
2. **按档清理**：先清「确认残留」里的目录、快捷方式、启动项、计划任务、防火墙程序项；再清服务键与驱动文件，两者要一起清。
3. **被占用先定位来源**：看 `fltmc filters` 有没有第三方过滤驱动，再看是哪个进程加载了它的模块；能停就停，别硬删正在被加载的文件。
4. **锁住的文件登记到开机删除队列**：写 `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager` 的 `PendingFileRenameOperations`（REG_MULTI_SZ），格式是 `\??\完整路径` 配一个空串成对写入；要删目录时，目录条目排在它里面文件的条目之后。
5. **删完复查磁盘空间**：空间明显没涨而回收站项目数暴涨，说明删除被静默拦截进了回收站，东西还在盘上，不算清掉。
6. **清目录还要清入口**：指向这个目录的 CLSID、服务键、计划任务、启动项、快捷方式一起删，否则留下点了就报错的坏入口。
7. **重启后复核**：再跑一次同样的命令，要求命中 0、`fltmc` 无残留、开机删除队列归零、进程不再加载它的模块。没到 0 就不算完成。

## 红线

- 默认只读。任何删除、改注册表、停服务，都要用户看过清单并明确同意。
- 不碰 `C:\Windows` 系统文件、不删 `WinSxS`、不动其他厂商的正常组件（同名但不是同一产品时要说明理由）。
- 用户问"能不能直接清干净"时，先给三档清单和预计影响，再说可以清哪些。

## 自测

`-SelfTest` 跑 14 条，覆盖关键词归一、正则转义、扫描根去重、三档判定、开机删除队列计数，不读写本机真实数据。改脚本后必须先跑它，14 条全过再用来扫真机。

## In English

Read-only scanner for leftovers of an uninstalled Windows program. Give it a name or vendor keyword, it reports matches across processes, services, drivers, filter drivers, uninstall entries, scheduled tasks, firewall rules, install folders, startup entries, shortcuts, hosts/RAS and reboot-pending deletes, each tagged as confirmed leftover / needs review / still installed. Exit code 0 means clean, 1 means something is still there. Cleaning is manual and only after the user reviews the list; done means a re-scan after reboot returns 0.
