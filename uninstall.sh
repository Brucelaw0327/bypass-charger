#!/system/bin/sh
# ============================================================
# 卸载清理：还原充电节点原始值/权限，删除配置与运行数据
# ============================================================

# 管理器用绝对路径调用；兼容手工相对路径调用的情况
case "$0" in
  */*) MODDIR=${0%/*} ;;
  *)   MODDIR=/data/adb/modules/bypass_charger ;;
esac
MODULE_DIR="$MODDIR"
# 充电控制节点写操作的串行化锁（与守护进程共用，杜绝并发写死锁）
. "$MODDIR/common.sh"
DATA=/data/adb/bypass_charger

# 0. 先停看护与监听器（-9 立即生效，避免它们再把守护拉起）
#    注意要杀整棵进程树：watch.sh 是 logcat 管道的父进程，只杀主进程会留下孤儿。
#    kill_tree / sweep_logcat 定义在 common.sh（上面已 source）
: > "$MODDIR/.stop" 2>/dev/null
SLOCK="$MODDIR/.supervise.lock"
if [ -f "$SLOCK/pid" ]; then
  SPID=""; read -r SPID 2>/dev/null < "$SLOCK/pid"
  [ -n "$SPID" ] && kill_tree "$SPID"
fi
WLOCK="$DATA/.watch.lock"
if [ -f "$WLOCK/pid" ]; then
  WPID=""; read -r WPID 2>/dev/null < "$WLOCK/pid"
  [ -n "$WPID" ] && kill_tree "$WPID"
fi
rm -rf "$SLOCK" "$WLOCK" 2>/dev/null
sweep_logcat

# 1. 停止守护进程并确认真的退出，否则它会继续写节点、把下面的还原值覆盖回去
PIDFILE="$MODDIR/daemon.pid"
PID=$(cat "$PIDFILE" 2>/dev/null)
if [ -n "$PID" ]; then
  kill "$PID" 2>/dev/null
  i=0
  while [ -d "/proc/$PID" ] && [ "$i" -lt 15 ]; do
    sleep 0.2; i=$((i + 1))
  done
  [ -d "/proc/$PID" ] && kill -9 "$PID" 2>/dev/null
  sleep 0.5
fi

# 2. 恢复充电：把 constant_charge_current 写回原值
#    本机实际会写 0 停充，卸载时必须放开，否则设备永远充不进电。
NODE=/sys/class/power_supply/battery/constant_charge_current
RESUME=$(cat "$MODDIR/resume.val" 2>/dev/null)
case "$RESUME" in ''|0|*[!0-9]*) RESUME=22000000 ;; esac
if [ -e "$NODE" ]; then
  chmod 0660 "$NODE" 2>/dev/null
  write_node "$NODE" "$RESUME"
  chmod 0660 "$NODE" 2>/dev/null
  echo "- 已恢复 $NODE = $RESUME"
else
  echo "- 未找到 $NODE，跳过恢复"
fi

# 老版本装过 night_charging 的，顺手清掉标记
NIGHT=/sys/class/power_supply/battery/night_charging
[ -e "$NIGHT" ] && write_node "$NIGHT" 0

# 4. 删除配置与运行数据
rm -rf "$DATA"
echo "- 配置与运行数据已删除"
