#!/system/bin/sh
# ============================================================
# 充电控制节点探测（只读，不写任何东西，绝对安全）
# 用途：判断某机型支持哪种充电控制（精确模式 / 兼容模式 / 不支持）
# 用法（电脑上已装 adb、手机已连上）：
#   adb push probe_charge_nodes.sh /data/local/tmp/
#   adb shell su -c 'sh /data/local/tmp/probe_charge_nodes.sh'
# 把输出全部复制发回来即可。
# ============================================================

echo "==================== 1. 机型信息 ===================="
echo "model      = $(getprop ro.product.model)"
echo "brand      = $(getprop ro.product.brand)"
echo "board      = $(getprop ro.board.platform)"
echo "hardware   = $(getprop ro.hardware)"
echo "soc        = $(getprop ro.soc.manufacturer) / $(getprop ro.soc.model)"
echo "android    = $(getprop ro.build.version.release)"
echo "miui       = $(getprop ro.mi.os.version.name)"
echo "uid        = $(id -u)"
echo "su         = $(command -v su)"

echo
echo "==================== 2. 电池现状 ===================="
for f in capacity status current_now temp voltage_now charge_type; do
  p="/sys/class/power_supply/battery/$f"
  [ -e "$p" ] && printf "%-14s = %s\n" "$f" "$(cat "$p" 2>&1)"
done

echo
echo "==================== 3. 电源供应器列表 ===================="
ls /sys/class/power_supply/ 2>&1

# 打印某个节点：路径 / 是否存在 / 值 / 权限
probe() {
  _p="$1"
  if [ -e "$_p" ]; then
    printf "存在  %-70s = %-12s (perm %s)\n" "$_p" "$(cat "$_p" 2>&1)" "$(stat -c '%a' "$_p" 2>/dev/null)"
  else
    printf "无    %s\n" "$_p"
  fi
}

echo
echo "==================== 4. 精确模式候选（有 soc_limit 才能 1-100%）===================="
probe /sys/devices/platform/smart_charge/soc_limit
probe /sys/devices/platform/soc/soc:smart_charge/soc_limit
probe /sys/class/power_supply/battery/charge_control_limit
probe /sys/class/qcom-battery/charge_control_limit
probe /sys/class/power_supply/battery/charge_control_limit_max
probe /sys/class/power_supply/battery/charging_restriction
probe /sys/class/power_supply/battery/charge_end_threshold
probe /sys/class/power_supply/battery/fg_rsoc

echo
echo "==================== 5. 兼容模式候选（smart_night / night_charging，最低 80%）===================="
probe /sys/devices/platform/smart_charge/smart_night
probe /sys/devices/platform/soc/soc:smart_charge/smart_night
probe /sys/class/power_supply/battery/night_charging
probe /sys/class/qcom-battery/night_charging
probe /sys/class/power_supply/battery/night_charging_mode

echo
echo "==================== 6. 其它充电控制节点（厂商私有，看名字猜作用）===================="
D1=/sys/devices/platform/smart_charge
D2=/sys/devices/platform/soc/soc:smart_charge
if [ -d "$D1" ]; then
  echo "-- $D1 --"
  for f in "$D1"/*; do
    [ -f "$f" ] || continue
    n=${f##*/}
    case "$n" in driver|uevent|modalias|of_node|power|subsystem|driver_override) continue ;; esac
    printf "%-20s = %s\n" "$n" "$(cat "$f" 2>&1)"
  done
fi
if [ -d "$D2" ]; then
  echo "-- $D2 --"
  for f in "$D2"/*; do
    [ -f "$f" ] || continue
    n=${f##*/}
    case "$n" in driver|uevent|modalias|of_node|power|subsystem|driver_override) continue ;; esac
    printf "%-20s = %s\n" "$n" "$(cat "$f" 2>&1)"
  done
fi

echo
echo "-- mca / charge_enable / input_suspend 等 --"
for p in \
  /sys/devices/platform/soc/soc:mca_charge_interface/charge_enable \
  /sys/devices/platform/soc/soc:mca_charge_interface/input_suspend \
  /sys/devices/platform/soc/soc:mca_charge_interface/ichg_limit \
  /sys/devices/platform/soc/soc:mca_charge_interface/iin_limit
do
  [ -e "$p" ] && printf "存在  %-60s = %s\n" "$p" "$(cat "$p" 2>&1)"
done

echo
echo "-- constant_charge_voltage / current（只报告存在性，勿手写）--"
probe /sys/class/power_supply/battery/constant_charge_voltage
probe /sys/class/power_supply/battery/constant_charge_current
probe /sys/class/power_supply/battery/constant_charge_current_max

echo
echo "==================== 7. 全局搜索：所有疑似充电控制节点 ===================="
find /sys/class/power_supply /sys/devices/platform -maxdepth 6 -type f 2>/dev/null \
  | grep -iE 'charge_control|soc_limit|charge_limit|charging_restriction|charge_end|charging_enabled|charge_enable|input_suspend|night_charging|smart_night|smart_chg|smart_fv|smart_ichg|smart_sic|constant_charge|fg_rsoc|batt_safe|charging_step' \
  | sort

echo
echo "==================== 8. 完成 ===================="
echo "请把上面所有内容完整复制发回。"
