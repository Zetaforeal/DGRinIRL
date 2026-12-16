# 《酒鬼女神的酒诡》现实聚会娱乐模式 Mod (PartyMode)

> **【非官方粉丝衍生作品 & AI 辅助生成声明】**
> 本模组为粉丝制作的非官方衍生作品，**由 AI 辅助编程生成**，与 WHO YOU / Alliance Arts Inc. 无任何关联，未获得官方认可，亦不代表任何官方内容。本模组需要正版《PUKEY GODDESS SHOT TRICK》方可运行。游戏中的饮酒内容均为虚构，请勿在现实中模仿；未满 20 岁或法定饮酒年龄者禁止饮酒。
>
> **[Unofficial Fan-made Derivative Work & AI-Generated Notice]**
> This mod is an unofficial fan-made derivative work **created with AI code generation** and is not affiliated with or endorsed by WHO YOU / Alliance Arts Inc., nor does it represent any official content. It requires a legitimate copy of PUKEY GODDESS SHOT TRICK. All drinking in the game is fictional. Do not imitate it in real life. No drinking under 20 or under your local legal drinking age.

---

## 功能简介

本 Mod 基于 **RE-UE4SS (v4.0.0+ UE 5.8 实验版)** 开发，纯 Lua 实现，不含任何游戏本体或官方素材，随时可卸载或一键回滚：

1. **主菜单一键开关（支持反悔）**：
   - 在标题画面左上角显示独立的原生 UMG 按钮（`娱乐模式 [已关闭]` / `娱乐模式 [已开启]`），未开启时对原版零干扰。
2. **中国国标酒度计算与 `F5` 局内热重载 (`PartyMode/party_config.json`)**：
   - 采用中国白酒国家标准酒度（体积分数 `% vol`），自动计算最大整数杯数 $N_{\max} = \max(1, \lfloor A_{\max} / A_{\text{cup}} \rfloor)$。
   - **1:1 直观杯数映射**：玩家酒量上限直接设为 $N_{\max}$（1 点游戏醉酒度 = 1 整杯），恶魔单轮上限设为玩家上限的一半 $\max(1, \lfloor N_{\max} / 2 \rfloor)$；最后一口自动溢出钳位。
   - 局内随时修改 `party_config.json` 后按 **`F5`** 热重载并刷新上限，调低上限触及已饮杯数时自动触发战败判定。
3. **玩家单向醉酒锁定**：
   - 所有降低醉酒度的效果仅对恶魔生效，对玩家一律拦截归零。
4. **连灌三轮车轮战与战败厕所门无痕退出**：
   - 恶魔每轮灌满后清空开启下一轮，玩家醉酒度跨轮严格继承，连灌倒 `target_knockouts`（默认 3）轮判定最终胜利。
   - 玩家喝满上限后完整放行原版战败演出与走向厕所过程，交互厕所门（`DoorToToilet`）瞬间自动还原原始存档并退回主菜单。
5. **文件夹级存档备份、崩溃自愈与 `F12` 紧急复位**：
   - 自动定位 Steam 正式版存档目录 `AppData\LocalLow\AllianceArts\PUKEY_GODDESS_SHOT_TRICK`（兼容回退 `Saved\SaveGames`），支持新玩家空目录（`EMPTY_INIT`）与已有存档（`BACKUP_OK`）的原子 `.lock` 备份与崩溃自愈还原。
   - 任何时候按 **`F12`**（可在配置中修改 `panic_key`）一键停用 Mod、清理 UI、还原原存档上限与文件并退回主菜单。
6. **启动警告页防卡死看门狗**：
   - 自动检测 `UBCS_BootNoticeWidget` 卡死并恢复至主菜单，且延迟自愈还原避免启动期焦点冲突。

---

## 配置文件说明 (`PartyMode/party_config.json`)

```json
{
  "max_degree": 52.0,
  "max_vol_ml": 250.0,
  "cup_degree": 40.0,
  "cup_vol_ml": 5.0,
  "target_knockouts": 3,
  "panic_key": "F12",
  "language": "zh"
}
```

| 字段 | 说明 | 默认值 |
| :--- | :--- | :--- |
| `max_degree` | 玩家最大耐受酒精度数（中国国标 `% vol`） | `52.0` |
| `max_vol_ml` | 玩家最大耐受容量（毫升） | `250.0` |
| `cup_degree` | 当前饮用酒水的度数（`% vol`） | `40.0` |
| `cup_vol_ml` | 当前单杯容量（毫升） | `5.0` |
| `target_knockouts` | 需要连续灌倒恶魔的轮数 | `3` |
| `panic_key` | 一键还原存档并禁用 Mod 的紧急快捷键 | `"F12"` |
| `language` | 游戏内显示语言：`"zh"`（中文）/ `"en"`（English）/ `"ja"`（日本語） | `"zh"` |

---

## 安装教程

### 前置依赖（Windows & Linux 通用）
1. 前往 [RE-UE4SS experimental-latest](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/experimental-latest) 下载最新支持 UE 5.8 的 **`UE4SS_v4.0.0-*.zip`**（不要下载 `zDEV` 调试版）。
2. 在 Steam 中找到游戏安装目录：右键游戏 → **管理** → **浏览本地文件**，进入：
   ```text
   PUKEY_GODDESS_SHOT_TRICK/PUKEY_GODDESS_SHOT_TRICK/Binaries/Win64/
   ```

---

### Windows 安装步骤

1. **安装 RE-UE4SS**：
   将下载的 `UE4SS_v4.0.0-*.zip` 解压到上述 `Binaries\Win64\` 目录，确保能看到 `dwmapi.dll` 和 `ue4ss\` 文件夹。
2. **关闭冲突内置模组并启用本 Mod**：
   用记事本打开 `Binaries\Win64\ue4ss\Mods\mods.txt`，将以下 3 个易导致本游戏启动崩溃的内置模组改为 `0`，并在 `; Built-in keybinds` 之前添加 `PartyMode : 1`：
   ```ini
   CheatManagerEnablerMod : 0
   ConsoleCommandsMod : 0
   ConsoleEnablerMod : 0
   SplitScreenMod : 0
   LineTraceMod : 0
   BPML_GenericFunctions : 1
   BPModLoaderMod : 1
   PartyMode : 1

   ; Built-in keybinds, do not move up!
   Keybinds : 1
   ```
3. **放入 PartyMode Mod**：
   下载本仓库（或 Release 压缩包），将 **`PartyMode`** 整个文件夹复制到：
   ```text
   Binaries\Win64\ue4ss\Mods\PartyMode\
   ```
   确认目录内存在 `enabled.txt`、`party_config.json` 和 `Scripts\main.lua`。
4. **启动游戏**：
   直接通过 Steam 启动游戏，在标题画面左上角即可看到 `娱乐模式 [已关闭]` 按钮。

---

### Linux (Steam Proton / SteamOS) 安装步骤

1. **安装 RE-UE4SS**：
   将 `UE4SS_v4.0.0-*.zip` 解压到游戏目录的 `PUKEY_GODDESS_SHOT_TRICK/Binaries/Win64/`（注意 Linux 路径区分大小写）：
   - 标准 Steam：`~/.local/share/Steam/steamapps/common/PUKEY_GODDESS_SHOT_TRICK/PUKEY_GODDESS_SHOT_TRICK/Binaries/Win64/`
   - Flatpak Steam：`~/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/common/PUKEY_GODDESS_SHOT_TRICK/PUKEY_GODDESS_SHOT_TRICK/Binaries/Win64/`
2. **关闭冲突内置模组并启用本 Mod**：
   编辑 `Win64/ue4ss/Mods/mods.txt`，同样将 `CheatManagerEnablerMod`、`ConsoleCommandsMod`、`ConsoleEnablerMod` 设为 `0`，并添加 `PartyMode : 1`（同上）。
3. **配置 Steam Proton 启动选项（必选）**：
   在 Steam 中右键游戏 → **属性** → **通用** → **启动选项**，填入：
   ```text
   WINEDLLOVERRIDES="dwmapi=n,b" %command%
   ```
   （不加此参数会导致 Wine/Proton 忽略 `dwmapi.dll`，UE4SS 无法加载。）
4. **一键部署 Mod**：
   克隆本仓库后直接运行内置部署脚本（自动探测标准 Steam 与 Flatpak Steam 路径）：
   ```bash
   git clone https://github.com/Zetaforeal/PGSTinIRL.git
   cd PGSTinIRL
   ./deploy.sh --no-watch
   ```
   如需部署后实时监控 `UE4SS.log`，直接运行 `./deploy.sh` 即可；如需保留已修改的 `party_config.json`，可加 `--keep-config`。

---

## 卸载方法

- 删除 `Binaries/Win64/ue4ss/Mods/PartyMode/` 文件夹（并在 `mods.txt` 中删除 `PartyMode : 1`）即可完全卸载本 Mod。
- 如需连同 RE-UE4SS 一起卸载，删除 `Binaries/Win64/dwmapi.dll` 和 `Binaries/Win64/ue4ss/` 文件夹即可。

---

## 开源许可

本项目代码基于 [MIT License](LICENSE) 开源；内置 JSON 解析库采用 [rxi/json.lua](https://github.com/rxi/json.lua)（MIT License）。
