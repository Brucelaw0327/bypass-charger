# 自动旁路供电 · 红米 K60 Ultra 专用

基于 [QiZhi-yi/bypass-charger](https://github.com/QiZhi-yi/bypass-charger) v10.3.7 精简的**单机型**分支：
只适配 **红米 K60 Ultra（corot / 天玑 9200+ / mt6985 / HyperOS 3.0 / Android 16）**，其他机型不支持，也不做兼容。

## 为什么需要单独适配

这台机器的 `night_charging` 是**空壳**：

```
echo 1 > /sys/class/power_supply/battery/night_charging
# 回读 1，但 dmesg：[XMCHG_PDM] bypass_support=1, ..., night_charging=1, night_chg_en=0
# 电流 4.3A → 5.5A，纹丝不动
```

真正能停充的是 `constant_charge_current`：

| 写入值 | 结果（实测 70~80% 充电中） |
|---|---|
| `0` | 电池电流 3.5A → ~0（适配器直供整机，电池不充不放） |
| `22000000` | 立刻恢复 3A 充电 |

其他节点实测结论：`smart_chg` 只接受单功能位（写 1 开启、其它值清零），`disable` 无效，
`input_suspend=1` 是切断输入（电池放电）而非旁路，均未采用。

## 实测记录（2026-12-02）

- 78% → 80% 快充（峰值 8.5A），到 80% 电流归 0，持续 12 秒无回弹
- 拔电：限流自动写回原值，`night_charging` 清零
- 重启：开机自动接管，80% 再次停充
- 重装模块：守护单实例重启，旁路立即恢复

## 用法

- 默认 **80% 停充 / 75% 恢复**（5% 滞回），可在 WebUI 或 `/data/adb/bypass_charger/config.sh` 改
- 停充后电池不充不放，插着电也维持在设定电量
- 卸载或关闭模块会自动把 `constant_charge_current` 写回原值

## 文件

```
module.prop       模块信息
customize.sh      安装：探测节点、记录限流原值
service.sh        开机启动
supervise.sh      看护（守护退出 5 秒内拉起）
watch.sh          插拔监听（logcat battery_status 事件）
auto_bypass.sh    守护主循环（80% 停 / 75% 恢复）
webui.sh          KsuWebUI 后端
uninstall.sh      卸载：恢复限流原值、清理数据
common.sh         共用函数（flock 串行写节点）
webroot/          WebUI 单页
```

## 许可

沿用上游（见 LICENSE / NOTICE）。原作者：酷安@柳下惠77；上游重构：爱哭的小女孩龍。
