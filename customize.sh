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

# 仅适配红米 K60 Ultra（corot / mt6985）
NODE=/sys/class/power_supply/battery/constant_charge_current
if [ ! -e "$NODE" ]; then
  _print "✗ 未找到 $NODE"
  _print "  本模块仅适配红米 K60 Ultra（corot / mt6985）"
else
  _print "✓ 控制节点：$NODE"
  _print "  停充写 0，恢复写回原限流值"
fi

# ---------- 保存限流原值，供恢复充电时写回 ----------
if [ -n "$NODE" ] && [ -e "$NODE" ]; then
  _val=$(cat "$NODE" 2>/dev/null)
  case "$_val" in ''|0|*[!0-9]*) _val=22000000 ;; esac
  echo "$_val" > "$MODPATH/resume.val" 2>/dev/null
  chmod 644 "$MODPATH/resume.val" 2>/dev/null
  _print "✓ 已记录限流原值 $_val，卸载/停用时自动恢复"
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
