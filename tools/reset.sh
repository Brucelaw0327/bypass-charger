#!/system/bin/sh
# ============================================================
# 自动旁路供电 —— 充电状态复位脚本
# 作用：把模块可能写过的所有充电控制节点，复位成「正常充电」默认值，
#       用于清掉卸载模块后残留的错误状态（如「未插电却显示正在充电」）。
#
# 用法（已连 adb）：
#   adb push reset.sh /data/local/tmp/
#   adb shell "su -c 'sh /data/local/tmp/reset.sh'"
#
# 安全说明：只写"默认/关闭"值，不会破坏任何东西；写不动的节点会自动跳过。
# ============================================================

echo "======================================"
echo " 充电节点复位"
echo "======================================"

reset_node() {
  _n="$1"; _v="$2"
  if [ -e "$_n" ]; then
    printf '  %-55s <- %s' "$_n" "$_v"
    if echo "$_v" > "$_n" 2>/dev/null; then
      echo "  [OK]"
    else
      echo "  [写入失败/只读]"
    fi
  fi
}

echo "--- 1. 旁路/夜间充电开关复位为 0（正常充电）---"
for n in \
  /sys/devices/platform/smart_charge/smart_night \
  /sys/devices/platform/soc/soc:smart_charge/smart_night \
  /sys/class/power_supply/battery/night_charging \
  /sys/class/power_supply/battery/night_charging_mode \
  /sys/class/qcom-battery/night_charging \
  /sys/class/qcom-battery/night_charging_mode
do
  reset_node "$n" 0
done

echo "--- 2. 充电上限复位为 100（不限制）---"
for n in \
  /sys/devices/platform/smart_charge/soc_limit \
  /sys/devices/platform/soc/soc:smart_charge/soc_limit
do
  reset_node "$n" 100
done

echo "--- 3. 已跳过 charge_control_limit / input_suspend ---"
# 这里刻意不碰 charge_control_limit：实测在部分机型（如 Redmi K50 Pro / 天玑 9000）
# 充电中写它会直接死机重启；input_suspend 同属电源路径开关，写错会断充。
# 这两类节点只在明确知道自己在做什么时才手动处理。

echo
echo "复位完成。建议重启一次，让所有节点彻底回到内核默认。"
