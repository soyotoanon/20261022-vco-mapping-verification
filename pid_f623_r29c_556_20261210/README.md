# R29C · 556 nm 单束稳光 · F623

**审查版，尚未上板。** 本版按 CH1 对地并接 20 kΩ、Zotino 直接驱动的电路补偿分压。电阻需留在转接板一侧。上电自动进入模拟模式，保留 UART 数字目标。控制器采用 PI。

[完整工程 ZIP](https://github.com/soyotoanon/20261022-vco-mapping-verification/raw/main/pid_f623_r29c_556_20261210/R29C_556_F623_review.zip) · [顶层](rtl/light_lock_top.v) · [PI](rtl/pi_ctrl.v) · [绿色 ADC](rtl/ad7606c18_drv.v) · [映射](rtl/ad7606_setpoint_map.v) · [参数](boot_profile.json)

## 使用前

1. 解压后用浏览器打开 [F623_审查与校准.html](F623_审查与校准.html)，查看接线图、名义映射及两点校准工具。首次电测保持 RF 关闭。
2. [临时配置文件](bitstream/light_lock_top.bit)与 [Flash 文件](bitstream/light_lock_top.mcs)采用理论端点 10 和 102413。先验证 RAM 配置、零点、5 V、正满码与拔线读数，再决定是否固化。默认 ARTIQ 的最大正码略低于 10 V。
3. 运行 `python console/server.py --port 8767 --open` 使用[配套控制台](console/)。同一串口只由一个程序占用。控制台显示 CH1 带载电压，目标按 Zotino 指令每伏 4 mW 换算，范围 0～40 mW。数字设定直接给出目标功率。
4. 有下拉时，拔线稳态目标估算约 0.157 mW，闭环可能仍在调节。没有下拉时悬空目标可能约 8.2 mW。目标值不能保证实际光功率或拔线瞬态。用独立功率计和快速探测器分别核对稳态与瞬态。

## 构建与验证

工程脚本沿用 Windows 下的 Vivado 2023.2 和 Python 路径，见 [构建脚本](scripts/build.tcl) 和 [仿真脚本](scripts/verify.py)。在本目录依次执行以下命令。脚本不自动烧录。

```powershell
python scripts/generate_profile.py
python scripts/verify.py
python scripts/run_build.py
```

[12 项 RTL 仿真记录](build/verification/results.json) · [时序与构建摘要](build_summary.json) · [转换器时序](build/converter_timing_summary.json) · [DRC 警告](build/drc.rpt) · [校验清单](SHA256SUMS.txt)

建立裕量 0.871 ns，保持裕量 0.026 ns。板外延迟尚未实测。发布时仅从两份 Vivado 报告中去掉本机名称及工程绝对路径，重新生成校验清单，源码与两份烧录文件保持原样。
