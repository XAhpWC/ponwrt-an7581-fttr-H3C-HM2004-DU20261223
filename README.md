# PonWrt AN7581 FTTR 定制固件云编译

基于 [pbs05/ponwrt](https://github.com/pbs05/ponwrt)（OpenWrt main / Linux 6.18 / APK 包管理）的 GitHub Actions 全自动构建，为 Airoha **AN7581** 平台的 FTTR 光猫输出单机型固件，并自动发布到 Releases。

## 快速开始

1. 打开 **Actions → Build PonWrt AN7581 FTTR → Run workflow**
2. `device`：选择要编译的设备型号（**一次只编一个机型**）
3. `proxy`：代理插件（`none` 不编译 / `passwall` / `openclash` / `both`），默认 `none`
4. `scope`：首次建议先跑一次 `toolchain-only` 预热工具链缓存（约 40~80 分钟），再跑 `firmware` 出固件
5. 其余保持默认即可

产物位置：

| 产物 | 位置 |
|---|---|
| 固件 | Release tag `ponwrt-an7581-<device>-prebuilt-master`（滚动更新，每个机型一个 Release） |
| 固件 Artifact | `OpenWrt_firmware_ponwrt-an7581-<device>-prebuilt_<时间>` |
| 工具链缓存备份 | Release `cache-backup` 下的 `ponwrt-pbs05-ponwrt-master-an7581-prebuilt-<sha>.tzst` |
| 编译失败日志 | Artifact `build-logs-ponwrt-an7581-<device>-prebuilt-<run_id>` |

## 输入项

| 输入 | 取值 | 说明 |
|---|---|---|
| `device` | 见下方机型表 | 设备型号（必选，单机型编译；写错在 `Validate configuration` 阶段直接报错） |
| `proxy` | `none` / `passwall` / `openclash` / `both` | 代理插件（可选，默认不编译；openclash 会拉 Ruby，编译更慢） |
| `scope` | `firmware` / `toolchain-only` | 后者只建工具链缓存，不出固件、不发 Release |
| `opt_eip93` | `1`（默认）/ `0` | EIP93 硬件加密引擎 + cryptodev + libopenssl-devcrypto，**默认开启** |
| `opt_arm64ce` | `0`（默认）/ `1` | arm64 NEON 位切片 AES/SHA 汇编 |
| `opt_chacha` | `0`（默认）/ `1` | ChaCha20-Poly1305 等可选加密包 |
| `prebuilt_host` | `true`（默认）/ `false` | 用 runner 的 Go/Rust/LLVM 加速；`false` 全部源码编译 |
| `ignore_cache` | `false`（默认）/ `true` | 跳过缓存恢复强制重编（仍会存新一代） |
| `release_backup` | `true`（默认）/ `false` | 把工具链缓存备份到 `cache-backup` Release（防 actions/cache 7 天回收） |
| `upload_release` | `true`（默认）/ `false` | `false` 只留 Artifact |
| `fw_author` | 默认 `lion3326` | 概览页「固件版本」里的作者名 |
| `ssh` | `false` / `true` | 仅仓库所有者可触发 tmate 调试 |

## 支持机型（15 个）

| device | 机型 | WiFi | USB |
|---|---|---|---|
| `fiberhome_hg5585f-ct` | 烽火 HG5585F 电信版（默认） | MT7916D | 有 |
| `fiberhome_hg5585f-cu` | 烽火 HG5585F 联通版 | MT7916D | 有 |
| `fiberhome_hg5385f-ct` | 烽火 HG5385F 电信版 | MT7916D | 有 |
| `fiberhome_hg5585f-ct-usb-sfp` | 烽火 HG5585F 电信版（USB-SFP） | MT7916D | 有 |
| `fiberhome_hg5585f-cu-usb-sfp` | 烽火 HG5585F 联通版（USB-SFP） | MT7916D | 有 |
| `fiberhome_hg5385f-ct-usb-sfp` | 烽火 HG5385F 电信版（USB-SFP） | MT7916D | 有 |
| `fiberhome_hg5382a` | 烽火 HG5382A | 无 | 无 |
| `h3c_hm2004-du` | H3C HM2004-DU | MT7916 | 有 |
| `gemtek_xg2010g` | Gemtek XG-2010G | 无 | 无 |
| `nokia_xg-040g-md-ubi` | Nokia XG-040G-MD (UBI) | 无 | 有 |
| `nokia_xg-040g-md-ubi-usb-sfp` | Nokia XG-040G-MD (UBI-USB-SFP) | 无 | 有 |
| `nokia_xg-040g-tf-ubi` | Nokia XG-040G-TF (UBI) | 无 | 无 |
| `unionman_ung00a` | 友讯达 UNG00A | 无 | 无 |
| `znxt_zn504xg-d` | 兆能 ZN504XG-D | 无 | 无 |
| `znxt_zn515xg-d` | 兆能 ZN515XG-D | MT7916 | 有 |

> 各机型的硬件驱动（光器件 BOSA/EN7572、2.5G PHY、WiFi、NPU 固件、USB 存储等）在 `configs/<device>.config` 里按上游 `target/linux/airoha/image/an7581.mk` 的 `DEVICE_PACKAGES` 配好；通用功能由 `diy-part2.sh` 统一注入。

## 默认功能（无需配置，全部打进固件）

### 1. 中文界面 + Argon 主题
- `CONFIG_LUCI_LANG_zh_Hans=y`：所有已选 LuCI 包自动带 `luci-i18n-*-zh-cn`
- `luci-theme-argon` + `luci-app-argon-config`
- 时区 `Asia/Shanghai` / `CST-8`（`99-timezone-cn` 首启强制）

### 2. 概览页：CPU 频率 / 温度 / 编译时间
- `autocore`：`/sbin/cpuinfo` 读 `cpufreq/policy0/cpuinfo_cur_freq` 与 `thermal_zone0/temp`，概览页显示 `架构 x 4 (1.2GHz, 52.0°C)`
- `files/sbin/tempinfo`：补充 WiFi 温度 + PON 光模块温度
- `files/sbin/cpuusage` + `scripts/patch-luci-cpuusage.sh`：概览页 CPU 使用率显示 `USR/SYS + 每核`
- 编译时间：写入 `openwrt_release` / `os-release` 的 `DISTRIB_DESCRIPTION` 后缀（`· 作者 · YYYY-MM-DD HH:MM`），显示在概览页「固件版本」

### 3. QModem v3.2.0 全功能
- 按 tag `v3.2.0` 引入 `https://github.com/FUjr/QModem.git`（`feeds.conf.default` 追加 `src-git qmodem ...;v3.2.0`）
- 主界面：`luci-app-qmodem-next`（纯 JS，不用 legacy `luci-app-qmodem`）
- 附加：`luci-app-qmodem-ttlfw4`（TTL 修整，默认开启 `ttl=64`）、`luci-app-qmodem-monitor`、`sms-forwarder-next`（短信转发）、`qfirehose`（高通线刷）、`qmodem-seal`
- 驱动栈：`kmod-qmi_wwan_q` / `kmod-qmi_wwan_f` / `kmod-qmi_wwan_s` / `kmod-usb-net-qmi-wwan`（QMI）、`kmod-usb-serial-option` / `qualcomm` / `wwan`（PPP/AT）、`kmod-mtk-t7xx` + `umbim`（MT7xx）、`kmod-mhi-pci-generic` + `kmod-mhi-wwan-ctrl` + `kmod-mhi-wwan-mbim` + `kmod-mhi-net`（PCIe MHI）
- 工具：`quectel-CM-5G-M`（拨号）、`rdisc6` / `ndisc6`（IPv6 拨号）、`pciutils`、`usbutils`、`jq`、`bc`、`coreutils-stat`、`xxd`、`terminfo`
- `diy-part1.sh` 把失效的 ndisc6 下载源（remlab.net 410）改到 `https://mirror2.openwrt.org/sources`
- 注意：`luci-app-qmodem-next` 的依赖符号 `PACKAGE_luci-app-qmodem_INCLUDE_*` 属于 legacy 包，本仓库不使用，所以所有驱动/工具包都在 `diy-part2.sh` 里显式写 `=y`

### 4. SMB 开箱即用（ksmbd）
- `ksmbd-server` + `ksmbd-hotplug` + `wsdd2` + `luci-app-ksmbd`
- 首启创建默认共享 `\\<IP>\shared` → `/mnt/shared`（guest 可读写、root 强制映射、mask 0666/0777）
- USB 存储插入并挂载后 `ksmbd-hotplug` 自动按卷标增加只读共享

### 5. 磁盘管理 + 硬盘休眠
- `luci-app-diskman`（自动带 `blkid` / `e2fsprogs` / `parted` / `smartmontools` / `dosfstools` / `ntfs3` / `exfat-mkfs` / `exfat-fsck` 等）
- 存储栈：`kmod-usb-storage` / `-uas`、`kmod-fs-ext4` / `exfat` / `vfat` / `ntfs3`、`block-mount`
- `hd-idle` + `luci-app-hd-idle`：默认对 `sda`/`sdb`/`sdc` 空闲 10 分钟休眠

### 6. USB 打印机共享
- `kmod-usb-printer` + `p910nd` + `luci-app-p910nd`
- 默认 `enabled=1`，打印机接上后监听 `9100`（`/dev/usb/lp0`），热插拔脚本也会自动识别

### 7. CPU 频率调节 + Airoha NPU / 超频
- `cpufreq` + `luci-app-cpufreq`：默认 `ondemand`（`sampling_down_factor=10`，`up_threshold=50`），可在 LuCI 改 governor / 最小最大频率
- `luci-app-airoha-npu`：NPU 卸载 / CPU 频率与调频 / Frame Engine / PPE 流表 / **devmem 路径超频**
- 依赖已开：`CONFIG_BUSYBOX_CUSTOM=y`、`CONFIG_BUSYBOX_CONFIG_DEVMEM=y`、`CONFIG_KERNEL_DEVMEM=y`、`CONFIG_KERNEL_DEBUG_FS=y`
- `diy-part1.sh` 把 `po/zh_Hans/luci-app-airoha-npu.po` 改名为 `airoha-npu.po`（luci.mk 按 LUCI_BASENAME 找翻译）

### 8. BBR + TCP/RPS 调优
- `kmod-tcp-bbr` + `kmod-sched`（`sch_fq`、`sch_codel`、`sch_sfq` 等）
- `files/etc/sysctl.conf`：`tcp_congestion_control=bbr`、`default_qdisc=fq`、`rps_sock_flow_entries=16384`、`tcp_fastopen=3`、`tcp_slow_start_after_idle=0`、`tcp_mtu_probing=1`
- `99-zz-rps-tune`（排在 ponwrt 自带 `99-mt7916-cpu-affinity` 之后）：`network.@globals[0].packet_steering='2'`、`steering_flows='2048'`，并启用 `packet_steering`
- 上游自带的 `ponwrt-net-tune`（按内存分档设 `netdev_max_backlog` / `rmem_max` / `wmem_max` / `tcp_rmem` / `tcp_wmem`）与 `airoha-irq-affinity`（QDMA 中断按 bank 绑核）保持启用

### 9. EIP93 硬件加密引擎 + cryptodev
- 默认 `OPT_CRYPTO_EIP93=1`：`scripts/diy-part2-crypto.sh` 追加 `kmod-crypto-hw-eip93`、`authenc/des/md5/sha1/sha256/sha512/hmac/manager/hash/aead/null/rng/random-core`、`kmod-crypto-user`、`kmod-cryptodev`、`libopenssl-devcrypto`，并写内核 `CONFIG_CRYPTO_HW=y`
- 不需要时把工作流输入 `opt_eip93` 改成 `0`

### 10. 5G WiFi 中国区默认
- 无线机型默认 `country=CN`、`channel=auto`、`htmode=HE160`（不支持 160MHz 自动回落 `HE80`）

## 代理插件（可选）

| proxy | 注入的包 |
|---|---|
| `none` | 无 |
| `passwall` | `luci-app-passwall`（Kconfig 默认 INCLUDE 自动带 xray-core / sing-box / shadowsocks-rust / smartdns / haproxy / chinadns-ng / dns2socks / ipt2socks / microsocks / tcping / geoview / v2ray-plugin 等及中文包） |
| `openclash` | `luci-app-openclash` + `bash` / `ruby` / `ruby-yaml` / `unzip` / `luci-compat` / `curl` |
| `both` | 两者同时编译 |

## 运行时默认值怎么改

`files/` 下的文件由 `package/Makefile` 的 `prepare_rootfs` 在 apk 安装后覆盖进 rootfs：

| 文件 | 作用 |
|---|---|
| `files/etc/sysctl.conf` | BBR / fq / RPS / TCP 参数 |
| `files/etc/uci-defaults/94-cpufreq-defaults` | cpufreq 默认 governor / 采样参数 |
| `files/etc/uci-defaults/96-wifi-5g-cn` | 5G WiFi 国家码 / 信道 / 频宽 |
| `files/etc/uci-defaults/96-qmodem-ttl` | QModem TTL 修整默认开启、TTL=64 |
| `files/etc/uci-defaults/97-ksmbd-defaults` | SMB 默认共享 `/mnt/shared` |
| `files/etc/uci-defaults/97-p910nd-defaults` | p910nd 默认开启 |
| `files/etc/uci-defaults/97-hd-idle-defaults` | hd-idle 默认开启（sda/sdb/sdc，10 分钟） |
| `files/etc/uci-defaults/98-tempinfo-perm` | 修复 `/sbin/tempinfo` 可执行权限 |
| `files/etc/uci-defaults/99-zz-rps-tune` | packet_steering=2 + steering_flows=2048 |
| `files/etc/uci-defaults/99-timezone-cn` | 时区 Asia/Shanghai |
| `files/sbin/tempinfo` | 概览页温度行（CPU / WiFi / PON） |
| `files/sbin/cpuusage` | 概览页 CPU 使用率行（USR/SYS + 每核） |

改完重新提交并在 Actions 里重跑即可（`files/` 每次构建都会重新拷进源码树）。

## 仓库结构

```
.github/workflows/build.yml   # 唯一工作流：device + proxy 输入，构建/缓存/发布
configs/<device>.config       # 15 个机型的硬件差异配置（diffconfig）
diy-part1.sh                  # 拉取 luci-app-airoha-npu、修补 QModem ndisc6 源、重建并校验包索引
diy-part2.sh                  # 时区/5G WiFi/版本后缀/默认功能包/代理插件/加密加速注入
files/                        # 覆盖进固件 rootfs 的脚本与默认配置
scripts/                      # defconfig / 缓存 / host 工具链 / Rust / 加密等辅助脚本
```

## 构建缓存与耗时

- 缓存 key：`ponwrt-pbs05-ponwrt-master-an7581-<prebuilt|source>-<上游 commit>`，同一 SoC 跨机型共用
- 两条通道：`actions/cache`（7 天回收）+ Release `cache-backup`（永久，`pwrt-cache.sh` 轮换旧代）
- `dl` 下载缓存按周保存，编译失败也会保留
- 首次冷编译（`prebuilt_host=true`）约 2.5~4 小时，命中缓存后单机型约 30~70 分钟（加 openclash 更久）

## 刷机提示

- 仅适用于上述 AN7581 设备，刷机前请用 `AN758x-Stock2UBI` 或原厂工具备份 flash / 校准数据
- 输出为 `*-squashfs-sysupgrade*.itb`（FIT + UBI），文件名带构建时间戳；`profiles.json` 与 `sha256sums` 已同步更新
- 首次启动会自动应用默认配置（SMB 共享、TTL 64、BBR/fq、RPS、CPU ondemand、打印机服务等），之后可在 LuCI 里按需调整或 `uci set network.@globals[0].packet_steering='0' && uci commit` 关闭 RPS
