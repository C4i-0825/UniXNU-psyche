# UniXNU-psyche — 小米 12X（psyche / SM8250-AC）通过 UniXNU 启动 iOS

本项目采用 [UniXNU](https://github.com/UniXNU/UniXNU)（schema v2 + SM8250 共享平台 [FFT-infra/UniXNU-sm8250-common](https://github.com/FFT-infra/UniXNU-sm8250-common) + Mu-Silicium UEFI [FFT-infra/uefi-alioth](https://github.com/FFT-infra/uefi-alioth)），并借鉴 [thyids/hakios-xiaomi-munch (`v1.0-k40s-ufs`)](https://github.com/thyids/hakios-xiaomi-munch/releases/tag/v1.0-k40s-ufs) 的 **Slot A/B 独立 UFS 双系统方案**，为 **小米 12X**（代号 `psyche`，型号 `2112123AC` / `2112123AG`，高通骁龙 870 `SM8250-AC`）提供完整的 UniXNU 设备仓、UEFI 覆盖层、触控协议适配与构建/刷写脚本。

---

## 1. 硬件对比：小米 12X (`psyche`) vs Redmi K40S (`munch`)

两者同属高通骁龙 870（SM8250-AC / kona）平台，大部分 SoC 级资源（CPU、GICv3、UFS 3.1、Adreno 650、QCA6390、1080×2400 AMOLED `cont_splash_region`）保持一致，但存在以下**关键板级差异**（已从 LineageOS `android_kernel_xiaomi_sm8250` 的 `psyche-sm8250.dtsi` 与 `psyche-sm8250-overlay.dts` 核对并适配）：

| 项目 | Redmi K40S (`munch`) | 小米 12X (`psyche`) | 本项目适配位置 |
| --- | --- | --- | --- |
| 型号 / SKU | `22021211RC` / `22021211RG` | `2112123AC` / `2112123AG` | `uefi/psychePkg/psyche.dsc` |
| 固件 DTB `qcom,board-id` | `<0x32 0x00>` (50, 0) | **`<0x30 0x00>` (48, 0)** | `uefi/Resources/DTBs/psyche.dts` |
| 显示帧缓冲 | `1080×2400`，`0x9c000000+0x2300000` | `1080×2400`，`0x9c000000+0x2300000` | `dts/psyche.dts`、`board.toml` |
| UFS 3.1 控制器 | `0x1d84000`，SMMU `0x0e0`/`0x4e0` | `0x1d84000`，SMMU `0x0e0`/`0x4e0` | `feeds.toml`、`board.toml` |
| **触控 IC** | FocalTech FT3658U (`6 MHz`) | **意法半导体 ST FTS (`st,spi`, `st_fts_l3a.ftb`, `8 MHz`)** | `kits/psyche-touch/StFtsProtocol.c` |
| **触控供电轨** | `L10C` (3.0 V) + `L1C` (1.8 V) | **`L10C` (3.0 V) + `L7A` (1.8 V)** | `kits/psyche-touch/FocalTouchProbe.cpp` |
| 触控引脚与分辨率 | SE4 SPI，RST GPIO 33，IRQ GPIO 39 | SE4 SPI，RST GPIO 33，IRQ GPIO 39，`10800×24000` | `kits/psyche-touch/FocalTouchBoard.h` |
| 充电 IC | 单电荷泵 | 双 `LN8000`（SE15 / SE13 I2C） | 记录于 `porting.toml` |
| 内存规格 | 6 / 8 / 12 GiB | 8 / 12 GiB（默认 8 GiB 连续映射 `0x200000000`） | `dts/psyche.dts`、`board.toml` |
| iOS 设备身份 | `iPhone10,3` (D22, 1125×2436 @ 3x) | `iPhone10,3` (D22, 1125×2436 @ 3x) | `board.toml` `[adt.*]` |

> **注意**：`board.toml` 中的 `[userdata]`（`first_lba` / `last_lba`）默认保留参考值；**向手机 UFS 写入 OS/SystemOS 卷之前，必须先读取你本机（128 GB 或 256 GB 版本）的真实 GPT 分区 LBA**。

---

## 2. 仓库结构

```text
.
├── board.toml                         # UniXNU schema v2 板级配置、组件选择、内核参数、ADT 身份
├── feeds.toml                         # 固定的 SM8250 SoC 仓与 UFS 驱动源
├── porting.toml                       # 小米 12X (psyche) 移植状态记录
├── configs/psyche_defconfig           # XNU 4K 内核配置（UFS、GOP、USB CDC 调试、VerifiedRoot）
├── dts/psyche.dts                     # 小米 12X 硬件设备树
├── kits/psyche-touch/                 # SE4 GENI SPI + RPMh (L10C/L7A) + ST FTS (StFtsProtocol.c)
├── kits/pipa/                         # Adreno 650 GMU 辅助代码
├── package/                           # BootProgress、BootLog、LegacyDisplayProbe、PlatformPower 等
├── uefi/
│   ├── apply.sh                       # 将 psychePkg 安装到 FFT-infra/uefi-alioth 并编译 psyche.dtb
│   ├── psychePkg/                     # Mu-Silicium UEFI 平台包（144 MiB DXE Heap）
│   └── Resources/
│       ├── Configs/psyche.toml        # UEFI FD 与 Android boot.img 布局
│       └── DTBs/psyche.dts            # 含 qcom,board-id = <0x30 0x00> 的固件 DTB
├── scripts/
│   ├── build-local.sh                 # macOS/Linux 一键两遍构建脚本
│   ├── setup-ufs-dualboot.sh          # 读取 GPT / 安全 RAM 启动 / Slot B 双系统刷写脚本
│   └── check-psyche.py                # 构建前 UEFI 静态预检脚本
└── .github/workflows/build-psyche.yml # GitHub Actions macOS 云端自动构建流水线
```

---

## 3. 构建方式（两种任选）

UniXNU 编译 XNU 4K 内核与 Mach-O 归档需要 **macOS（Xcode + iOS 17 SDK）** 或 **Linux（glibc + UniXNU Linux 工具链）**。当前如果处于 Windows 环境，最简便的方式是使用内置的 **GitHub Actions 云端构建**：

### 方式 A：GitHub Actions 云端构建（推荐 Windows 用户）

1. 将本目录推送到你自己的 GitHub 仓库（确保包含 `.github/workflows/build-psyche.yml`）。
2. 在 GitHub 仓库页面打开 **Actions → Build UniXNU for Xiaomi 12X (psyche) → Run workflow**。
3. 构建完成后在 Artifacts 中下载 `unixnu-psyche-boot-img`（包含 `boot.img`）。

### 方式 B：本地 macOS / Linux 构建

```bash
# 1. 准备 macOS (Xcode + brew install dtc mtools llvm lld unifdef cmake ninja)
#    或 Linux (参考 https://unixnu.com/guide/requirements 安装 /opt/unixnu-linux)
# 2. 执行一键两遍构建（第一遍产出参考 kernel.macho，第二遍链接 PMGR 桥与 GOP 显示）
chmod +x scripts/build-local.sh uefi/apply.sh scripts/setup-ufs-dualboot.sh
./scripts/build-local.sh ~/psyche-unixnu-build
```

---

## 4. 刷写与 Slot A/B 独立 UFS 双系统（借鉴 `v1.0-k40s-ufs`）

> **前提**：小米 12X 必须已解锁 Bootloader，并备份重要数据。

### 第 1 步：读取本机 UFS `userdata` GPT 偏移

进入 TWRP / OrangeFox 或已 root 的 Android，执行：

```bash
./scripts/setup-ufs-dualboot.sh inspect
```

将输出的 `userdata` 起始/结束 LBA（4096 字节扇区，十六进制）填入 `board.toml` 的 `[userdata]` 段后重新构建。

### 第 2 步：安全免刷写验证（`fastboot boot`）

手机进入 Fastboot 模式后，先使用不写入任何分区的 RAM 临时启动：

```bash
./scripts/setup-ufs-dualboot.sh test /path/to/boot.img
```

- 屏幕将显示 `boot-progress=2` 文本诊断页；
- 通过 USB 连接电脑可看到 `1209:316d` (`QcomXnuUsbDebug`) CDC-ACM 串口，可实时抓取内核与触控日志；
- 如遇问题，长按电源键重启即可直接回到原版 Android。

### 第 3 步：独立 Slot B (`boot_b`) 双系统（验证通过后）

借鉴 `thyids/hakios-xiaomi-munch` `v1.0-k40s-ufs` 的 Slot A/B 隔离思路：
- **Slot A (`boot_a`)**：完整保留原版 Android；
- **Slot B (`boot_b`)**：刷入 UniXNU `boot.img`（176 MiB 负载，适配 192 MiB `boot_b` 分区），脱机直接引导进入 iOS。

```bash
# 刷入 boot_b 并切换到 Slot B 启动 iOS
./scripts/setup-ufs-dualboot.sh flash-slot-b /path/to/boot.img

# 随时在 Fastboot 中切回 Slot A 恢复 Android
./scripts/setup-ufs-dualboot.sh back-to-android
```

---

## 5. 后续实机调优检查项

1. **提取本机 XBL DXE（可选）**：若 `uefi-alioth` 参考版 `ButtonsDxe` / `PmicDxe` 在小米 12X 上按键无响应，可从小米 12X 本机 `xbl_a` / `xbl_b` 提取对应 `.efi` / `.depex` 放入 `uefi/Binaries/psyche/`，`uefi/apply.sh` 会自动覆盖。
2. **ST FTS 触控实机联调**：通过 USB CDC-ACM 串口查看 `StFtsProtocol` 读取的芯片 ID（`0xA6 0x20000000`）与 FIFO 事件包；如需调试，可先在 `board.toml` 临时注释 `native-touch=1` 确认桌面稳定后再启用。
3. **开启多核 SMP 与 Adreno 650 GPU**：单核 GOP 桌面与 UFS 根挂载稳定后，再在 `board.toml` 中依次取消注释 `armcpu-spi-ipi=1`、`armcpu-self-ipi=1`、`sheng-smp=1` 以及 `pipa-gpu`。
