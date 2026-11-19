#!/system/bin/sh
# ============================================================
# 公共函数：充电控制节点写操作的串行化锁
#
# auto_bypass.sh（守护进程）与 webui.sh（KsuWebUI 后端）共用本文件，
# 确保它们写 soc_limit / smart_night 时拿的是同一把 flock 锁，
# 从根上杜绝两者并发写触发厂商充电驱动内核死锁。
#
# 死锁教训（2026-11-10）：测试脚本与守护进程并发写 soc_limit，
# 导致厂商充电驱动内部死锁，守护进程卡在 D 状态、杀不掉、插电不充。
# flock 串行化后，同一时刻只有一个进程在写节点。
# flock 用 -n 非阻塞：拿不到锁就立即放弃本次写入（守护进程下一轮巡检重试），
# 绝不阻塞等待，避免任何进程因等锁而卡死。
# 注意：Android（toybox）的 flock 不支持 -w 超时，故必须用 -n。
# ============================================================

MODULE_DIR="${MODULE_DIR:-/data/adb/modules/bypass_charger}"
NODE_LOCK="$MODULE_DIR/.node_lock"

# $1=节点路径 $2=待写值
# 返回 0 成功 / 非0 失败（节点不存在 或 拿锁失败 或 写失败）
write_node() {
  [ -z "$1" ] && return 1
  [ ! -e "$1" ] && return 1
  (
    flock -n 9 || return 1
    echo "$2" > "$1" 2>/dev/null
  ) 9>"$NODE_LOCK"
}

# 找守护进程 pid：先看 daemon.pid，再用单实例锁里的 pid 兜底
# （锁里的 pid 只有持有者自己会删；旧实例的 cleanup 误删 daemon.pid 时靠它兜住）
# 成功 echo pid 并返回 0，找不到返回 1
daemon_pid() {
  for _f in "$MODULE_DIR/daemon.pid" "$MODULE_DIR/.lock/pid"; do
    [ -f "$_f" ] || continue
    _p=""; read -r _p 2>/dev/null < "$_f"
    case "$_p" in ''|*[!0-9]*) continue ;; esac
    [ -r "/proc/$_p/cmdline" ] || continue
    case "$(tr '\0' ' ' 2>/dev/null < "/proc/$_p/cmdline")" in
      *auto_bypass.sh*) echo "$_p"; return 0 ;;
    esac
  done
  return 1
}

# ============================================================
# 进程树清理
#
# watch.sh 是 `logcat | while read` 管道的父进程，只 kill 主进程会把
# logcat 和 while 子 shell 留成 PPID=1 的孤儿（实测赖着不走、继续占 CPU 和锁），
# 所以停监听必须整棵树一起杀。
# ============================================================

# $1=进程 PID，递归杀掉它的所有子孙后再杀它自己
kill_tree() {
  for _c in $(pgrep -P "$1" 2>/dev/null); do
    kill_tree "$_c"
  done
  kill -9 "$1" 2>/dev/null
}

# 清理监听器留下的 logcat 孤儿：watch 主进程被 -9 后，管道里的 logcat 会孤儿化，
# 杀掉它之后，读它输出的子 shell 会收到 EOF 自行退出。
# 只认 argv 为 logcat -b events -s battery_status:I 的进程，避免误杀别的 shell。
sweep_logcat() {
  for _p in $(pgrep -f "battery_status:I" 2>/dev/null); do
    case "$_p" in ''|*[!0-9]*) continue ;; esac
    case "$(tr '\0' ' ' 2>/dev/null < "/proc/$_p/cmdline")" in
      "logcat -b events -s battery_status:I"*) kill_tree "$_p" ;;
      "/system/bin/logcat -b events -s battery_status:I"*) kill_tree "$_p" ;;
    esac
  done
}
