#!/bin/bash
# ================================================================
# diy-part1.sh —— 拉取/修补第三方插件（feeds 安装之后、加载 .config 之前）
#   运行目录: ponwrt 源码根目录
#   1) luci-app-airoha-npu：克隆到 package/custom + po 改名 airoha-npu.po
#   2) QModem v3.2.0：由 feeds 提供（workflow 在 feeds.conf.default 追加
#      src-git qmodem https://github.com/FUjr/QModem.git;v3.2.0），
#      这里只做存在性检查 + 修补 ndisc6 失效的下载源
#   3) 重建包索引 (tmp/.packageinfo) 并校验关键包全部进入索引
# ================================================================
set -uo pipefail

PKG_DIR="package/custom"
mkdir -p "$PKG_DIR"

clone() {  # clone <url> <dir> [branch]
  local url="$1" dir="$2" br="${3:-}"
  [ -f "$dir/Makefile" ] && { echo "已存在，跳过: $dir"; return 0; }
  rm -rf "$dir"
  echo "--- git clone $url -> $dir (${br:-default}) ---"
  if [ -n "$br" ]; then
    git clone --depth 1 -b "$br" "$url" "$dir" 2>&1 | tail -3
  else
    git clone --depth 1 "$url" "$dir" 2>&1 | tail -3
  fi
  if [ -f "$dir/Makefile" ]; then
    echo "✅ 克隆成功: $dir"
    return 0
  fi
  echo "::error::克隆失败: $url"
  return 1
}

# =========================================================
# 1. luci-app-airoha-npu —— Airoha SoC 状态页
#    （NPU 卸载 / CPU 频率与调频 / Frame Engine / PPE 流表 / devmem 超频）
#    目录名决定包名（luci.mk: PKG_NAME ?= $(notdir ${CURDIR})），必须是 luci-app-airoha-npu
# =========================================================
if ! clone https://github.com/luanmuc/luci-app-airoha-npu "$PKG_DIR/luci-app-airoha-npu" main; then
  echo "::error::luci-app-airoha-npu 拉取失败，后续 defconfig 会静默剔除该包"
  exit 1
fi
if [ ! -f "$PKG_DIR/luci-app-airoha-npu/Makefile" ]; then
  echo "::error::$PKG_DIR/luci-app-airoha-npu/Makefile 不存在，包无法被索引"
  exit 1
fi
echo "   版本: $(grep -m1 '^PKG_VERSION' "$PKG_DIR/luci-app-airoha-npu/Makefile" 2>/dev/null)"

# po 必须改名 airoha-npu.po：luci.mk 按 po 主名生成 lmo，运行时按
# LUCI_BASENAME(=airoha-npu) 查找，不改名则中文不生效。
PODIR="$PKG_DIR/luci-app-airoha-npu/po"
if [ -f "$PODIR/zh_Hans/luci-app-airoha-npu.po" ]; then
  grep -q '^"Language:' "$PODIR/zh_Hans/luci-app-airoha-npu.po" || \
    sed -i 's/^msgstr ""$/msgstr ""\n"Language: zh_Hans\\n"/' "$PODIR/zh_Hans/luci-app-airoha-npu.po"
  mv "$PODIR/zh_Hans/luci-app-airoha-npu.po" "$PODIR/zh_Hans/airoha-npu.po"
  echo "✅ po 改名: zh_Hans/luci-app-airoha-npu.po -> airoha-npu.po"
fi
if [ -f "$PODIR/es/luci-app-airoha-npu.po" ]; then
  mv "$PODIR/es/luci-app-airoha-npu.po" "$PODIR/es/airoha-npu.po"
fi
echo "   po/zh_Hans: $(ls -1 "$PODIR/zh_Hans/" 2>/dev/null | tr '\n' ' ')"

# =========================================================
# 2. QModem v3.2.0（feeds/qmodem，由 workflow 在 feeds.conf.default 追加）
# =========================================================
if [ ! -d feeds/qmodem ]; then
  echo "::error::feeds/qmodem 不存在 —— workflow 的 Update & install feeds 步骤没有追加 qmodem feed？"
  exit 1
fi
if [ ! -d package/feeds/qmodem ] || [ -z "$(ls -A package/feeds/qmodem 2>/dev/null)" ]; then
  echo "::error::QModem 包未被 feeds install 安装（package/feeds/qmodem 不存在或为空）"
  echo "  检查 feeds.conf.default 是否含 'src-git qmodem https://github.com/FUjr/QModem.git;v3.2.0'，"
  echo "  以及 ./scripts/feeds update -a / install -a 是否成功。"
  exit 1
fi
for p in qmodem luci-app-qmodem-next luci-app-qmodem-ttlfw4 luci-app-qmodem-monitor qfirehose; do
  if [ ! -e "package/feeds/qmodem/$p/Makefile" ]; then
    echo "::error::QModem 包 $p 未出现在 package/feeds/qmodem/$p（feeds install 结果不完整）"
    ls -1 package/feeds/qmodem 2>/dev/null | sed 's/^/    /'
    exit 1
  fi
done
echo "✅ QModem feed 已安装: $(ls -1 package/feeds/qmodem 2>/dev/null | tr '\n' ' ' | cut -c1-300)"

# ndisc6 1.0.2 原下载源 http://www.remlab.net/files/ndisc6 已失效（HTTPS 410 Gone），
# make download 会失败；换到 OpenWrt 官方镜像（文件 MD5 与 Makefile 中一致）。
ND_MK="feeds/qmodem/application/ndisc6/Makefile"
if [ -f "$ND_MK" ] && grep -q 'www.remlab.net/files/ndisc6' "$ND_MK"; then
  sed -i 's#^PKG_SOURCE_URL:=.*#PKG_SOURCE_URL:=https://mirror2.openwrt.org/sources#' "$ND_MK"
  echo "✅ ndisc6 下载源已修正 -> https://mirror2.openwrt.org/sources"
  rm -f dl/ndisc6-1.0.2.tar.bz2
fi
if [ -f "$ND_MK" ]; then
  echo "   ndisc6: $(grep -E '^PKG_(SOURCE_URL|MD5SUM)' "$ND_MK" | tr '\n' ' ')"
fi

# QModem 的 luci 包在 feeds 根目录下两层（luci/luci-app-xxx），依赖
# $(TOPDIR)/feeds/luci/luci.mk 与 ../../version.mk；确认 luci.mk 存在
[ -f feeds/luci/luci.mk ] || { echo "::error::feeds/luci/luci.mk 缺失，luci 包无法解析"; exit 1; }

# =========================================================
# 3. 重建包索引（tmp/.packageinfo 是判据）
# =========================================================
if [ -n "$(ls -A "$PKG_DIR" 2>/dev/null)" ] || [ -d feeds/qmodem ]; then
  rm -f tmp/.packageinfo tmp/.targetinfo
  rm -f tmp/info/.scan-packageinfo.stamp tmp/info/.scan-targetinfo.stamp
  rm -f tmp/info/.files* 2>/dev/null
  rm -f tmp/.config-package.in tmp/.config-target.in
  find "$PKG_DIR" -type f -exec touch {} + 2>/dev/null || true
  echo ">>> make prepare-tmpinfo（重新扫描 package/ 树）"
  make prepare-tmpinfo OPENWRT_BUILD= V=s 2>&1 | tail -60
  if [ "${PIPESTATUS[0]}" -ne 0 ]; then
    echo "::error::prepare-tmpinfo 执行失败，索引不会更新（见上方输出）"
    exit 1
  fi
  echo "tmp/.packageinfo 包总数: $(grep -c '^Package: ' tmp/.packageinfo 2>/dev/null || echo 0)"

  echo "=========================================="
  echo "包索引校验（判据：tmp/.packageinfo）"
  echo "=========================================="
  # 按 Source 反查真实包名（KernelPackage 会生成 kmod-* 包名）
  pkg_by_source() {
    awk -v src="$1" '
      /^Package: / { p = $2 }
      /^Source: /  { if ($2 == src && p != "") printf "%s ", p }
    ' tmp/.packageinfo 2>/dev/null
  }

  # 自定义包：目录名 → 索引包名（luci-app-airoha-npu 目录名即包名）
  for d in "$PKG_DIR"/*; do
    [ -d "$d" ] || continue
    n=$(basename "$d")
    if grep -qx "Package: $n" tmp/.packageinfo 2>/dev/null; then
      echo "  ✅ $n"
    else
      real="$(pkg_by_source "$d")"
      if [ -n "$real" ]; then
        echo "  ✅ $n → $(echo $real | cut -d' ' -f1-3)"
      else
        echo "::error::$n 未进入 tmp/.packageinfo"
        for f in "logs/package/$n/dump.txt" "logs/package/custom/$n/dump.txt"; do
          [ -f "$f" ] && { echo "===== $f ====="; tail -25 "$f"; }
        done
        exit 1
      fi
    fi
  done

  # 必装第三方包必须进入索引，否则 defconfig 会把 .config 里的 =y 静默剔除
  REQUIRED="luci-app-airoha-npu \
    qmodem luci-app-qmodem-next luci-app-qmodem-ttlfw4 luci-app-qmodem-monitor \
    sms-forwarder-next qfirehose qmodem-seal quectel-CM-5G-M modem_scan \
    ubus-at-daemon tom_modem sms-tool_q qmodem_monitor \
    kmod-qmi_wwan_q kmod-qmi_wwan_f kmod-qmi_wwan_s kmod-pcie_mhi ndisc6"
  HARD_MISS=""
  for r in $REQUIRED; do
    grep -qx "Package: $r" tmp/.packageinfo 2>/dev/null || HARD_MISS="$HARD_MISS $r"
  done
  if [ -n "$HARD_MISS" ]; then
    echo "::error::以下必装包未进入 tmp/.packageinfo，defconfig 会把 .config 里的 =y 静默剔除:$HARD_MISS"
    echo "  提示：feeds/qmodem 下的包由 scripts/feeds install -a 软链到 package/feeds/qmodem；"
    echo "        检查 feeds.conf.default 是否含 qmodem feed、feeds update/install 是否成功。"
    for r in $HARD_MISS; do
      echo "  -- $r: $(grep -rn "PKG_NAME:=$r\|KernelPackage/$r" feeds/qmodem 2>/dev/null | head -1)"
    done
    exit 1
  fi
  echo "✅ 全部必装第三方包已进入索引"
fi

echo "🎉 diy-part1.sh 执行完毕"
