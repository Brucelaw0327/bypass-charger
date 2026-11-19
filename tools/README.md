# tools —— 真机排查工具

这两个脚本是**给已经 root 的设备用的**，不参与模块安装，也不被模块调用。

## diag.sh —— 只读诊断

一次性采集排查「不充电 / 显示异常 / 模块不生效」所需的全部信息，**只读，不写任何节点**。

```bash
adb push tools/diag.sh /data/local/tmp/
adb shell "su -c 'sh /data/local/tmp/diag.sh'"
```

输出包括：机型、模块版本与文件、进程树、电源状态、控制节点探测结果、配置、日志尾。

## reset.sh —— 充电状态复位

把模块可能写过的开关复位成「正常充电」默认值（`smart_night` / `night_charging` → 0，
`soc_limit` → 100），用于清掉卸载模块后残留的状态（例如「未插电却显示正在充电」）。

```bash
adb push tools/reset.sh /data/local/tmp/
adb shell "su -c 'sh /data/local/tmp/reset.sh'"
```

**刻意不碰 `charge_control_limit` / `input_suspend`**：前者在部分 MTK 机型（如 Redmi K50 Pro）
充电中写入会直接死机重启，后者写错会断充，两者都不适合脚本批量复位。
