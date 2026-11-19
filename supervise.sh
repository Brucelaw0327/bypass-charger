#!/system/bin/sh
# supervise.sh —— 守护进程看护：auto_bypass.sh 意外退出后自动重启
#
# 为什么需要它：守护进程虽然是一个 while 死循环，但仍可能被
# 内核 OOM 杀掉、或遇到意外信号退出；有看护后能在 3 秒内自动拉起。
#
# 退出条件（都不再重启）：
#   1. 模块被 KernelSU 禁用（$MODDIR/disable 存在）
#   2. 用户手动 stop（$MODDIR/.stop 存在，由 webui.sh stop 写入、start 清除）
#   3. 守护进程报告致命错误（退出码 1：本机型找不到充电控制节点）
#      —— 这种情况重启多少次都没用，只会空转烧电，故直接放弃并记日志。

MODDIR=${0%/*}
LOCK="$MODDIR/.supervise.lock"
LOG="$MODDIR/bypass.log"
WATCH_LOCK="/data/adb/bypass_charger/.watch.lock"
WATCH_PID=""

slog() {
  echo "$(date '+%m-%d %H:%M:%S') [W] $*" >> "$LOG" 2>/dev/null
}

# 递归杀掉整棵进程树。watch.sh 是 logcat 管道的父进程，
# 只杀主进程会把 logcat 和 while 子 shell 留成孤儿（实测 PPID=1 还赖着不走）。
kill_tree() {
  for _c in $(pgrep -P "$1" 2>/dev/null); do
    kill_tree "$_c"
  done
  kill -9 "$1" 2>/dev/null
}

# 停掉插拔监听器：按锁文件里的 pid 认（校验 cmdline 防 pid 复用），再兜底杀自己记录的子进程
kill_watch() {
  _wp=""
  [ -f "$WATCH_LOCK/pid" ] && { _wp=""; read -r _wp 2>/dev/null < "$WATCH_LOCK/pid"; }
  case "$_wp" in
    ''|*[!0-9]*) ;;
    *)
      case "$(tr '\0' ' ' < "/proc/$_wp/cmdline" 2>/dev/null)" in
        *watch.sh*) kill_tree "$_wp" ;;
      esac
      ;;
  esac
  [ -n "$WATCH_PID" ] && kill_tree "$WATCH_PID"
  WATCH_PID=""
  rm -rf "$WATCH_LOCK" 2>/dev/null
}

# 单实例：mkdir 原子锁 + /proc cmdline 校验（光看 pid 会被复用骗到）
if ! mkdir "$LOCK" 2>/dev/null; then
  _op=""; read -r _op 2>/dev/null < "$LOCK/pid"
  if [ -n "$_op" ] && [ -r "/proc/$_op/cmdline" ]; then
    case "$(tr '\0' ' ' < "/proc/$_op/cmdline" 2>/dev/null)" in
      *supervise.sh*) exit 0 ;;
    esac
  fi
  rm -rf "$LOCK" 2>/dev/null
  mkdir "$LOCK" 2>/dev/null || exit 0
fi
echo $$ > "$LOCK/pid" 2>/dev/null
trap 'kill_watch; rm -rf "$LOCK" 2>/dev/null' EXIT

FAST=0          # 连续「秒退」次数，用来做退避，避免看护把电池烧在这上面
while :; do
  # 被禁用 / 手动停止 → 看护退出，不再拉起守护
  [ -f "$MODDIR/disable" ] && break
  [ -f "$MODDIR/.stop" ] && break

  # 清掉上一轮/遗留的监听器，保证同一时刻只有一个（顺手清掉它留下的锁目录）
  kill_watch

  # 启动插拔监听器（后台），与本次守护同生命周期
  sh "$MODDIR/watch.sh" >/dev/null 2>&1 &
  WATCH_PID=$!

  # 运行守护（前台）
  T0=$(date +%s)
  sh "$MODDIR/auto_bypass.sh" >/dev/null 2>&1
  RC=$?
  T1=$(date +%s)
  DUR=$((T1 - T0))

  # 守护退出后，强杀监听器（它在 logcat 管道里会屏蔽 TERM，只能用 -9）
  kill_watch

  # 退出码 1 = 找不到控制节点（本机型不支持），重启无意义
  if [ "$RC" = "1" ]; then
    slog "看护：守护进程启动失败（未找到充电控制节点），停止自动重启"
    break
  fi

  # 退避：正常退出（如模块被停用前的短暂退出）3 秒后重启；
  # 若连续秒退，逐步拉长到 60 秒，避免 3 秒一次的死循环空转
  if [ "$DUR" -lt 15 ]; then
    FAST=$((FAST + 1))
  else
    FAST=0
  fi
  NAP=3
  [ "$FAST" -gt 3 ] && NAP=$((FAST * 5))
  [ "$NAP" -gt 60 ] && NAP=60
  sleep "$NAP"
done
