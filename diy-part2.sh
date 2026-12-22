#!/bin/bash
# ================================================================
# diy-part2.sh —— 默认功能定制（.config 加载 / 机型裁剪之后、defconfig 之前运行）
#   cwd = ponwrt 源码根目录
#   1) 时区 CST-8 / Asia/Shanghai + 亚洲时区库
#   2) 5G WiFi：CN / auto / HE160（有无线的机型自动生效）
#   3) 概览页 CPU 使用率行 USR/SYS + 每核
#   4) 固件版本追加作者与构建时间（LuCI 概览页「固件版本」可见）
#   5) 默认功能包注入：QModem v3.2.0 / QMI/PPP/MT7xx/MHI 驱动栈 / ksmbd SMB /
#      diskman / hd-idle / p910nd 打印共享 / cpufreq / airoha-npu / Argon /
#      kmod-tcp-bbr + kmod-sched
#   6) 代理插件可选注入：PROXY_PLUGIN = none | passwall | openclash | both
#   7) EIP93 硬件加密引擎 + cryptodev（默认开启，OPT_CRYPTO_EIP93=1）
# ================================================================

set -euo pipefail

echo "=========================================="
echo "默认值定制 (diy-part2.sh)"
echo "=========================================="

WIFI_5G_COUNTRY="${WIFI_5G_COUNTRY:-CN}"
WIFI_5G_CHANNEL="${WIFI_5G_CHANNEL:-auto}"
WIFI_5G_HTMODE="${WIFI_5G_HTMODE:-HE160}"
WIFI_5G_FALLBACK="${WIFI_5G_FALLBACK:-HE80}"

FW_AUTHOR="${FW_AUTHOR:-lion3326}"
FW_BUILD_TIME="${FW_BUILD_TIME:-}"
FW_DESC_SUFFIX="${FW_DESC_SUFFIX:-}"

PROXY_PLUGIN="${PROXY_PLUGIN:-none}"

# 加密加速默认：EIP93 硬件引擎 + cryptodev 开，ARM64CE / ChaCha 可选（默认关）
: "${OPT_CRYPTO_ARM64CE:=0}"
: "${OPT_CRYPTO_CHACHA:=0}"
: "${OPT_CRYPTO_EIP93:=1}"
export OPT_CRYPTO_ARM64CE OPT_CRYPTO_CHACHA OPT_CRYPTO_EIP93

echo "配置：5G country=$WIFI_5G_COUNTRY channel=$WIFI_5G_CHANNEL htmode=$WIFI_5G_HTMODE fallback=$WIFI_5G_FALLBACK"
echo "配置：FW_AUTHOR=$FW_AUTHOR  PROXY_PLUGIN=$PROXY_PLUGIN  EIP93=$OPT_CRYPTO_EIP93"

# .config 单行写入：先删同名旧行（含 "# X is not set"）再追加，保证幂等、无重复行
set_cfg() {
  for kv in "$@"; do
    k="${kv%%=*}"
    sed -i "/^${k}=/d; /^# ${k} is not set\$/d" .config
    printf '%s\n' "$kv" >> .config
  done
}

# 1. 改 config_generate 默认值（首次开机生成的 /etc/config/system）
CFG="package/base-files/files/bin/config_generate"
if [ -f "$CFG" ]; then
  sed -i "s/option timezone.*/option timezone 'CST-8'/" "$CFG"
  sed -i "s/option zonename.*/option zonename 'Asia\/Shanghai'/" "$CFG"
  echo "✅ config_generate 默认时区 -> CST-8 / Asia/Shanghai"
else
  echo "::warning::未找到 $CFG，跳过默认值修改"
fi

# 2. uci-defaults：保留旧配置升级时也强制刷成中国时区
mkdir -p files/etc/uci-defaults
cat > files/etc/uci-defaults/99-timezone-cn <<'EOF'
#!/bin/sh
uci -q batch <<'UCI'
set system.@system[0].zonename='Asia/Shanghai'
set system.@system[0].timezone='CST-8'
commit system
UCI
exit 0
EOF
chmod +x files/etc/uci-defaults/99-timezone-cn
echo "✅ uci-defaults 时区脚本已写入"

# 3. 亚洲时区数据库 + iw（160MHz 能力检测用）
if [ -f .config ]; then
  set_cfg "CONFIG_PACKAGE_zoneinfo-asia=y"
  set_cfg "CONFIG_PACKAGE_iw=y"
  echo "✅ zoneinfo-asia / iw 已加入 .config"
fi

# 4. 5G WiFi：CN / auto / HE160（两层：编译期改 detect 默认值 + 运行期 uci-defaults）
DETECT_SCRIPT=""
for cand in \
  "package/kernel/mac80211/files/lib/wifi/mac80211.sh" \
  "package/kernel/mac80211/files/lib/wifi/mac80211.uc" \
  "package/network/services/hostapd/files/lib/wifi/mac80211.sh"; do
  [ -f "$cand" ] && { DETECT_SCRIPT="$cand"; break; }
done
if [ -n "$DETECT_SCRIPT" ]; then
  sed -i "s/option channel '36'/option channel 'auto'/g" "$DETECT_SCRIPT"
  sed -i "s/option channel='36'/option channel='auto'/g" "$DETECT_SCRIPT"
  echo "✅ detect 脚本默认信道 -> auto ($DETECT_SCRIPT)"
else
  echo "::warning::未找到无线 detect 脚本，跳过编译期默认值修改（由 uci-defaults 兜底）"
fi

cat > files/etc/uci-defaults/96-wifi-5g-cn <<UCEOF
#!/bin/sh
# 5G WiFi 默认值：国家码 CN、信道 auto、频宽 160MHz（无无线机型自动跳过）
COUNTRY='$WIFI_5G_COUNTRY'
CHANNEL='$WIFI_5G_CHANNEL'
HTMODE='$WIFI_5G_HTMODE'
FALLBACK='$WIFI_5G_FALLBACK'

log() { logger -t wifi-5g "\$@"; }

if [ ! -f /etc/config/wireless ]; then
	command -v wifi >/dev/null 2>&1 && wifi config >/dev/null 2>&1
fi
[ -f /etc/config/wireless ] || { log "未找到 /etc/config/wireless，跳过"; exit 0; }

support_160() {
	local phy="\$1"
	[ -z "\$phy" ] && return 1
	command -v iw >/dev/null 2>&1 || return 1
	iw phy "\$phy" info 2>/dev/null | grep -qE '160 MHz|80\+80 MHz' || return 1
	return 0
}

changed=0
for dev in \$(uci -q show wireless | sed -n 's/^wireless\.\([A-Za-z0-9_-]*\)=wifi-device\$/\1/p'); do
	band="\$(uci -q get wireless.\$dev.band 2>/dev/null)"
	hwmode="\$(uci -q get wireless.\$dev.hwmode 2>/dev/null)"
	is5g=0
	[ "\$band" = "5g" ] && is5g=1
	[ -z "\$band" ] && [ "\$hwmode" = "11a" ] && is5g=1
	[ "\$is5g" = "0" ] && continue

	ht="\$HTMODE"
	phy="\$(uci -q get wireless.\$dev.phy 2>/dev/null)"
	if [ -n "\$phy" ] && ! support_160 "\$phy"; then
		ht="\$FALLBACK"
		log "\$dev：未检测到 160MHz 能力，回落为 \$ht"
	fi

	uci -q set wireless.\$dev.country="\$COUNTRY"
	uci -q set wireless.\$dev.country_ie='1'
	uci -q set wireless.\$dev.channel="\$CHANNEL"
	uci -q set wireless.\$dev.htmode="\$ht"
	log "\$dev：country=\$COUNTRY channel=\$CHANNEL htmode=\$ht"
	changed=1
done

if [ "\$changed" = "1" ]; then
	uci -q commit wireless
	command -v wifi >/dev/null 2>&1 && wifi reload >/dev/null 2>&1 || true
	log "已提交 wireless 配置"
else
	log "未找到 5G radio，未做任何修改"
fi
exit 0
UCEOF
chmod +x files/etc/uci-defaults/96-wifi-5g-cn
echo "✅ uci-defaults 5G WiFi 脚本已写入"

# 5. 概览页「CPU 使用率」行：USR/SYS + 每核明细（改指 /sbin/cpuusage）
PATCH_CPUUSAGE="$(dirname "$0")/scripts/patch-luci-cpuusage.sh"
if [ -f "$PATCH_CPUUSAGE" ]; then
  PONWRT_DIR=. bash "$PATCH_CPUUSAGE" || true
else
  echo "::warning::未找到 $PATCH_CPUUSAGE，跳过概览页 CPU 使用率行定制"
fi

# 6. 固件版本后缀（概览页「固件版本」显示 作者 + 构建时间）
[ -z "$FW_BUILD_TIME" ] && FW_BUILD_TIME="$(TZ="${TZ:-Asia/Shanghai}" date '+%Y-%m-%d %H:%M')"

VER_CODE="$(sed -n 's/^CONFIG_VERSION_CODE="\(.*\)"$/\1/p' .config 2>/dev/null || true)"
if [ -n "$VER_CODE" ]; then
  DESC_BODY='%D %V %C'
else
  DESC_BODY='%D %V'
fi
[ -z "$FW_DESC_SUFFIX" ] && FW_DESC_SUFFIX="· ${FW_AUTHOR} · ${FW_BUILD_TIME}"

RELEASE_TPL="package/base-files/files/etc/openwrt_release"
OSREL_TPL="package/base-files/files/usr/lib/os-release"
FW_DESC_LINE="DISTRIB_DESCRIPTION='${DESC_BODY} ${FW_DESC_SUFFIX}'"
OSREL_LINE="OPENWRT_RELEASE=\"${DESC_BODY} ${FW_DESC_SUFFIX}\""
export FW_DESC_LINE OSREL_LINE

if [ -f "$RELEASE_TPL" ]; then
  perl -i -pe 's/^DISTRIB_DESCRIPTION=.*/$ENV{FW_DESC_LINE}/' "$RELEASE_TPL"
  echo "✅ 固件版本模板 -> $FW_DESC_LINE"
else
  echo "::warning::未找到 $RELEASE_TPL，固件版本不会带构建信息"
fi
if [ -f "$OSREL_TPL" ]; then
  perl -i -pe 's/^OPENWRT_RELEASE=.*/$ENV{OSREL_LINE}/' "$OSREL_TPL"
  echo "✅ os-release 同步 -> $OSREL_LINE"
fi

# =========================================================
# 7. 默认功能包注入（全部写进 .config，由 defconfig 统一展开）
# =========================================================
if [ ! -f .config ]; then
  echo "::warning::当前目录没有 .config，跳过默认功能包注入 (cwd=$PWD)"
else
  echo "::group::注入默认功能包"

  # --- 主题（luci-theme-argon 已内置 argon-config 设置页：PKG_PROVIDES:=luci-app-argon-config）---
  set_cfg \
    "CONFIG_PACKAGE_luci-theme-argon=y"

  # --- 概览页 / CPU 频率 / NPU / 超频界面 ---
  set_cfg \
    "CONFIG_PACKAGE_luci-app-airoha-npu=y" \
    "CONFIG_PACKAGE_luci-i18n-airoha-npu-zh-cn=y" \
    "CONFIG_PACKAGE_cpufreq=y" \
    "CONFIG_PACKAGE_luci-app-cpufreq=y"

  # --- BBR + fq 调度器 ---
  set_cfg \
    "CONFIG_PACKAGE_kmod-tcp-bbr=y" \
    "CONFIG_PACKAGE_kmod-sched=y"

  # --- QModem v3.2.0 全功能（主界面 next + 监控 + TTL 修整 + 短信转发 + QFirehose）---
  # 注意：legacy luci-app-qmodem 的 INCLUDE_* 条件符号只在选中 legacy 时存在，
  #       这里只用 next，因此驱动与工具包全部显式写 =y。
  set_cfg \
    "CONFIG_PACKAGE_luci-app-qmodem-next=y" \
    "CONFIG_PACKAGE_luci-app-qmodem-monitor=y" \
    "CONFIG_PACKAGE_luci-app-qmodem-ttlfw4=y" \
    "CONFIG_PACKAGE_qmodem=y" \
    "CONFIG_PACKAGE_qmodem-seal=y" \
    "CONFIG_PACKAGE_qmodem_monitor=y" \
    "CONFIG_PACKAGE_sms-forwarder-next=y" \
    "CONFIG_PACKAGE_qfirehose=y" \
    "CONFIG_PACKAGE_quectel-CM-5G-M=y" \
    "CONFIG_PACKAGE_modem_scan=y" \
    "CONFIG_PACKAGE_tom_modem=y" \
    "CONFIG_PACKAGE_ubus-at-daemon=y" \
    "CONFIG_PACKAGE_sms-tool_q=y"

  # --- USB 4G/5G 模组驱动栈：QMI / PPP / MT7xx / MHI ---
  set_cfg \
    "CONFIG_PACKAGE_kmod-usb-net-qmi-wwan=y" \
    "CONFIG_PACKAGE_kmod-qmi_wwan_q=y" \
    "CONFIG_PACKAGE_kmod-qmi_wwan_f=y" \
    "CONFIG_PACKAGE_kmod-qmi_wwan_s=y" \
    "CONFIG_PACKAGE_kmod-mtk-t7xx=y" \
    "CONFIG_PACKAGE_umbim=y" \
    "CONFIG_PACKAGE_kmod-usb-serial-option=y" \
    "CONFIG_PACKAGE_kmod-usb-serial-qualcomm=y" \
    "CONFIG_PACKAGE_kmod-usb-serial-wwan=y" \
    "CONFIG_PACKAGE_kmod-mhi-pci-generic=y" \
    "CONFIG_PACKAGE_kmod-mhi-wwan-ctrl=y" \
    "CONFIG_PACKAGE_kmod-mhi-wwan-mbim=y" \
    "CONFIG_PACKAGE_kmod-mhi-net=y" \
    "CONFIG_PACKAGE_pciutils=y" \
    "CONFIG_PACKAGE_rdisc6=y" \
    "CONFIG_PACKAGE_ndisc6=y" \
    "CONFIG_PACKAGE_usbutils=y" \
    "CONFIG_PACKAGE_jq=y" \
    "CONFIG_PACKAGE_bc=y" \
    "CONFIG_PACKAGE_coreutils-stat=y" \
    "CONFIG_PACKAGE_xxd=y" \
    "CONFIG_PACKAGE_terminfo=y"

  # --- SMB 开箱即用（ksmbd 内核文件服务器 + 热插拔自动共享）---
  set_cfg \
    "CONFIG_PACKAGE_ksmbd-server=y" \
    "CONFIG_PACKAGE_ksmbd-hotplug=y" \
    "CONFIG_PACKAGE_wsdd2=y" \
    "CONFIG_PACKAGE_luci-app-ksmbd=y"

  # --- 磁盘管理（分区 / 格式化 / SMART / 挂载）---
  set_cfg \
    "CONFIG_PACKAGE_luci-app-diskman=y" \
    "CONFIG_PACKAGE_kmod-usb-storage=y" \
    "CONFIG_PACKAGE_kmod-usb-storage-uas=y" \
    "CONFIG_PACKAGE_kmod-fs-ext4=y" \
    "CONFIG_PACKAGE_kmod-fs-exfat=y" \
    "CONFIG_PACKAGE_kmod-fs-vfat=y" \
    "CONFIG_PACKAGE_kmod-fs-ntfs3=y" \
    "CONFIG_PACKAGE_blkid=y" \
    "CONFIG_PACKAGE_lsblk=y"

  # --- 硬盘休眠（hd-idle）---
  set_cfg \
    "CONFIG_PACKAGE_hd-idle=y" \
    "CONFIG_PACKAGE_luci-app-hd-idle=y"

  # --- USB 打印机共享（p910nd + usblp；kmod-usb-printer 依赖 printer-support 门控包）---
  set_cfg \
    "CONFIG_PACKAGE_printer-support=y" \
    "CONFIG_PACKAGE_kmod-usb-printer=y" \
    "CONFIG_PACKAGE_p910nd=y" \
    "CONFIG_PACKAGE_luci-app-p910nd=y"

  # --- 常用运行时 ---
  set_cfg \
    "CONFIG_PACKAGE_curl=y" \
    "CONFIG_PACKAGE_ca-bundle=y"

  # --- 代理插件（可选，由 workflow 输入 proxy 决定）---
  case "$PROXY_PLUGIN" in
    passwall)
      echo "代理插件: passwall"
      set_cfg "CONFIG_PACKAGE_luci-app-passwall=y"
      ;;
    openclash)
      echo "代理插件: openclash"
      set_cfg \
        "CONFIG_PACKAGE_luci-app-openclash=y" \
        "CONFIG_PACKAGE_luci-compat=y" \
        "CONFIG_PACKAGE_bash=y" \
        "CONFIG_PACKAGE_ruby=y" \
        "CONFIG_PACKAGE_ruby-yaml=y" \
        "CONFIG_PACKAGE_unzip=y"
      ;;
    both)
      echo "代理插件: passwall + openclash"
      set_cfg "CONFIG_PACKAGE_luci-app-passwall=y"
      set_cfg \
        "CONFIG_PACKAGE_luci-app-openclash=y" \
        "CONFIG_PACKAGE_luci-compat=y" \
        "CONFIG_PACKAGE_bash=y" \
        "CONFIG_PACKAGE_ruby=y" \
        "CONFIG_PACKAGE_ruby-yaml=y" \
        "CONFIG_PACKAGE_unzip=y"
      ;;
    none|"")
      echo "代理插件: 不编译（none）"
      ;;
    *)
      echo "::warning::未知 PROXY_PLUGIN='$PROXY_PLUGIN'，按 none 处理"
      ;;
  esac

  echo "::endgroup::"
fi

# 8. EIP93 / cryptodev（默认开；由 scripts/diy-part2-crypto.sh 写入包 + 内核符号）
#    ⚠ 本脚本运行时 cwd = ponwrt 源码根，脚本自身在 $GITHUB_WORKSPACE，
#      所以必须按脚本所在目录找 scripts/，不能用相对路径 scripts/...
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CRYPTO_SH="$SCRIPT_DIR/scripts/diy-part2-crypto.sh"
#    用 -f 不用 -x：git checkout / Windows 打包会丢可执行位。
if [ -f "$CRYPTO_SH" ]; then
  # shellcheck disable=SC1090
  . "$CRYPTO_SH" || true
else
  echo "::warning::未找到 $CRYPTO_SH，跳过 EIP93 / cryptodev 注入"
fi

echo "🎉 diy-part2.sh 执行完毕 (author=$FW_AUTHOR proxy=$PROXY_PLUGIN eip93=$OPT_CRYPTO_EIP93)"
