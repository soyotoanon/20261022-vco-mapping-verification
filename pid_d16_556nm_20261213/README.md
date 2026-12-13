# 556 nm 光强稳定 · D16 和八组扫频数据

2026-12-13 选定 **D16**。CH1 的 P = 3.25，I = 0.230010986328125 / 采样，D = 7.25，L = 3。反馈采样率 8.333 MS/s，CH2 保留原 PI。

[下载 D16 原始波形](raw/D16.zip) · [八组参数和测量结果](data/groups.csv) · [FPGA 源码](firmware/rtl) · [Flash 镜像](firmware/bitstream/light_lock_top.mcs) · [烧写回读](firmware/flash_verification.json)

## D16 测量结果

数字设定 2 mW，正弦扰动峰值 20 DAC 码，峰峰值 40 码。2 mW 沿用原 PD1 标定，当天没有用功率计复核。D16 的数据来自 D629 调参版上的两轮数字设定扫频，覆盖 6–490 kHz，共 93 个有效频点、124 对有效波形。F630 将同组参数作为启动默认值。模拟设定的实机性能仍待验证。

- −3 dB 抑制带宽 **21.02 kHz**，0 dB 交点 **26.85 kHz**。两轮分别为 20.45 / 26.06 kHz 和 21.02 / 26.91 kHz。
- 复扫约 **48.93 kHz** 上穿 +6 dB，首个超过 +6 dB 的实测点在 **50 kHz**，首个局部峰在 **52.5 kHz，+6.13 dB**。全扫频段最高实测点在 **67.5 kHz，+6.21 dB**。
- 52.5 kHz 与 55 kHz 的增益只差 0.004 dB，低于两点各约 0.14 和 0.15 dB 的拟合误差估计。首峰用于定位放大频段，无法据此认定有独立共振。
- 关闭正弦后，PD1 环内 1–500 kHz 积分噪声为 **0.500 mV RMS**。该值包含探测和采集噪声，不能直接换算为环外光功率稳定度。

![D16 扰动抑制](images/D16_sweep.png)
![D16 带宽与放大峰细节](images/D16_detail.png)
![D16 无注入锁定噪声及 D01 对照](images/D16_noise.png)

## 八组对照

![含首峰与最高点的汇总](images/first_peaks.png)

按频率从低到高，在每一轮有效数据中找出高于 +6 dB 且严格高于左右相邻点的局部峰，再取各轮中频率最低的一个。全频最高点取所有有效实测值的最大值。例如 D17 的第一个超限局部峰在 50 kHz，最高点在 265 kHz。

|组别|有效频段 / kHz|−3 dB / kHz|0 dB / kHz|首个超 6 dB 的峰 / kHz，dB|全频最高点 / kHz，dB|原始记录|
|---|---:|---:|---:|---:|---:|---:|
| [W04](images/W04_sweep.png) | 4–235 | 15.37 | 30.78 | — | 73，+5.93 | [ZIP](raw/W04.zip) |
| [D01](images/D01_sweep.png) | 3–490 | 16.84 | 23.84 | 57.5，+6.03 | 57.5，+6.03 | [ZIP](raw/D01.zip) |
| [D06](images/D06_sweep.png) | 6–490 | 19.93 | 25.96 | — | 57.5，+5.64 | [ZIP](raw/D06.zip) |
| [D20](images/D20_sweep.png) | 6–490 | 20.07 | 24.76 | 45，+6.11 | 45，+6.11 | [ZIP](raw/D20.zip) |
| [D12](images/D12_sweep.png) | 6–490 | 20.69 | 25.93 | 50，+6.04 | 55，+6.09 | [ZIP](raw/D12.zip) |
| **[D16](images/D16_sweep.png)** | **6–490** | **21.02** | **26.85** | **52.5，+6.13** | **67.5，+6.21** | **[ZIP](raw/D16.zip)** |
| [D17](images/D17_sweep.png) | 6–490 | 21.34 | 26.62 | 50，+6.25 | 265，+6.48 | [ZIP](raw/D17.zip) |
| [D18](images/D18_sweep.png) | 6–490 | 21.75 | 27.15 | 50，+6.45 | 52.5，+6.59 | [ZIP](raw/D18.zip) |

增益为 `20 log10(闭环 PD1 正弦幅度 / 保持 DAC 偏置时的 PD1 正弦幅度)`。负值表示抑制，正值表示放大。带宽按同频有效增益的 dB 均值，在相邻频点间沿对数频率插值求第一次上穿。峰值取单次实测，不对不同轮次的相邻点判峰。W04 扫频范围较窄，缺少无注入记录。D01 噪声汇总使用三次记录。

### 数据与复算

- [单次测量与筛选标记](data/all_pairs.csv)、[同频均值](data/gain_curves.csv)、[各轮结果](data/individual_runs.csv)、[候选组](data/candidates.csv)、[无注入噪声](data/quiet_summary.csv) 与 [原始包 SHA-256](data/raw_manifest.csv)。
- 八个 ZIP 保留 2088 份 NPZ 波形、各轮 CSV 和校验清单。扫频波形按 held 和 closed 配对，noise 为无注入波形。质量标记为 ok 的数据用于计算。
- 在本目录安装 NumPy、SciPy、Matplotlib 和中文字体后依次运行 `python analysis/first_peaks.py`、`python analysis/plot_sweeps.py`。保留原目录结构，无需解压原始包。噪声图对 12 ms 波形加 Hann 窗后平均功率谱，按 1 kHz 合并显示，积分采用原始频率分辨率。
- [选参时的原表](images/eight_groups.png)和[原扫频报告](556nm_PI_PID_D629.pdf)留作记录。原表的峰频指全频最高点。新增首峰、首个超限点与插值上穿频率见 [groups.csv](data/groups.csv)。

## F630 固件

[启动参数](firmware/boot_profile.json) · [CH1 控制器](firmware/rtl/pid_ch1.v) · [工程脚本](firmware/scripts) · [RAM 镜像](firmware/bitstream/light_lock_top.bit) · [时序和校验和](firmware/build_summary.json) · [仿真结果](firmware/simulation_results.json)

- D 项对 PD1 实测值进行滤波微分。L 为滤波右移位数，L = 3 时低通状态每拍向当前采样值移动差值的 1/8。D 项延迟一拍进入控制输出。
- Flash 写入、校验和重启通过，USERCODE 为 `F630D016`。UART 读 `0x51 = 0xF630` 识别此版，`0x34`、`0x4E` 仍返回兼容标识 F628。P、I、D/L 的回读分别为 `0x1A = 0x8340`、`0x1B = 0x9D71`、`0x50 = 0x03E8`。
- 本次重启记录为 `0x1102`，模拟设定 ADC 故障位置位，数据未就绪。两路 DAC 均为待机码 545。该记录仅反映烧写后回读时刻，模拟输入闭环尚未在此次回读中验证。
- 复现工程使用 Windows、Vivado 2023.2 和 Python。在 `firmware` 下按本机环境核对 `scripts/build.tcl`、`scripts/run_build.py`、`scripts/verify.py` 的工具路径，再运行 `python scripts/run_build.py`。本次通过的 12 项仿真可用下列命令复跑。

```text
python scripts/verify.py tb_d629 tb_d629_bus tb_auto_analog tb_dual tb_analog_setpoint_top tb_dac_guard tb_sample_revision tb_f624 tb_injection_rate tb_performance_probe tb_reg_file_equivalence tb_pi_revision
```

公开版下载脚本将目标下载器序列号改为由环境变量 `D16_JTAG_SERIAL` 指定。烧录前核对板卡和固件，关闭射频和信号源。CH1 和 CH2 设定端均采用 20 kΩ 下拉，模拟输入换算沿用 Zotino 标称模型，低阻信号源需独立核对实际端电压。
