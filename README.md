# goldFishToolkit

[MITNA-1.0](LICENSE)

[中文](#中文) · [English](#english) · [使用指南](docs/guide-zh.md) · [User guide](docs/guide-en.md)

**在 Cadence Virtuoso 中双向选网，查看 DSPF 寄生参数和主要耦合网络。**<br>
**Select a net in either Virtuoso editor to see its parasitics and strongest coupling partners.**

![Net Inspector showing OUT and its seven coupling partners](docs/images/Net-Inspector.png)

## 中文

在版图点选一段有网络连接的金属，原理图会同步高亮对应导线。也可以从原理图反查版图。**Net Inspector** 在本地读取 DSPF，显示总电容、对地电容、耦合电容、最大单段电阻和电阻段数。点击耦合表中的一行，即可在两个窗口用第二种颜色查看该邻网。

### 快速开始

1. 在 Linux 上准备 Cadence Virtuoso 和 `/usr/bin/python3`。支持 Python 3.6 或以上，仅使用标准库。保留 [goldFishToolkit.il](goldFishToolkit.il) 和 [gfParasitics.py](gfParasitics.py) 在同一目录。
2. 在 CIW 打开 **Tools → SKILL IDE… → File → Open**，选中 `goldFishToolkit.il`，在编辑区右键点 **Load**。无需修改启动文件。
3. 从版图进入 **goldFishToolkit → Parasitics → Net Inspector…**，点 **Open schematic**。也可从原理图进入 **goldFishToolkit → Net Inspector…**，点 **Open layout**。
4. 选择与当前顶层单元匹配的扁平 DSPF，点 **Load DSPF**。保持 **Auto sync** 勾选，在任一窗口选网。如果两个窗口都有选择，最近改变选择的一侧控制面板。
5. 点击耦合表中的一行对照两条网络。点 **Inspect selected peer** 查看邻网自身的寄生参数。网名不一致时用 **Map names…** 分别指定 DSPF、版图和原理图网名。

### 没有 OA 网名的金属

升级后请重新加载脚本并点 **Load DSPF**。勾选 **Infer unassigned nets** 和 **Trace metal + vias**，单选金属或 Via。工具优先使用 OA 连接，其次查同层 Pin 和 Label、带层号的坐标、无层号的坐标，最后追踪相连的金属和 Via。**XY only** 只表示位置推断。多网命中或无层号的点均有跨层重叠时，请在 [Net candidates](docs/images/Net-candidates.png) 中核对后点 **Inspect candidate**。层级网可通过 **Open child** 查看子原理图。

### 读懂示例

[ProbeDemo.dspf](examples/ProbeDemo.dspf) 是自建的 8 网示例。OUT 的声明总电容为 **16.5 fF**，对地电容为 **6.5 fF**，耦合电容为 **10 fF**。OUT 与 INP 之间的两只电容合计 **3.75 fF**，占全部耦合电容的 **37.50%**。最大单段电阻为 **4.8 Ω**，端到端等效电阻需另行计算。

| 版图选中 OUT | 原理图同步高亮 OUT 和 INP |
| --- | --- |
| ![版图高亮](docs/images/Layout-highlight.png) | ![原理图高亮](docs/images/Schematic-highlight.png) |

示例包含网表，未附带 OA 设计库。复现联动需在同一库中准备名为 `ProbeDemo` 的版图和原理图，并给两边的图形连接同名网络。也可直接运行下方的 Python 测试核对示例数据。

### 画线时显示寄生

在可编辑版图打开 **Parasitics → Trace Estimator…**，加载 LayerStack CSV，点 **Start live**。关闭面板后照常用 **Create Path** 或 **Create Wire** 画线。线旁显示当前段的估算 R、C 和尺寸，Path 转弯后可显示累计值。**Stop Live Estimates** 关闭跟随。无需 DSPF。模型未计入过孔和邻线耦合。

![画线时显示 R 和 C](docs/images/Live-routing.png)

### 功率管阶梯金属线

在可编辑版图选择 **goldFishToolkit → Create Stair Line…**，或使用未被占用的快捷键 `%`。选层后填写两端宽度、总长和水平段数。点击 **Pick in layout** 指定左下角，或用 **Place at X/Y** 直接定位。程序按当前 `gfSnapGrid` 分配余量，各斜切边保持 45°。[查看面板和尺寸规则](docs/guide-zh.md)

![功率管阶梯走线](docs/images/Create-Stair-Line.png)

### 其他工具与限制

- **走线估算**　从 **Trace Estimator…** 加载 [LayerStack.csv](LayerStack.csv) 的已填写副本，选中 Path、PathSeg 或矩形，点 **Estimate selection** 估算直流电阻、电容和适用直线段的孤立导体电感。无需 DSPF 或工艺专用解析器。[示例层表](LayerStack_example.csv) 使用虚构数据。
- **版图检查**　**Layout Utilities** 检查离网格和非 45° 整数倍的边。平移与顶点修复分开执行。修复、层次化 Pin 回填和 Steiner 清理会修改设计，请先在副本上验证。
- **适用范围**　仅接受包含一个 `.SUBCKT` 的自包含扁平 DSPF。坐标反查要求 DSPF 与版图共用单位、原点和方向。临时高亮不会写入设计。估算结果需用 PEX 或 EM 仿真复核。

[中文指南](docs/guide-zh.md) · [验证方法](#verification)

## English

Select a connected metal shape in layout to highlight its wire in the schematic, or select a wire to find it in layout. **Net Inspector** reads a local DSPF file and shows total, ground and coupling capacitance, the largest individual resistor, and the resistor count. Pick a row in the coupling table to highlight a second net in both editors.

### Quick start

1. Use Cadence Virtuoso on Linux with `/usr/bin/python3`. Python 3.6 or later is supported. Only the standard library is required. Keep [goldFishToolkit.il](goldFishToolkit.il) beside [gfParasitics.py](gfParasitics.py).
2. In the CIW, open **Tools → SKILL IDE… → File → Open**. Choose `goldFishToolkit.il`, right-click in the editor and select **Load**. No startup file changes are required.
3. In layout, choose **goldFishToolkit → Parasitics → Net Inspector…** and click **Open schematic**. From the schematic, choose **goldFishToolkit → Net Inspector…** and click **Open layout**.
4. Choose a flat DSPF matching your top cell and click **Load DSPF**. Leave **Auto sync** on. If both editors have selections, the most recent selection change controls the panel.
5. Pick a coupling row to compare both nets. Use **Inspect selected peer** to inspect the neighbor. If names differ, **Map names…** associates the DSPF, layout and schematic names.

### Unassigned metal

After upgrading, reload the toolkit and click **Load DSPF**. Enable **Infer unassigned nets** and **Trace metal + vias**, then select one shape or via. OA assignments take priority, followed by same-layer pins and labels, layer-tagged points, untagged points and then adjacent metal and vias. **XY only** is an inference. When several nets match or all untagged hits overlap other layers, review [Net candidates](docs/images/Net-candidates.png) and click **Inspect candidate**. Use **Open child** for hierarchical schematic nets.

### Reading the demo

[ProbeDemo.dspf](examples/ProbeDemo.dspf) contains eight synthetic nets. OUT has **16.5 fF** declared total capacitance, **6.5 fF** to ground and **10 fF** of coupling. Two capacitors between OUT and INP add up to **3.75 fF**, or **37.50%** of OUT’s coupling. The largest individual resistor is **4.8 Ω**. End-to-end resistance requires a separate calculation.

View the [layout](docs/images/Layout-highlight.png) and [schematic](docs/images/Schematic-highlight.png) screenshots. To reproduce the highlights, create both views of a cell named `ProbeDemo` in the same library and connect shapes to matching nets. The example includes the netlist only. The Python tests below can check its values without an OA design.

### Live routing estimates

Open **Parasitics → Trace Estimator…** in an editable layout, load a layer stack CSV and click **Start live**. Close the panel and use native **Create Path** or **Create Wire**. The [temporary label](docs/images/Live-routing.png) shows segment dimensions and estimated R and C. Path totals can be shown after a bend. Choose **Stop Live Estimates** to disable the overlay. No DSPF is needed. Estimates omit vias and coupling to neighbors.

### Power FET metal taper

Choose **goldFishToolkit → Create Stair Line…** in an editable layout, or press `%` if the shortcut is available. Set the layer, both end widths, length and run count. Use **Pick in layout** or **Place at X/Y** to locate the lower-left corner. Remainders are distributed on the current `gfSnapGrid` with 45° transitions. [View the form](docs/images/Create-Stair-Line.png) · [See the generated metal](docs/images/Stair-metal.png)

### More tools and limits

- **Trace estimation** · Load a completed copy of [LayerStack.csv](LayerStack.csv) in **Trace Estimator…**. Select a Path, PathSeg or rectangle and click **Estimate selection** for DC resistance, capacitance and isolated inductance on eligible straight traces. This works independently of DSPF. The [sample stack](LayerStack_example.csv) uses fictional values.
- **Layout checks** · **Layout Utilities** detects off-grid coordinates and edges outside multiples of 45°. Translation and vertex repair are separate actions. Test geometry edits, hierarchical pin refill and Steiner cleanup on a copy first.
- **Scope** · Use one self-contained flat DSPF with a single `.SUBCKT`. Coordinate lookup requires matching units, origin and orientation. Highlights are temporary. Confirm estimates with PEX or EM simulation.

[English user guide](docs/guide-en.md)

## Verification

**验证与测试**

在仓库根目录运行。第一条命令只需 Python，第二条还需要 Bash 和 Cadence dbAccess。<br>
Run from the repository root. The first command needs only Python. The second also requires Bash and Cadence dbAccess.

```bash
/usr/bin/python3 -B -m unittest discover -s tests -v
bash verify_goldFishToolkit.sh
```

| 检查 / Check | 环境 / Environment | 结果 / Result |
| --- | --- | --- |
| 示例解析 / Example imports | Python 3.9 | 6 / 6 |
| 数据库回归 / Database regression | dbAccess IC25.1 and IC26.1 | 207 / 207 each |
| 阶梯线与联动 / Taper and cross-probing | Virtuoso XL IC25.1 | 65 / 65 |
| 原生画线预览 / Live Path and Wire | Virtuoso XL IC25.1 and IC26.1 | 通过 / Passed |

Python 3.6.14 和 3.9.25 的导入器输出已交叉核对。GUI 检查在独立测试库中通过窗口 API 和控件回调完成，以上命令不包含 GUI 回放。<br>
Importer output was compared on Python 3.6.14 and 3.9.25. The GUI checks used editor APIs and form callbacks in an isolated test library. The commands above do not replay the GUI session.

虚拟显示器测试完成后，Virtuoso 退出阶段报告内存分配错误并超时。相同环境下不加载工具的对照也复现了该错误，原因待查。<br>
After the GUI checks, Virtuoso reported a memory allocator error during shutdown and timed out. A control run without the toolkit reproduced the issue on the same virtual display setup. Its cause remains unresolved.

## 许可协议 / License

goldFishToolkit 采用 [MIT + NO ANTHROPIC License（MITNA-1.0）](LICENSE)。第 2 条限制 Anthropic 及其他被排除方使用本项目，也限制通过 Claude 等服务处理项目内容。再分发和衍生作品须保留相应声明并遵守第 2 条。

goldFishToolkit uses the [MIT + NO ANTHROPIC License (MITNA-1.0)](LICENSE). Section 2 restricts use by Anthropic and other excluded parties, including processing through services such as Claude. Retain the required notices and apply Section 2 to redistributions and derivative works.

`SPDX-License-Identifier: LicenseRef-MITNA-1.0`
