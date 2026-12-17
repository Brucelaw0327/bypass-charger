# 充电限流 · 红米 K60 Ultra 专用

基于 [QiZhi-yi/bypass-charger](https://github.com/QiZhi-yi/bypass-charger) 精简的单机型模块，
只适配 **红米 K60 Ultra（corot / 天玑 9200+ / mt6985 / HyperOS 3.0 / 4.0，Android 16 / 17）**。

- HyperOS 3.0.305.0.WMLCNXM（Android 16）：已实测
- HyperOS 4.0.3.0.XMLCNXM（Android 17）：已实测，控制节点与限流行为一致

**它不是旁路充电。** 这台机器的固件没有提供「断开电池、只由适配器供电」的接口（下面有实测证据），
模块能做的是：**电量到阈值后，把「电池充电电流」压到硬件下限 300mA**，用于热点这类长期插电的场景降低充电发热。

## 行为

| 状态 | 系统供电 | 电池 |
|---|---|---|
| 插电、电量 < 阈值（默认 80%） | 适配器 | 正常充电 |
| 插电、电量 ≥ 阈值 | 适配器 | **电池限流 300mA**（IC 下限，压不到 0） |
| 插电、100% | 适配器 | 0，浮充静置 |
| 拔电 / 关闭模块 | 电池 | 写回原限流值，正常 |

- 阈值默认 80% 停 / 75% 恢复，可在 WebUI 或 `/data/adb/bypass_charger/config.sh` 修改
- **300mA 是电池侧电流，不是适配器总输出**：系统负载照常从适配器取电，两者不互相抢，适配器总功率 = 系统负载 + 0.3W 左右
- 每条巡检只在状态切换时写一次日志，不会刷屏
- 拔电、停用、卸载都会把 `constant_charge_current` 写回原值（记录在 `resume.val`）

## 为什么是 300mA，不是 0

实测（2026-12-02 ~ 03，corot / mt6985）：

| 尝试 | 结果 |
|---|---|
| `battery/constant_charge_current=0` | 驱动夹到 **300mA** 下限，电池仍以 0.29A 充电 |
| `chg/constant_charge_current=0` | 同样夹到 300mA |
| `night_charging=1` | 回读正常，但 dmesg `night_chg_en=0`，电流纹丝不动 |
| `smart_chg` / `disable` / `sport_mode` / `charge_control_limit` | 无变化 |
| `usb/battcont_online` | 只是 ADC 阈值，驱动每 2 秒覆盖回自己的值 |
| `capacity` / `charge_full` / `constant_charge_voltage` / `sw_cv` | 只读（permissive 下也写不进，内核没注册 store） |
| `input_suspend=1` | 能真断充，但整机转电池放电（+0.5A），不是旁路 |
| `charger/enable_sc` + `sc_tuisoc` | 只打印 `enable smartcharging`，无实际动作 |

小米开源内核 `corot-t-oss` 的 `mtk_battery.c` 里也能对上：`night_charging_set()` 只调用
`night_charging_set_flag()` 设一个标志，真正的充电决策在闭源的 XMCHG 驱动里（编译进 vendor_boot，无源码）。

结论：**用户态 + KernelSU 模块无法实现真旁路**，300mA 是这台机器软件可及的最低充电功率。

## 对热点场景的建议

- 300mA 充电发热几乎可以忽略；真正热源是热点本身
- 用 5V/2A 充电头，别用 120W 原装（PD 高压直充的变换损耗在手机里）
- 热点用 2.4GHz、少连设备、别放密闭空间
- 读温度：`su -c 'cat /sys/class/power_supply/battery/temp'`（单位 0.1°C，超过 400 要考虑散热）

## 文件

```
module.prop       模块信息
customize.sh      安装：探测节点、记录限流原值
service.sh        开机启动
supervise.sh      看护（守护退出 5 秒内拉起）
watch.sh          插拔监听（logcat battery_status 事件）
auto_bypass.sh    守护主循环（阈值判定 + 限流）
webui.sh          KsuWebUI 后端
uninstall.sh      卸载：恢复限流原值、清理数据
common.sh         共用函数（flock 串行写节点）
webroot/          WebUI 单页
```

## 许可

沿用上游（见 LICENSE / NOTICE）。原作者：酷安@柳下惠77；上游重构：爱哭的小女孩龍。
