SKIPUNZIP=0

# 打印到安装日志（Magisk/KernelSU 都支持 ui_print）
_print() {
  if type ui_print >/dev/null 2>&1; then ui_print "$@"; else echo "$@"; fi
}

# 作者 / 原作者 / 项目主页由 module.prop 的 author、description 提供，
# 安装器（KSU/Magisk）会自动打印，这里不再重复输出。
set_perm_recursive() {
  chown -R $2:$3 $1 2>/dev/null
  chmod -R $4 $1 2>/dev/null
}

# 模块主体
set_perm_recursive $MODPATH 0 0 0755

# 可执行脚本
for f in auto_bypass.sh service.sh webui.sh supervise.sh watch.sh uninstall.sh; do
  [ -f "$MODPATH/$f" ] && chmod 0755 "$MODPATH/$f"
done

# WebUI 静态资源需要可读
[ -d "$MODPATH/webroot" ] && chmod -R 0755 "$MODPATH/webroot"

# ---------- 安装时探测机型模式，打印到安装日志 ----------
_print "──────────────────────────────"
_print "自动旁路供电 · 机型适配检测"

NODE=""
for _p in \
  /sys/devices/platform/smart_charge/smart_night \
  /sys/devices/platform/*/smart_night \
  /sys/devices/platform/*/*/smart_night \
  /sys/class/power_supply/*/smart_night \
  /sys/class/power_supply/*/night_charging \
  /sys/class/qcom-battery/night_charging
do
  for _f in $_p; do
    [ -e "$_f" ] && { NODE="$_f"; break 2; }
  done
done
[ -z "$NODE" ] && NODE=$(find /sys/devices -maxdepth 10 \( -name smart_night -o -name night_charging \) -type f 2>/dev/null | head -1)

if [ -z "$NODE" ]; then
  _print "✗ 未找到 smart_night / night_charging 节点，本机型可能不支持"
  _print "  手动确认：su -c 'find /sys/devices -maxdepth 10 -name night_charging'"
else
  _print "✓ 控制节点：$NODE"
  _d=$(dirname "$NODE")
  if [ -e "$_d/soc_limit" ]; then
    _print "✓ 检测到 soc_limit → 【精确模式】"
    _print "  充电阈值 1-100% 全部可用"
  else
    _print "✓ 未检测到 soc_limit → 【兼容模式】"
    _print "  充电阈值最低 80%（厂商夜间充电上限）"
    case "$NODE" in
      *night_charging) _print "  控制节点为 night_charging（MTK / 老 MIUI 机型）" ;;
    esac
  fi
fi

# ---------- 保存节点原始值/权限，供卸载时还原 ----------
# 只在首次安装时记录一次（更新时已存在则跳过），确保记录的是系统出厂默认值，
# 而不是模块自己写进去的值。
DATA_DIR=/data/adb/bypass_charger
ORIG_ENV="$DATA_DIR/orig.env"
if [ -n "$NODE" ] && [ ! -f "$ORIG_ENV" ]; then
  mkdir -p "$DATA_DIR" 2>/dev/null
  _val=$(cat "$NODE" 2>/dev/null)
  _mode=$(stat -c '%a' "$NODE" 2>/dev/null)
  [ -z "$_val" ] && _val=0
  [ -z "$_mode" ] && _mode=644
  # 精确模式还要记录 soc_limit 原始值，卸载时一并还原
  _soc_dir=$(dirname "$NODE")
  if [ -e "$_soc_dir/soc_limit" ]; then
    _soc_file="$_soc_dir/soc_limit"
    _soc_val=$(cat "$_soc_file" 2>/dev/null)
    printf 'ORIG_NODE=%s\nORIG_NIGHT_VAL=%s\nORIG_NIGHT_MODE=%s\nORIG_SOC_FILE=%s\nORIG_SOC_VAL=%s\n' \
      "$NODE" "$_val" "$_mode" "$_soc_file" "$_soc_val" > "$ORIG_ENV" 2>/dev/null
  else
    printf 'ORIG_NODE=%s\nORIG_NIGHT_VAL=%s\nORIG_NIGHT_MODE=%s\n' \
      "$NODE" "$_val" "$_mode" > "$ORIG_ENV" 2>/dev/null
  fi
  _print "✓ 已记录节点原始值，卸载时自动还原"
fi

# MTK（mt6985）：night_charging 是空壳，模块真正停充靠 constant_charge_current。
# 单独记录它的原始值（老版本 orig.env 没有这两行，这里补上，供卸载还原）。
if [ -n "$NODE" ] && [ "$(getprop ro.board.platform 2>/dev/null)" = "mt6985" ]; then
  _aux_file="$(dirname "$NODE")/constant_charge_current"
  if [ -e "$_aux_file" ] && ! grep -q '^ORIG_AUX_FILE=' "$ORIG_ENV" 2>/dev/null; then
    _aux_val=$(cat "$_aux_file" 2>/dev/null)
    case "$_aux_val" in ''|0|*[!0-9]*) _aux_val=22000000 ;; esac
    printf 'ORIG_AUX_FILE=%s\nORIG_AUX_VAL=%s\n' "$_aux_file" "$_aux_val" >> "$ORIG_ENV" 2>/dev/null
    _print "✓ MTK 辅助节点：$_aux_file（原始值 $_aux_val）"
  fi
fi

# ---------- 配置迁移到模块目录外（更新时不会被清空）----------
# 配置统一放在 /data/adb/bypass_charger/config.sh。管理器更新只替换模块目录，
# 不会碰这里，所以阈值、定时等设置都能完整保留。
CONF_DIR="/data/adb/bypass_charger"
OLD_CONF="/data/adb/modules/bypass_charger/config.sh"
if [ ! -f "$CONF_DIR/config.sh" ] && [ -f "$OLD_CONF" ]; then
  mkdir -p "$CONF_DIR" 2>/dev/null
  cp "$OLD_CONF" "$CONF_DIR/config.sh" 2>/dev/null
  chmod 666 "$CONF_DIR/config.sh" 2>/dev/null
  _print "✓ 已迁移并保留你之前的阈值/定时配置"
elif [ -f "$CONF_DIR/config.sh" ]; then
  _print "✓ 已保留现有配置（更新不影响）"
else
  _print "✓ 首次安装，将使用默认阈值（80% 停 / 75% 恢复）"
fi

# ==================== 升级后立即生效（不依赖重启替换）====================
# KSU 的 modules_update → modules 替换只在「完整重启」后发生；没重启（或替换异常）
# 时新代码不会生效，表现为「升级了但没变化，得卸载重装才行」。
# 这里在升级安装时直接：杀旧进程树 → 清运行标记/锁 → 铺新代码到 modules → 立即拉起。
# 首次安装（无旧目录）跳过，交给重启后的 service.sh 启动。
OLD_DIR=/data/adb/modules/bypass_charger
if [ -f "$OLD_DIR/module.prop" ]; then
  _print "──────────────────────────────"
  _print "检测到旧版本，执行「升级后立即生效」"

  # 1. 杀旧进程树（公共函数在 common.sh：daemon_pid / kill_tree / sweep_logcat）
  . "$MODPATH/common.sh"
  _dp=$(daemon_pid)
  [ -n "$_dp" ] && kill "$_dp" 2>/dev/null
  for L in "$OLD_DIR/.supervise.lock" /data/adb/bypass_charger/.watch.lock; do
    if [ -f "$L/pid" ]; then
      _p=$(cat "$L/pid" 2>/dev/null)
      [ -n "$_p" ] && kill_tree "$_p"
    fi
  done
  sweep_logcat
  sleep 1

  # 2. 清运行标记与锁（.stop 会阻止看护拉起，必须清）
  rm -f "$OLD_DIR/.stop" "$OLD_DIR/daemon.pid"
  rm -rf "$OLD_DIR/.lock" "$OLD_DIR/.supervise.lock" /data/adb/bypass_charger/.watch.lock

  # 3. 把新代码铺到 modules 目录（先杀后铺，避免覆盖正在运行的脚本）
  cp -a "$MODPATH/." "$OLD_DIR/"

  # 4. 立即拉起看护进程（后台，脱离安装器；supervise 会再拉起守护与监听）
  nohup sh "$OLD_DIR/supervise.sh" >/dev/null 2>&1 &
  _print "✓ 已用新版本重启守护进程（无需重启手机）"
fi

_print "──────────────────────────────"
