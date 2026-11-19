#!/system/bin/sh
# ============================================================
# 自动旁路供电 —— 机型诊断脚本（只读，不改任何东西）
#
# 用途：一次性采集排查「未插电却显示正在充电」等问题所需的全部信息。
#
# 用法（在已连 adb 的电脑上执行，二选一）：
#   方式 A（USB/无线均可，推荐）：
#     adb push diag.sh /data/local/tmp/
#     adb shell "su -c 'sh /data/local/tmp/diag.sh'" > K80诊断.txt
#   方式 B（不想 push 文件时，直接把本脚本内容贴到 adb shell 里也行）
#
# 注意：部分 HyperOS 机型读 /sys 需要 root，务必用 su -c 包裹。
# ============================================================

echo "=============================================================="
echo " 自动旁路供电 · 诊断报告"
echo " 生成时间: $(date '+%Y-%m-%d %H:%M:%S')"
echo " 执行身份 uid=$(id -u 2>/dev/null)"
echo "=============================================================="

echo
echo "########## 1. 设备与系统 ##########"
echo "机型 model        = $(getprop ro.product.model)"
echo "设备 device       = $(getprop ro.product.device)"
echo "名称 name         = $(getprop ro.product.name)"
echo "主板 board        = $(getprop ro.board.platform)"
echo "硬件 hardware     = $(getprop ro.hardware)"
echo "SoC model         = $(getprop ro.soc.model)"
echo "SoC 厂商          = $(getprop ro.soc.manufacturer)"
echo "Android           = $(getprop ro.build.version.release)"
echo "MIUI/HyperOS      = $(getprop ro.miui.ui.version.name)"
echo "内核              = $(uname -r)"
echo "Root  KSU=$( [ -d /data/adb/ksu ] && echo yes || echo no )  Magisk=$( [ -d /data/adb/magisk ] && echo yes || echo no )  APatch=$( [ -d /data/adb/ap ] && echo yes || echo no )"

echo
echo "########## 2. 模块状态 ##########"
MOD=/data/adb/modules/bypass_charger
if [ -d "$MOD" ]; then
  echo "模块已安装"
  echo "  版本: $(grep '^version=' $MOD/module.prop 2>/dev/null)"
  echo "  --- config.sh 内容 ---"
  cat "$MOD/config.sh" 2>/dev/null
  echo "  --- node.path（模块找到的控制节点）---"
  cat "$MOD/node.path" 2>/dev/null || echo "  (无缓存)"
  echo "  --- daemon.pid ---"
  cat "$MOD/daemon.pid" 2>/dev/null || echo "  (无)"
  echo "  --- 守护进程 ---"
  ps -A -o PID,ARGS 2>/dev/null | grep -F auto_bypass | grep -v grep || echo "  (未运行)"
  echo "  --- disable 标记 ---"
  [ -f "$MOD/disable" ] && echo "  存在（模块被禁用）" || echo "  无"
  echo "  --- bypass.log 末 60 行 ---"
  tail -60 "$MOD/bypass.log" 2>/dev/null
  echo "  --- webui.log 末 20 行 ---"
  tail -20 "$MOD/webui.log" 2>/dev/null
  echo "  --- logcat bypass_charger/bypass_webui ---"
  logcat -d -s bypass_charger bypass_webui 2>/dev/null | tail -40
else
  echo "模块未安装（或不在标准路径）"
fi

echo
echo "########## 3. 电池真实状态 ##########"
B=/sys/class/power_supply/battery
echo "capacity       = $(cat $B/capacity 2>&1)"
echo "status         = $(cat $B/status 2>&1)"
echo "current_now    = $(cat $B/current_now 2>&1)"
echo "temp           = $(cat $B/temp 2>&1)"
echo "voltage_now    = $(cat $B/voltage_now 2>&1)"
echo "charge_type    = $(cat $B/charge_type 2>&1)"
echo "charge_counter = $(cat $B/charge_counter 2>&1)"
echo "health         = $(cat $B/health 2>&1)"
echo "usb/online     = $(cat /sys/class/power_supply/usb/online 2>&1)"
echo "usb/type       = $(cat /sys/class/power_supply/usb/type 2>&1)"
echo "wireless/online= $(cat /sys/class/power_supply/wireless/online 2>&1)"

echo
echo "########## 4. 充电控制节点全面探测 ##########"
echo "  --- 搜 *night* ---"
find /sys -name '*night*' 2>/dev/null | head -30
echo "  --- 搜 *soc_limit* ---"
find /sys -name '*soc_limit*' 2>/dev/null | head -10
echo "  --- 搜 *charge_control* ---"
find /sys -name '*charge_control*' 2>/dev/null | head -20
echo "  --- 搜 smart_charge 目录 ---"
find /sys -name 'smart_charge' -type d 2>/dev/null | head -10
echo "  --- 搜 input_suspend / stop_charging / charging_enabled ---"
find /sys \( -name 'input_suspend' -o -name 'stop_charging' -o -name 'charging_enabled' \) 2>/dev/null | head -10

echo
echo "########## 5. 已知节点当前值 ##########"
for p in \
  /sys/devices/platform/smart_charge/smart_night \
  /sys/devices/platform/soc/soc:smart_charge/smart_night \
  /sys/class/power_supply/battery/night_charging \
  /sys/class/power_supply/battery/night_charging_mode \
  /sys/class/qcom-battery/night_charging \
  /sys/class/qcom-battery/night_charging_mode \
  /sys/devices/platform/smart_charge/soc_limit \
  /sys/devices/platform/soc/soc:smart_charge/soc_limit
do
  if [ -e "$p" ]; then
    printf '  %-58s = %s\n' "$p" "$(cat "$p" 2>&1)"
  fi
done

echo "  --- charge_control_limit / _max ---"
find /sys -name 'charge_control_limit' 2>/dev/null | while read c; do
  printf '  %-50s = %-6s (max=%s)\n' "$c" "$(cat "$c" 2>&1)" "$(cat "${c}_max" 2>&1)"
done

echo
echo "########## 6. 电源供应器目录全量属性 ##########"
for PSD in /sys/class/power_supply/battery /sys/class/power_supply/usb /sys/class/power_supply/wireless /sys/class/qcom-battery; do
  if [ -d "$PSD" ]; then
    echo "  --- $PSD ---"
    for f in "$PSD"/*; do
      [ -f "$f" ] && printf '    %-22s = %s\n' "$(basename "$f")" "$(cat "$f" 2>&1)"
    done
  fi
done

echo
echo "########## 7. 系统视角充电状态 (dumpsys battery) ##########"
dumpsys battery 2>/dev/null

echo
echo "########## 8. 充电相关系统属性 ##########"
getprop 2>/dev/null | grep -iE 'charg|batter|power|supply' | head -60

echo
echo "=============================================================="
echo " 报告结束"
echo "=============================================================="
