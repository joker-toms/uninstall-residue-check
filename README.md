# 卸载残留巡检

一个 PowerShell 脚本，用来回答一个问题：**这个软件真的卸载干净了吗？**

它只读地扫描 Windows 上十几处会留痕的位置（进程、服务、驱动、过滤驱动、卸载记录、计划任务、防火墙、安装目录、启动项、快捷方式、hosts、开机删除队列），把每条命中分成「确认残留 / 需确认 / 仍在安装」三档，清单交给你判断。清理之后重启再扫，命中为 0 才算完。

**In English**

> A single PowerShell script that answers one question: was this program really uninstalled? It scans Windows for leftovers in about a dozen places — processes, services, drivers, filter drivers, uninstall entries, scheduled tasks, firewall rules, install folders, startup entries, shortcuts, hosts, pending reboot deletes — and tags each hit as confirmed leftover / needs review / still installed. Read-only by default. Exit code 0 = clean, 1 = something is still there. Done means a re-scan after reboot returns 0.

## 别人怎么用（三步）

1. **拿到文件**：只需要 `scripts/residue_scan.ps1` 这一个文件，复制到任意目录即可，不需要安装、不需要联网、没有第三方依赖。Windows 10/11 自带 PowerShell 5.1 就能跑。

2. **盘一遍**：

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\residue_scan.ps1 -Name "软件名"
   ```

   多个关键词一起查：`-Name "软件名,厂商名"`；想留一份存档给前后对比：再加 `-Json .\residue.json`。
   名字按「不区分大小写的片段匹配」处理，填能认出这个软件的词就行，不用写全称。

3. **看结果决定下一步**：
   - 输出底部一句话：`命中合计 N 条`，并列了各维度条数；
   - 清单里每条都带档位：**仍在安装**（先去卸载）、**确认残留**（可以清）、**需确认**（看一眼再定）；
   - 退出码 `0` 就是干净，`1` 是有东西还在，`2` 是用法出错。

## 清理之后再核一次

清完（并重启过）用同一条命令再跑一遍，要求：

- 命中合计为 0；
- 输出末行「开机删除队列 N 项」回到 0（说明登记的重启删除已执行）；
- 磁盘可用空间确实涨了（没涨而回收站项目数暴涨＝删除被拦进回收站，东西还在）。

三项都对了才算清干净。只跑一次就报"已清理完成"是最常见的误判。

## 它不做什么

- 不删任何东西、不改注册表、不停服务，全程只读；
- 不判断一个残留"该不该删"——那是你的决定，它只负责找出来和分档；
- 不处理 Linux/macOS，只针对 Windows。

## 自检

```powershell
powershell -ExecutionPolicy Bypass -File .\residue_scan.ps1 -SelfTest
```

14 条内置用例，跑完不碰本机任何真实数据。改脚本后先过这一关。

## 文件

```
SKILL.md                 说明（给 AI 助手读的操作手册）
README.md                这一页
scripts/residue_scan.ps1 扫描脚本，单文件零依赖
```
