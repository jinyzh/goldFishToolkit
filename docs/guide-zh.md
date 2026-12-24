# goldFishToolkit · 图形界面使用指南

[返回首页](../README.md) · [English](guide-en.md)

## 首次加载与选网联动

1. 首次使用或升级后，在 CIW 的 **Tools → SKILL IDE…** 中用 **File → Open** 打开仓库根目录的 [goldFishToolkit.il](../goldFishToolkit.il)。在编辑区右键选择 **Load**。同目录必须保留新版 `gfParasitics.py`。如果项目已自动加载工具，重启 Virtuoso 后即可使用。手动加载只在本次会话生效。
2. 从版图打开 **goldFishToolkit → Parasitics → Net Inspector…**。也可以在原理图打开 **goldFishToolkit → Net Inspector…**。面板可以一直开着，选网时无需关闭。
3. 点 **Open schematic** 或 **Open layout** 打开同库、同名顶层单元的另一视图。已有对应窗口时切到该窗口，否则以只读方式打开默认视图。非默认视图请先手动打开。
4. 点文件框旁的 **…** 选择 DSPF，点 **Load DSPF**。顶层单元名须与 `.SUBCKT` 完全一致。未加载网表时仍可按同名网络同步高亮，寄生值显示为短横线。
5. 保持 **Auto sync** 勾选。点选版图中有 OA 网络连接的图形，例如 Path、PathSeg、矩形或多边形，原理图对应导线会高亮。点选原理图导线也会联动版图。面板以 **Layout** 或 **Schematic** 标出选网来源，右侧给出匹配的 DSPF 网名。每约 0.3 秒检查一次选择变化。
6. 在 **Coupling by net** 表中单击一行，两个窗口会用第二种颜色显示该耦合网。**Fit highlight** 缩放到版图高亮范围。示例中黄色为主网，品红色为耦合网，实际颜色取决于显示配置的 y0 和 y3。底栏给出两边的高亮图形数量，L 代表版图，S 代表原理图。
7. 点 **Inspect selected peer** 查看耦合网自身的寄生参数。也可从下拉列表选网后点 **Inspect net**。手动查询的来源标为 **DSPF**。点 **Read layout** 或 **Read schematic** 可随时读取指定窗口的当前选择。取消勾选 **Auto sync** 可暂停自动跟随。

两边都有选择时，最近改变选择的一侧控制面板。只切换窗口不会切网。若在同一轮检查中两边都改变了选择，优先使用当前编辑窗口，必要时可用两个 **Read** 按钮指定来源。同一网络可选多个图形。清空当前选择或选中多个不同网络时，工具清除结果，避免沿用另一侧的旧选择。高亮本身不会改动另一侧的选择集。

![使用自建示例的 Net Inspector 面板](images/Net-Inspector.png)

## 无 OA 网名时反查 DSPF

升级时同时替换 `goldFishToolkit.il` 和 `gfParasitics.py`，重新加载脚本并再点 **Load DSPF**。确认 **indexed DSPF points** 大于零。坐标必须与当前版图的单位、原点、方向一致。若无法确认，请关闭 **Infer unassigned nets** 和 **DSPF points if no shapes**。

保持 **Auto sync**、**Infer unassigned nets** 和 **Trace metal + vias** 勾选。在版图中一次选择一个矩形、Polygon、Path、PathSeg 或 Via。修改图形后用 **Read layout** 重新查询。程序按以下顺序查找，结果只用于显示，不改变 OA 连接。

| 优先级 | 面板显示与依据 |
| --- | --- |
| 1 | **Layout** 使用 OA 网络名与会话映射。已明确赋网的图形不会被坐标结果覆盖。 |
| 2 | **Pin / label** 采用同层接触的 Pin 或文字原点在所选轮廓内且能对应 DSPF 网名的 Label。 |
| 3 | **XY + layer** 优先匹配明确给出 `LAYER=层名` 或 `$LAYER=层名` 的同层节点。**XY only** 来自没有层号的平面坐标，存在跨层误判的可能。 |
| 4 | **Connected** 只在直接匹配无结果时启用。沿本编辑层内相接的同层 drawing、pin 图形及工艺定义明确的标准或自定义 Via 继续查找。Via 的原点必须在两侧金属轮廓内。 |

索引包含带有效坐标的 `*|S`、`*|P` 和 `*|I` 节点。每网按层和坐标去重。反查使用完整索引，显示采样点仍限每网 64 个。程序先按空间区域筛选，再判断点是否落在实际轮廓内，边界也算命中。没有坐标的节点不会参与位置匹配。

同一优先级有多个候选，或无层号的命中点全部与当前编辑层内的其他层金属重叠时，会打开 **Net candidates**。查看网名、依据、命中数和总电容后，选中一行并点 **Inspect candidate**。取消后可用 **Read layout** 重试。命中数量不能代表电气连接的可靠性。无法匹配时使用 **Inspect net** 或 **Map names…**。

![候选网络窗口](images/Net-candidates.png)

**边界条件**　图形追踪最多访问 128 个对象，限制邻域规模和复杂轮廓，不递归展开实例，不推测普通 Via 图形、阵列或无层定义的连接。达到限制时请缩小选区。坐标重叠检查仅能看到当前编辑层的相关图形。检查推断结果时，请以 OA 连通性、LVS 或提取工具为准。

## 层级网络

从 **Inspect net** 选择 `XI3/DD` 一类完整路径。版图按普通实例逐级定位，旋转和镜像会反映到顶层。默认先匹配实际实例名，必要时尝试去除 SPICE 子电路前缀 X。网名优先精确匹配，大小写不同且只有一种匹配时可回退。不会把一个未解析的层级网络绑定到顶层的同名末段。

打开顶层原理图后点 **Open child**，可打开对应子单元的默认 schematic 视图并高亮内部导线。已有窗口会复用，新开窗口为只读。对于耦合网，先点 **Inspect selected peer**。批量反标只在顶层原理图标注有导线的本级网络，单独统计子路径。若只有总线而无独立位线、存在未映射的提取器网名或找不到实例，请使用 **Map names…** 核对完整路径。子单元窗口只用于查看，自动跟随的目标仍是原顶层。

## 读懂寄生数据

| 界面字段 | 含义 |
|---|---|
| Total C | 从 DSPF 的 `*\|NET` 读取声明总电容，单位 fF |
| Ground C | 连接到 0 或声明地的电容之和 |
| Coupled C | 与其他网络之间的耦合电容总和。跨网络求设计总量时不能直接相加 |
| Max segment R | 网内最大的单个提取电阻，单位 Ω，无电阻段时显示 N/A。不能当成端到端等效电阻 |
| R segments | 计入该网的电阻段数量 |
| Cc (fF) | 当前网与该邻网之间所有耦合电容之和，按从大到小排列 |
| % of Cc | 该邻网的 Cc 占当前网 Coupled C 的百分比。分母包含未显示的邻网 |
| Elements | 该网络对之间的电容元件数。同一邻网合并为一行 |
| Top | 只显示前 N 个邻网，默认 10，可设为 1 至 1000 |
| unassigned RC | 无法可靠归属的元件数。非零时电阻和电容分项可能不完整 |

示例网表见 [ProbeDemo.dspf](../examples/ProbeDemo.dspf)。图中的 OUT 与 INP 之间有两个电容，合计 3.75 fF。OUT 的 Coupled C 为 10 fF，因此 INP 占 37.50%。

![从版图选择 OUT 后原理图中同步高亮的 OUT 和 INP](images/Schematic-highlight.png)

![测试版图中的主网与耦合网](images/Layout-highlight.png)

## 映射、坐标与清除

- **Map names…** 可关联三个不同的名字。选择 DSPF 网络，点 **Look up** 查看当前值。分别用 **Use layout selection** 和 **Use schematic selection** 复制两个窗口的网名，确认后点 **Apply**。选中已有映射点 **Remove** 可恢复同名匹配。多条 DSPF 映射对应同一版图或原理图网名时，自动跟随会提示歧义，请手动指定 DSPF 网络。映射保存在会话内，加载另一顶层名称时重置。
- **Labels** 控制临时文字。**Clear highlights** 清除当前查询的标记。关闭面板也会清除本面板的标记。工具不会把标注写入设计或更改仿真连接。
- 优先高亮当前编辑层中已关联到网络的 OA 图形。若版图无对应图形，勾选 **DSPF points if no shapes** 可显示每个网络最多 64 个提取节点的采样位置。**DSPF points only** 表示只定位坐标，没有确认金属连接。坐标必须与版图共用原点、方向和 μm 单位，否则请关闭该选项。采样点不能证明连通性。
- 工具跟随打开面板时所在库和单元。换到别的设计时，从目标版图或原理图重新打开面板。每个目标建议只打开一个版图和一个原理图编辑视图。同类型多视图时只读取首个匹配窗口的选择。若命名不一致，先核对当前 DSPF 版本与顶层名称，再配置映射。

## DSPF 兼容性

只接受单个自包含的扁平 DSPF，要求版本头、一个 `.SUBCKT`、至少一个 `*|NET` 和 `.ENDS`。扩展名可为 `.dspf`、`.pex.netlist` 等。拒绝普通 SPICE、RVE、外部 include 和多子电路。支持单行 R/C 和 `*|P`、`*|I`、`*|S` 记录，未实现任意多行表达式或器件模型求值。导入在本地同步完成，大文件可能需等待，切换网络时使用缓存。导入失败清空旧数据。使用本机 `/usr/bin/python3` 标准库，支持 Python 3.6 及以上，DSPF 与 CSV 可独立加载。路径可含空格，请避免单引号和换行。

保留 **Annotate Layout + Schematic…** 批量反标入口。留空时按总电容排序，每个视图最多标注 30 个网络。用户需要查看一条网络及其邻网时优先使用 Net Inspector。

## 边画线边看寄生

1. 在可编辑版图打开 **goldFishToolkit → Parasitics → Trace Estimator…**，选对应工艺的 LayerStack CSV 并点 **Load CSV**。无需加载 DSPF。
2. 点 **Start live**，确认状态栏显示 **On** 和目标单元。此时可以关闭面板。使用原生 **Create Path** 或 **Create Wire**，点下起点后移动鼠标。
3. 线段旁的临时文字显示金属层、长度 × 线宽（µm）、当前段直流电阻（Ω）和相对 CSV 参考层的电容（fF）。**Path total** 在拐弯后追加整条 Path 的累计 R、C。**Liso** 可选，仅在当前直段足够长时显示孤立导体电感（pH）。
4. 确认、取消或移出版图后，当前标注消失。下一条线会自动显示。要完全关闭，点 **Stop live** 或菜单 **Parasitics → Stop Live Estimates**。重新加载工艺表、关闭目标窗口或重载工具后需重新开启。

![原生画线时的临时寄生提示](images/Live-routing.png)

约每 0.1 秒检查一次输入，鼠标静止且参数不变时跳过重画。每次只跟随一个窗口，不更改原生命令、快捷键、网络或版图数据。颜色由显示资源 y0 决定。若显示 **No CSV match**，请把当前 OA 层名添加到 CSV 的 aliases 列并重新加载。**N/A** 表示缺少对应模型参数。

读数基于编辑器的当前层、命令线宽和预览中心线。Path 累计值假设同层等宽，Wire 只显示当前段。转角、端部、过孔、邻线耦合及真实回流路径不计入。特殊吸附、自动绕障、变宽及多层布线可能使预览与最终图形不同。完成后用 **Estimate selection** 核对实际几何，签核请用 PEX 或 EM 仿真。

## 走线估算与工艺模板

在面板下方点 **Trace estimator…**，也可从 **Parasitics → Trace Estimator…** 打开。用 **…** 选择工艺 CSV，点 **Load CSV**。在对应版图中选中 Path、PathSeg 或 Rect 后，点 **Estimate selection**。窗口显示每个对象的层、长度、宽度、R、C、Liso 和参考层。修改版图后再次点击刷新。**Clear labels** 只清除估算标记。无需 DSPF。切换工艺或工艺角时应重新导入 CSV。

空白模板 [LayerStack.csv](../LayerStack.csv) 只有表头。另存一份填写每个工艺或工艺角。[示例层表](../LayerStack_example.csv) 的数值是虚构的，不可用于实际设计。模板用 UTF-8、英文逗号和小数点。每个导体一行，行顺序不限。空白字段代表未知。

| 列名 | 填写规则 |
|---|---|
| layer | 主层名，必填，大小写敏感。参考平面也需单独一行 |
| aliases | 可选，多个实际版图层名用竖线隔开。全表名称和别名必须唯一 |
| z_bottom_um | 该层底面相对统一零点的高度，μm |
| thickness_um | 导体厚度，μm |
| rs_ohm_sq | 对应温度与工艺角的方阻，Ω/□ |
| reference_layer | 假定整面覆盖的参考导体层名，可在上方或下方 |
| er_eff | 两层间等效相对介电常数。多层绝缘介质可填总间距除以各段 dᵢ/εᵣᵢ 之和 |
| c_area_fF_um2 | 可选，标定的单位面积电容，fF/μm²。填写后优先于介质公式 |
| c_edge_fF_um | 可选，两侧长边合计每单位长度的附加电容，fF/μm，留空不加该项 |

- Rdc = Rs × 长度 / 宽度。路径按中心线求和，矩形按长边通流，忽略端部延伸和拐角修正。
- C = 长度 × (宽度 × 面积系数 + 边缘系数)。未填标定面积系数时，面积系数为 0.0088541878128 × er_eff / 两导体相向表面的间距。没有可用面积系数则 C 显示 N/A。
- Liso 采用 [Analog Devices 图 11.28 的直条导体近似](https://www.analog.com/media/en/training-seminars/design-handbooks/Linear-Design-Seminar-1995/Section11.pdf#page=33)。工具仅对单段直线且长度至少为宽度与厚度之和的 10 倍时显示。它是孤立导体估算值，未计入回流、互感、屏蔽或高频损耗。
- 本版按图形独立估算，假设版图用户单位为 μm。不会合并重叠、追踪多层网络、识别实际参考平面覆盖、估算 Via 或任意 Polygon 的电流路径。结果仅用于布线时比较方案，最终以 PEX 或 EM 仿真为准。

## 功率管阶梯金属线（Create Stair Line）

打开可编辑版图，选择 **goldFishToolkit → Create Stair Line…** 或 **Layout Utilities → Create Stair Line…**。若版图快捷键 `%` 已被占用，工具会保留原绑定，此时请用菜单。旧入口 `gfStairLineGUI()`、`StairLineGUI()` 和 `CreateStairLine()` 仍可用。

1. 检查面板顶部的库、单元、视图和 **Grid**。选择金属层与用途，或保留 **Use Current Entry Layer** 使用当前激活层。换窗口或换工艺后，从目标版图重新打开面板。
2. 依次填写左端宽度 **Long side**、右端宽度 **Short side**、水平总长 **Line length** 和平台数 **Steps**。默认值分别为 70、10、400、6。尺寸单位与版图一致。左端宽度须大于或等于右端宽度，两端都须为正值。等宽时生成矩形轮廓。
3. 点 **Pick in layout** 在版图中指定左下角，Esc 取消。也可以填写当前编辑视图的 X、Y，再点 **Place at X/Y**。落点吸附到最近的网格。工具只在确定位置后创建一个多边形，不使用剪贴板。原来的 `gfStairLinePlaceByPaste` 变量控制无参数调用时默认采用拾点还是面板坐标。
4. 检查面板底部的实际位置。需要复核时，用 **Layout Utilities → Select Off-Grid or Non-45 Edges**。本工具只生成选定层的金属轮廓，不生成晶体管、过孔或网络连接。请按目标工艺复查 DRC、电流密度及连接。

![阶梯线面板](images/Create-Stair-Line.png)

### 怎样分配余量

**Grid** 使用工具当前的 `gfSnapGrid`，默认 0.005。它必须对应整数个数据库单位。各输入尺寸须为网格的整数倍，离网格的尺寸会提示修改。工具保留输入的两端宽度与总长。设水平段数为 N，范围为 2 到 1000。非等宽图形包含 N 段水平平台和 N−1 段 45° 斜切。两端宽度差至少需要 N−1 格，总长减去宽度差后至少要留出 N 格。

例如网格为 0.005，左宽 70，右宽 10，总长 400，分 6 段。五段斜切各下降 12，水平段共占 340，即 68000 格。工具分配四段 11333 格和两段 11334 格，水平长度分别为 56.665 和 56.670。斜切有余量时也按相同方式分配，每段的水平位移与垂直位移绝对值相等。写入后再次检查网格和角度，未通过检查时移除本次新图形。

![默认参数生成的阶梯金属](images/Stair-metal.png)

## 网格及 45° 检查

**goldFishToolkit → Layout Utilities** 中的操作只检查当前编辑层，不递归展开实例。默认 `gfSnapGrid=0.005`，网格需为整数个数据库单位。

| 菜单或命令 | 行为 |
|---|---|
| `gfSelectOffGridObjects()` | 选择网格或角度异常对象。检查 Polygon 每个顶点和闭合边，Path 和 PathSeg 的中心线及实际轮廓，矩形两对角点，实例和阵列原点 |
| `gfSelectNon45Edges()` | 只筛角度及无法验证的轮廓。按整数 DBU 判断八个方向，零长度边也报错。CIW 显示边序号和端点 |
| `gfSnapSelectedToGrid()` | 只平移。Polygon 和路径在无法整体达标时跳过。矩形保持尺寸，左下角对齐后若其他角仍离网格则警告 |
| `gfFixSelectedGrid45()` | 主动修改选中 Polygon 和 Path 顶点，每个点最多移动一个网格。执行后请复查间距、关键尺寸和连通性 |

修复只处理最多 256 个顶点的简单 Polygon 或 Path，跳过有关联网、Pin、父子关系、图形组、固定状态、工具回填标记的图形以及 PathSeg。保留原有点数和最近的 45° 方向，禁止自交、折返与方向翻转。修复后重新读取实际几何，角度仍违规时尝试恢复原点列。保留 Path 线宽和端部样式，因此中心线修好后轮廓仍有可能离网格，CIW 会单列提示。对禁止形变的关键走线，建议只运行检查。完整报告使用 `gfVerbose=t`。

## 层次化 Pin 回填和清理

原有 Pin Refill、Steiner 清理继续可用。选中回填按顶层实例名替换，空选择或整次无匹配时保留旧结果。全量回填存在匹配时会替换当前编辑层的旧回填。请在设计副本上先验证。

## 测试和本地文件

- 在仓库根目录运行 `/usr/bin/python3 -B -m unittest discover -s tests -v` 验证示例。运行 `bash verify_goldFishToolkit.sh` 将在临时目录创建测试库，成功时输出 `ALL PASS 207`。可用环境变量 `DBACCESS` 指定 dbAccess 可执行文件路径。
- 私有工艺参数与网表请保存在仓库之外，或放在忽略的 `local/` 中。请保留仓库内的空白模板和虚构示例。这些文件已被 Git 跟踪，修改后仍可能被提交。
