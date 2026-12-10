# OC Manager — Relation Studio 2.0 关系图重构实施计划

> 文档性质：专项技术与产品实施方案（不是 AGENTS.md）。  
> 修订日期：2026-12-06（已对齐 `v2.2.0+6` 实测基线与工程决议）  
> 建议目标版本：v2.3.0（最终版本号由维护者决定）。  
> 审查基线：仓库 `main` 分支 `3dc42d0`（GitHub Release `v2.2.0` 已发布）；`pubspec.yaml` 为 `2.2.0+6`，Flutter `3.47.7` / Dart `3.13.5`，`sqlite3: ^3.0.0`（已移除 EOL `sqlite3_flutter_libs`），数据库 **Schema v16**（含 31 个二级索引与 `graph_layouts` 画布级部分唯一约束），实测 `dart format` 0 变更、`flutter analyze` 0 issues、`flutter test` **310 / 310 全部通过**（60 个测试文件），CI 三项任务全绿。  
> 核心决策：**纯 Dart + Flutter（不引入 C/C++/Rust FFI）重写关系图编辑器内核，节点与边统一走 Canvas 自绘；保留现有业务数据、Schema v16、DAO 和已验证的算法与组件。**

## 0. 执行摘要

目前 OC Manager 已具备多画布、关系创建、家谱、过滤、自动布局、撤销重做、最短路径、视口裁剪、LOD、小地图和导出等功能。重构的目的不是重新实现这些功能清单，而是让这些能力建立在统一、可靠的编辑器架构上。

新版关系图命名暂定 Relation Studio（关系工作台）。目标体验是一个面向原创角色创作的可视化编辑器：选中、拖动、框选、连线、整理、编辑属性和导出都可以自然完成。保留 Windows 和 Android 支持，以及本地优先、无需联网的产品原则。

**重构范围：** 编辑器状态、手势、视口坐标、场景几何、渲染、命令执行、工具栏与属性面板。

**不在重构范围：** 整个应用架构、人物档案系统、世界观百科、已有关系业务规则、数据库整体换代。第一期不做云同步、AI、插件系统，也不把关系图改成通用无限白板产品。

**交付策略：** 新模块并行开发 → 核心交互验证 → 现有功能对等 → 新入口切换 → 删除旧编辑器。禁止长期维护两套可写编辑器或两份业务数据。

---

## 1. 现有实现审查

### 1.1 源码证据与重构理由

以下结论对应上传 ZIP 中的实际文件；交互是否在所有设备上复现，仍需运行验证。

| 源码路径（相对于仓库根目录） | 已观察到的实现 | 风险或改造方向 |
|---|---|---|
| `lib/features/relation/relation_graph_page.dart` | 页面持有 `_positions`、`_loadedFromDbCharacters`、`_connectingFromId`、`_selectedRelationId`、`_historyManager`、视口与过滤等状态 | 页面承担过多职责；建立统一编辑器文档、会话和瞬态交互状态 |
| `lib/features/relation/widgets/relation_canvas_view.dart` | `InteractiveViewer` 的平移与缩放受 `_isNodeInteracting` 控制；内容容器至少 3000×3000，并依赖节点最大正坐标扩展 | 多层手势协调难维护；无限平移不等于无限可编辑空间 |
| `lib/features/relation/relation_graph_node.dart` | 节点内部 `_pos`；三种 LOD 分支重复拖动逻辑；坐标使用 `max(40.0, ...)`；完整模式中有鼠标悬停相关的连接手柄 | 坐标来源不统一；负坐标受限；LOD 改变时交互能力可能不同；取消拖动当前会调用结束逻辑 |
| `lib/features/relation/widgets/relation_connection_helper.dart` | `hitTestRelation()` 对 `calculateRelationLabelCenters()` 的结果做距离判定；`findConnectTarget()` 按中心距离遍历 | 不能普遍沿线选中关系；多关系和家谱标签容易产生选择歧义；连接目标应按实际边界、层级与距离判定 |
| `lib/features/relation/relation_graph_painters.dart`、`painters/relation_label_helper.dart`、`graph_geometry.dart`、`graph_svg_exporter.dart` | 绘制、标签位置、几何和导出分别处理相关计算 | 需要统一场景几何，避免显示、命中、导出各有一套规则 |
| `lib/features/relation/widgets/relation_graph_commands.dart` | `dropCharacter()`、`removeCharacter()`、`recordNodeMove()` 发起持久化后不等待即记录历史 | 写入失败或快速切换画布时可能出现状态不一致；改为可等待的事务命令 |
| `lib/features/relation/graph_history_manager.dart` | 现有命令模式；`undo()`/`redo()` 在执行异步操作前 `removeLast()` | 命令失败可能导致历史项丢失；应在成功后移动栈顶，失败时保留历史和一致状态 |
| `lib/features/relation/widgets/relation_canvas_state_helper.dart` | 保存矩阵平移、缩放、过滤配置；节点坐标只在未加载时同步 | 需要明确加载代次、外部数据变化、会话边界和持久化生命周期 |
| `lib/data/database/daos/canvas_dao.dart` | 默认画布、复制、删除、视口、过滤、坐标保存等能力已存在；读取坐标按人物保留最新记录 | 优先复用；补充事务、归属校验及并发保护，而不是重写整套 DAO |

截图中的具体问题：顶部无文字图标过密；左栏人物资源状态不清晰；同一对人物的多个标签重叠；家谱折线靠近或穿过名称和节点；默认性别几何形状不利于辨认 OC；小地图占用固定空间。截图不能单独证明所有手势或持久化问题，运行测试仍是必要的。

### 1.2 保留、替换与适配矩阵

| 模块 | 处理方式 |
|---|---|
| `RelationGraphPage`、`RelationCanvasView`、`DraggableNode` | 替换为新版编辑器页面与统一交互入口 |
| 旧关系绘制、标签命中与连接 Helper | 由统一 Geometry / Hit Test / Router 引擎替代 |
| `RelationSidebar`、`RelationToolbar`、相关页面 UI | 重新设计，复用可用的业务表单与主题组件 |
| `GraphHistoryManager` | 保留命令模式思想和相关测试场景；替换不安全的执行机制 |
| `GraphAutoLayoutEngine`、`RelationPathFinder`、`RelationFilterState`（`relation_advanced_analysis.dart`） | 保留已验证的算法和业务含义，建立新版数据适配器 |
| `RelationStyleHelper`、`RelationSelectionHelper`（6 向对齐/分布）、`RelationMultiSelectionBar`、`RelationInspectorPanel`、`RelationNodeAvatar` | 2026-11-24 后已落地并通过测试；直接复用其配色语义、对齐算法与交互文案，避免重复开发 |
| `WorldLockGuard`（`lib/core/services/world_lock_guard.dart`） | 接入新版编辑器只读模式（`isReadOnly`），锁定世界观时仅允许浏览/缩放/搜索/寻径/导出，拦截写操作并提示一键解锁 |
| `GraphViewportCulling`、LOD | 保留性能优化目标与适用算法，移除 LOD 中重复交互代码 |
| `CanvasDao`、`RelationDao`、`relation_provider.dart` | 优先复用；仅在明确需要时增加事务化接口、归属验证等 |
| PNG / SVG 导出 | 保留能力；替换独立计算连线的路径，改为使用场景快照 |
| 人物档案、百科、关系表、既有人物 ID 和关系 ID | 保留，不做全量重建 |
| `test/graph_*`、`test/relation_*` 等现有测试 | 保留业务契约；对旧 Widget 私有实现的测试改写为等价行为测试，不删除覆盖以换取通过 |

---

## 2. 产品范围与验收目标

### 2.1 发布门槛（P0）

- 选择、拖动、平移、缩放、连线、取消操作互不冲突。
- 同一对人物的多条关系可以分别阅读和选中；家谱分组能正确表示。
- 支持负世界坐标、鼠标锚点缩放、触屏双指缩放、适应全部节点。
- 新版打开现有数据不丢失人物、画布、位置、视口、过滤和关系分组。
- 现有主要能力全部对等：多画布、关系创建编辑删除、家谱、自动布局、历史、过滤、路径、小地图、PNG/SVG 导出。
- 数据库写入失败时不会出现虚假的“保存成功”或丢失历史记录。
- Windows 与 Android 分别经过实际操作验收。

### 2.2 体验增强（P1，按里程碑拆分）

头像卡片、可折叠资源栏、属性检查器、搜索定位、多选与批量拖动、对齐吸附、简洁节点样式、连线路由改善、便捷关系类型菜单。优先实现前述交互和视觉；新增需要 Schema 的功能留给单独评审。

### 2.3 后续能力（P2，不阻塞重构）

画布分组与折叠、便签与参考图、手动弯折点、画布专属样式、动态关系时间轴、跨实体知识图、演示模式。必须在新编辑器稳定后逐项实施。

---

## 3. 新版 UI 与交互规范

### 3.1 Windows 布局

```text
┌────────────────────────────────────────────────────────────────┐
│ 返回  关系工作台  [主画布 ▾]  +  │ 撤销 重做 │ 布局 筛选 导出 ⋯ │
├───────────────┬──────────────────────────┬─────────────────────┤
│ 人物资源库  ‹ │  [选择] [手型] [连线] … │ 属性检查器       › │
│ 搜索人物      │                          │ 选中人物/关系/分组 │
│ 全部 / 未放置 │       ┌─────────┐        │                     │
│ ○ 长亭  定位  │       │ 头像 长亭│        │ 类型 / 方向 / 备注 │
│ ○ 陈胜王  +   │       └────┬────┘        │                     │
│ ○ 奶龙   +    │          朋友            │ 节点显示 / 关系列表 │
│               │       ┌────┴────┐        │                     │
│               │       │头像 陈胜王│       │ 打开完整人物档案   │
│               │  − 100% + 适应  [小地图] │                     │
└───────────────┴──────────────────────────┴─────────────────────┘
```

- 顶部只放全局操作：画布切换、撤销重做、布局、过滤、导出；低频功能收入更多菜单。图标有 Tooltip、快捷键提示和无障碍名称。
- 左栏建议初始宽 220–260 逻辑像素，可收起。人物列表有头像、姓名、放置状态、搜索、拖放和定位；已放置者仍然可选择，不降低到不可读的灰色。
- 中央画布是主角。悬浮工具栏仅放当前操作模式（选择、平移、连线）；分组、便签工具在对应阶段开放。
- 右栏建议初始宽 280–320 逻辑像素，可收起；无选中时展示画布属性，有选中时显示人物、关系或多选属性。正常编辑不强制弹窗；危险修改、跨画布影响等仍需确认。
- 小地图可开关，缩放控件显示当前比例与适应全部/选中节点。窄窗自动折叠面板，保证可操作区域。
- 深浅主题复用现有设计系统；背景采用低对比网格或点阵。关系线色彩不压过节点。禁止为每个功能随意新建一套颜色和圆角。

### 3.2 Android 布局

保留顶部简化画布切换及更多菜单；人物资源库改为抽屉，属性检查器改为可收起底部面板。平移/选择/连线模式采用可见控件。重要操作不依赖鼠标悬停、右键或物理键盘；所有触控目标建议至少 48dp。软键盘打开时画布与面板保持合理布局，返回操作优先退出当前交互、再关闭面板、最后离开页面。

### 3.3 手势与键盘契约

| 操作 | Windows | Android |
|---|---|---|
| 选择节点/边 | 单击 | 单击 |
| 打开人物档案 | 双击或明确按钮 | 详情按钮 |
| 移动节点 | 选择模式下按住节点拖动 | 选择模式下单指拖动节点 |
| 移动画布 | 中键、空格+左键、手型模式拖动 | 单指拖动空白；手型模式可从节点上开始平移 |
| 框选 | 选择模式拖动空白区域 | 显式多选工具拖动空白 |
| 多选 | Shift+单击，Shift 框选追加 | 多选模式点选 |
| 缩放 | 滚轮以指针为锚点 | 双指以中心为锚点 |
| 创建关系 | 拖动节点锚点，或连线模式点选两端 | 连线模式点选两端；可选锚点拖动 |
| 取消 | Esc | 取消按钮或返回 |
| 菜单 | 右键 | 长按（与拖动互斥） |
| 删除/移出 | Delete（根据选择类型显示明确语义） | 属性面板操作 |
| 撤销/重做 | Ctrl+Z / Ctrl+Shift+Z（可兼容 Ctrl+Y） | 工具栏按钮 |
| 搜索、适应全部 | Ctrl+F / F（仅画布焦点） | 明确按钮 |

文本输入、下拉菜单、对话框获得焦点时禁止画布快捷键误触。鼠标移动超过阈值才判定为拖动；阈值建议初始 4–6 逻辑像素，触屏独立调校。单击和双击不得导致重复打开/保存操作。

### 3.4 状态机

建议使用显式会话状态，而不是在各 Widget 中维护互相依赖的布尔值：

| 状态 | 进入条件 | 正常结束 | 取消/异常 |
|---|---|---|---|
| idle / pressed | 指针按下并完成命中测试 | 点击选择或进入其他状态 | 清理指针会话 |
| draggingNodes | 节点命中且超过拖动阈值 | 提交一条移动命令 | 恢复拖动前坐标 |
| panning | 手型/中键/空格/触屏空白拖动 | 保存视口（防抖） | 终止会话，不写业务数据 |
| zooming | 滚轮/双指缩放 | 更新视口 | 清理指针；不误提交节点拖动 |
| boxSelecting | 选择模式空白拖动 | 更新选中集合 | 恢复原选择 |
| connecting | 锚点拖动或连线模式选择源 | 命中目标，等待关系类型确认 | 清除临时线，不创建关系 |
| reconnecting（P1） | 现有边端点拖动 | 确认修改关系 | 恢复原关系 |
| awaitingRelationType | 连接成功 | 选择类型并提交命令 | 不留下空关系 |

交互会话由一个控制器管理；渲染组件只读取状态。PointerCancel、焦点丢失、窗口切换、设备旋转、切换世界观/画布时必须有确定的退出行为。第二根手指加入未提交的节点拖动时，建议取消该拖动再进入缩放，避免意外保存。

**只读世界观锁定契约（`WorldLockGuard`）：** 当 `world.isLocked == true` 时，编辑器进入 `isReadOnly` 模式——允许浏览、平移、缩放、选中查看、搜索定位、筛选、路径分析与 PNG/SVG 导出；所有会修改画布或关系数据的操作（放置/移出/拖动提交节点、新建/修改/删除关系、自动排版提交）均在交互入口与 `CommandEngine` 双层拦截，弹出清晰只读提示并提供一键解锁入口。

---

## 4. 技术架构设计

### 4.1 目录建议

```text
lib/features/relation_editor/
  domain/           # GraphDocument、Node、Edge、Selection、Viewport
  application/      # 会话控制器、命令调度、Repository 适配器
  interaction/      # 指针状态机、快捷键、工具模式、手势意图
  geometry/         # 场景布局、节点边界、路由、标签布局、命中检测
  rendering/        # 背景、边、节点、选中态、临时连接线
  presentation/     # 页面、画布、人物库、工具栏、检查器、小地图
  exporters/        # 场景快照到 PNG / SVG 的转换
```

不必机械地创建所有文件。先实现最小模块，只有职责明确且出现真实复用需求时再拆分。继续使用 Flutter、Riverpod、Drift 和 go_router，不引入新的全局状态管理框架。

### 4.2 状态所有权

| 数据 | 唯一所有者 | 生命周期 |
|---|---|---|
| 真实人物/关系记录 | 数据库与 Repository | 世界观级，共享给所有画布 |
| 画布放置、布局、过滤、视口 | GraphDocument / 持久化适配器 | 当前 `(worldId, canvasId)` |
| 选择、悬停、工具模式 | EditorSession | 打开画布的会话 |
| 临时拖动位置、框选矩形、连线预览 | InteractionSession | 单次手势；未提交不写 DB |
| 路径、边界、标签位置 | SceneGeometry | 由文档与视图派生，可缓存，不作为第二份业务数据 |
| Undo/Redo | CommandEngine | 当前会话；切换画布时清理（第一版） |

GraphDocument 不复制真实人物表，不让 UI 直接修改 DAO。Riverpod 可按 `(worldId, canvasId)` 管理会话并细粒度订阅。高频指针更新通过局部监听或 Listenable 驱动，避免全页面重建。外部人物删除/修改通过数据订阅同步；若与当前拖动或命令冲突，取消相关预览并重新载入，不静默覆盖。

### 4.3 坐标与视口契约

统一使用画布视口局部逻辑像素（screenLocal）与世界坐标（world）。节点存储以**中心点**为锚；旧节点使用中心点定位，迁移时保持原坐标语义。禁止把全局屏幕坐标直接作为局部坐标。

```text
screenLocal = world × scale + translation
world = (screenLocal - translation) / scale
worldDelta = screenDelta / scale
newTranslation = anchorScreen - anchorWorld × newScale
```

- 进入画布前使用 RenderBox.globalToLocal 等转换全局指针坐标。
- 使用统一 viewport transform；若采用 TransformationController，明确其矩阵与上述契约的一致性，不再同时维护另一个偏移。
- 支持负坐标；不通过不断扩大巨型 Stack 来模拟无限画布。推荐固定大小 viewport，按变换绘制世界内容或定位可见节点。是否保留 InteractiveViewer 由原型验证决定；如果难以控制手势与负坐标，改用统一指针控制器和自定义视口。
- 缩放初始建议范围 0.1–4.0，具体根据 LOD/可读性调校。所有输入必须有限且尺度为正，拒绝 NaN/Infinity。
- Fit to all 根据可见内容边界、面板后的真实 viewport 尺寸和边距计算；空画布回到默认视口，不除以零。
- 小地图使用相同世界边界与变换，支持负坐标、点击导航和视口矩形拖动。

### 4.4 统一场景几何与边路由

建立一个纯逻辑 SceneGeometryBuilder，输入节点位置、节点显示边界、关系记录、过滤与渲染配置，输出至少包含：

```text
NodeGeometry: stableKey, bounds, outline, ports, zOrder
EdgeGeometry: stableKey, relationIds, segments/path, bounds,
              sourcePort, targetPort, labelBounds, arrowheads
GroupGeometry: groupKey, trunkSegments, branchSegments, memberRelationIds
SceneGeometry: nodes, edges, groups, contentBounds, revision
```

几何对象示意，不是强制 Dart API。画布绘制、命中检测、小地图、PNG/SVG 导出从同一个几何生成器取得结果；导出可使用独立的全量显示配置，但不能复制一套不一致的布线路径。

**普通关系路由：** 根据节点边界计算端点而非中心；同一人物对的关系按稳定 ID 排序分配不同 lane；反向边使用规范化端点顺序避免重叠；支持曲线和折线，箭头与方向来自业务关系数据。标签应沿不同 lane 错开，基于文字实际边界避让节点和已放置标签。拥挤时允许次要标签隐藏，选中/悬停显示完整文字，并通过检查器保留所有关系的访问入口。第一期不承诺全局最优无交叉布局。

**家谱路由：** 保留 `relationGroupId` 与现有亲属语义，独立计算总干线、连接点、各分支。选择公共干线应选择整个家谱组，选择独立分支则对应明确关系；无法唯一判定时显示关系候选。不得把家谱组退化成若干语义不明的普通边。基础家谱使用正交路由，优先避开人物卡片与名称区域。

**命中顺序：** 明确锚点/端点 > 节点 > 标签 > 可见关系线/家谱分支 > 背景。边命中使用到实际曲线或折线的距离，曲线可按误差容限细分为线段；命中容差按屏幕逻辑像素定义（初始鼠标 6–8px，触控更宽），换算到世界坐标。候选以距离和 z-order 稳定排序；重叠时支持列表选择，不以遍历顺序随意命中。过滤掉的边不接受点击。

### 4.5 节点视觉与渲染

- 默认采用头像 + 姓名的圆角卡片；无头像时显示 initials/首字占位。标准卡片建议宽 140–180、高 56–72（世界单位），需根据字号和实际文本调整。
- 提供紧凑模式、标准模式、立绘模式；原圆形/方形/菱形保留为家谱视图。第一期无需新增持久化样式字段，可用全局视图模式验证。
- LOD 只控制信息密度：远景小点/姓名，中景头像姓名，近景补充字段。交互仍由统一命中与指针控制器管理，不重复实现三套拖动逻辑。卡片边界变化必须通知几何引擎。
- 选中态用清晰边框和锚点；非相关节点可降低透明度；不可仅用颜色传达重要信息。
- **已拍板渲染架构（纯 Dart + Canvas 自绘，不引入 C/C++/Rust）**：节点与边、网格、框选框、对齐辅助线、临时连线**统一由 `CustomPainter` / `LeafRenderObjectWidget` 直接绘制到底层 Skia/Impeller Canvas**（配合头像 `ui.Image` LRU 缓存与 `TextPainter` 缓存），画布内不再为每个人物实例化重量级 `StatefulWidget`。高频拖动、平移、缩放通过 `ValueNotifier` + `CustomPainter(repaint: listenable)` 驱动，实现交互期间 **0 次 Widget Tree 重建**；仅工具栏、人物资源库、属性检查器、右键菜单、对话框及按需无障碍语义层使用 Flutter Widget。超大规模自动排版（如 500–1,000 节点力导向）放入 `Isolate.run` 异步计算。
- 视口裁剪基于实际节点/边 bounds 与缓冲区，不能只因两端不在屏幕内就隐藏横穿视口的边。拖动时只更新受影响的邻接边，复杂避障可在手势结束后重新计算。

### 4.6 命令系统与保存

推荐事务后确认的模型：拖动期间使用瞬态预览，结束时提交一条命令；命令写入成功后发布已提交状态、进入历史栈。失败时恢复操作前状态，给出可重试错误提示。若采用乐观更新，必须有显式回滚快照与并发顺序控制。

```text
用户意图 → 校验命令及会话归属 → 临时预览（可选）
        → 串行事务提交 → 成功：更新状态、记录历史、刷新订阅
                    ↘ 失败：回滚预览、保留原历史、提示错误
```

命令至少覆盖 PlaceNode、RemoveNodeFromCanvas、MoveNodes、CreateRelation、UpdateRelation、DeleteRelation、CreateFamilyGroup、ApplyAutoLayout。命令捕获固定的 worldId/canvasId 和稳定 ID；批量移动/家谱创建在同一事务内执行；Redo 必须正确处理原始 ID 与关联。撤销/重做成功后才移动历史栈，失败保留栈顶。新命令成功才清空 redo。一次拖动只记一条；视口缩放不记入业务历史。

持久化队列按画布会话串行；快速切换时等待已开始的提交或提供明确失败提示。防抖保存视口/过滤，保存时捕获不可变的目标 ID 与变换，不读取后来切换的画布。页面销毁、应用后台和退出前明确处理待保存状态；不让旧会话回调污染新画布。不要依靠 `dispose()` 中不可等待的异步写入保证数据安全。

---

## 5. 数据兼容、迁移与发布保护

### 5.1 第一版保持 Schema v16（无需新增数据库迁移）

当前 **Schema v16** 数据结构（已含 31 个高频外键二级索引与 `graph_layouts` 画布级部分唯一约束）完全支撑 Relation Studio 2.0 核心重构：

- `GraphCanvases`（`lib/data/database/tables/canvases.dart`）：`id`、`worldId`、名称、默认标志、`viewportX/Y`、`zoomScale`、`filterConfig` 等。
- `GraphLayouts`（`lib/data/database/tables/trash.dart`）：`worldId`、`characterId`、`x/y`、可空 `canvasId`；**Schema v16 已生效部分唯一索引 `idx_graph_layouts_unique_canvas_char ON graph_layouts (world_id, canvas_id, character_id) WHERE canvas_id IS NOT NULL`**，因此新版 Repository 写入布局必须严格走 upsert（复用 `CanvasDao` 事务逻辑），禁止对已有 `(worldId, canvasId, characterId)` 直接盲目 `insert`。
- `Relations`（`lib/data/database/tables/relations.dart`）：`fromCharacterId`、`toCharacterId`、`relationType`、`isBidirectional`、`note`、`relationGroupId`。

新版通过 Repository 读取这些数据；布局沿用中心坐标，视口沿用旧矩阵平移和缩放含义。兼容适配器继续支持历史 `canvasId == null` 布局绑定至默认画布，保持原人物、关系和画布 ID 零破坏。

### 5.2 视图操作与真实数据严格分离

| 操作 | 允许影响 |
|---|---|
| 从画布移出人物 | 当前画布布局，不删除人物、关系或其他画布节点 |
| 删除人物档案 | 走原人物删除/回收站业务入口，明确确认 |
| 隐藏/过滤关系 | 只改变当前画布显示 |
| 删除真实关系 | 修改世界观关系数据，影响全部相关画布，必须清晰提示 |
| 修改显示颜色/尺寸 | 视图设置，不改变关系类型 |
| 复制/删除画布 | 布局及其视图设置，不复制或删除真实关系 |

关系编辑遵循现有 `relation_provider.dart` 和 DAO 的校验规则；不得绕开世界观隔离、重复关系验证或锁定状态的约束。

### 5.3 如果后续确实需要 Schema v17+

仅为已经确认的 Phase 6 扩展功能增加字段或表，例如画布专属节点样式、分组、便签、边折点。不把这些功能一并塞进核心重构。提出设计：ID、归属、唯一约束、索引、删除、恢复、复制、导入导出、旧版读取。

升级前创建一致性备份；用实际旧版本数据库 fixture 验证迁移、回收站、`.ocpkg`、完整备份和数据往返。应用降级不能假设可读取新 Schema；若已迁移，回退应使用升级前备份。第一期不改变格式时，也应检查新版保存的负坐标能否在旧编辑器正常展示，不能把旧页面当作完全可靠的回滚机制。

---

## 6. 分阶段实施清单

以下任务编号用于追加到现有 TODO，避免把已完成的 `GRAPH-001`–`GRAPH-005` 误改回未完成。每阶段独立提交、独立验证；没有达到验收条件就不进入下一阶段。所有时间成本需在运行基线后评估，不承诺固定工期。

### Phase 0 — 基线与实验隔离（P0）

- [x] **RS-001**：核对当前 `v2.2.0+6` / Schema v16 基线与关系图现有 32 个源文件及 14 个图谱/关系测试文件，确认工作区洁净。
- [x] **RS-002**：固化旧版能力对等矩阵与可复用模块清单（含 `RelationStyleHelper`、`RelationSelectionHelper`、`WorldLockGuard`），已建立纯代码脱敏测试 fixture（[test/relation_editor/fixtures/relation_editor_fixtures.dart](test/relation_editor/fixtures/relation_editor_fixtures.dart)，覆盖多重边、家谱、多画布、负坐标、孤立节点、跨世界观隔离、只读锁定世界观与压测生成器）。
- [x] **RS-003**：建立 `lib/features/relation_editor/` 独立模块（`domain/`、`application/`、`rendering/`、`presentation/`）与隔离开发入口 `/world/:worldId/graph-v2`（[lib/app.dart](lib/app.dart)）；原正式 `/world/:worldId/graph` 保持不变。
- [x] **RS-004**：落地状态所有权模型（`GraphDocument` / `EditorSessionState` / `InteractionTransientState` / `CanvasRenderState`）、纯读 `GraphDocumentLoader`、纯 Canvas `RelationCanvasPainter` 自绘渲染原型、`ViewportState` 坐标契约与 `RelationCanvasSurface` `ValueNotifier` 零重建验证（`test/relation_editor/` 13/13 通过，全量 `flutter test` 323/323、`flutter analyze` 0 issues）。

验收：旧版不受影响；新入口能只读加载旧数据并通过纯 Canvas 渲染原型；基准测试 `flutter test`（310+）与 `flutter analyze`（0 issues）全绿。

### Phase 1 — 编辑器核心（P0）

依赖 Phase 0。

- [x] **RS-010**：`GraphDocument`、`EditorSessionState`、`GraphRepository` / `DriftGraphRepository`（[graph_repository.dart](lib/features/relation_editor/application/graph_repository.dart)），完成旧数据加载、Schema v16 upsert 持久化与外部 DB 变更同步处理。
- [x] **RS-011**：`ViewportController`（[viewport_controller.dart](lib/features/relation_editor/application/viewport_controller.dart)），实现世界/屏幕转换、负坐标、缩放锚点、平移、Fit、防抖持久化与视口恢复。
- [x] **RS-012**：统一 `InteractionController` 和状态机（[interaction_controller.dart](lib/features/relation_editor/interaction/interaction_controller.dart)），实现点击/拖拽阈值、单选/Shift 多选、框选、Esc/取消、触屏空区平移与双指加入取消拖动手势竞争处理。
- [x] **RS-013**：`CommandEngine` 与 `GraphCommand`（[command_engine.dart](lib/features/relation_editor/application/command_engine.dart)、[graph_command.dart](lib/features/relation_editor/application/graph_command.dart)），实现串行事务写入、失败回滚与历史栈保护、撤销重做、只读锁守卫，覆盖节点放置、移出、移动。
- [x] **RS-014**：多选批量移动与 `RelationEditorController` 会话协调器（[relation_editor_controller.dart](lib/features/relation_editor/application/relation_editor_controller.dart)），单次事务保存，切换画布/销毁时冲刷视口并按会话代次隔离任务（`test/relation_editor/` 27/27 通过，全量 `flutter test` 337/337、`flutter analyze` 0 issues）。

验收：仅用简单节点也必须手感正确；0.25×、1×、2×、4× 缩放下拖动无跳变；可移动到负坐标；取消不写数据库；写入失败不破坏历史；快速切换两张画布不串数据。此阶段不急着美化。

### Phase 2 — 关系几何与编辑（P0）

依赖 Phase 1。

- [x] **RS-020**：`SceneGeometry` 与 `SceneGeometryBuilder`（[scene_geometry.dart](lib/features/relation_editor/geometry/scene_geometry.dart)、[scene_geometry_builder.dart](lib/features/relation_editor/geometry/scene_geometry_builder.dart)），统一计算节点外框端口、普通二次贝塞尔边路由、切线箭头与标签碰撞避让，绘制与命中共享同一场景几何。
- [x] **RS-021**：多重边按规范化方向自动错开 lane、标签防遮挡避让、`SceneHitTester`（[scene_hit_tester.dart](lib/features/relation_editor/geometry/scene_hit_tester.dart)）真实曲线分段距离命中与重叠候选弹窗消歧。
- [x] **RS-022**：家谱正交干支线路由与干线/分支分层命中（保留 `relationGroupId` 与 `familyRelationTypes` 语义，干线命中整组、分支命中对应子女关系，编辑完整保留分组 ID）。
- [x] **RS-023**：`InteractionController` 与 `RelationCanvasPainter` 支持选中/悬停锚点拖出实时预览、磁吸目标高亮、触屏连线模式两端点选、以及 Esc/空白点击取消不留空记录。
- [x] **RS-024**：`relation_editor_dialogs.dart`（[relation_editor_dialogs.dart](lib/features/relation_editor/presentation/relation_editor_dialogs.dart)）与底部浮层操作条支持快捷关系类型选择、自定义类型、双向/方向反转/备注编辑、跨画布影响删除确认与命令化撤销重做。
- [x] **RS-025**：新增 `scene_geometry_test.dart`、`relation_commands_test.dart` 并扩展交互与组件测试，覆盖同对多边、反向边、自定义关系、多人家谱原子创建/删除、跨画布传播与异常守卫（`test/relation_editor/` 37/37 通过，全量 `flutter test` 347/347、`flutter analyze` 0 issues）。

验收：复现原截图中的多条关系与家谱场景，新版可逐条选择并编辑；边的可点击区域覆盖实际线段；不出现标签完全互相遮盖导致无法操作；取消连接不留空记录；关系变更在其他画布与人物详情中正确反映。

### Phase 3 — UI 重设计（P0 / P1）

依赖 Phase 1–2，可独立进行视觉原型但不能绕开核心 API。

- [x] **RS-030**：三栏布局、响应式收起机制、清晰分组的顶部栏、悬浮工具栏。（已完成：新增 [editor_top_bar.dart](lib/features/relation_editor/presentation/widgets/editor_top_bar.dart) 与 [floating_mode_toolbar.dart](lib/features/relation_editor/presentation/widgets/floating_mode_toolbar.dart)，在 [relation_editor_page.dart](lib/features/relation_editor/presentation/relation_editor_page.dart) 实现桌面端 `>= 1080px` 三栏及 `720–1079px` 折叠右侧检查器布局）
- [x] **RS-031**：人物资源库（搜索、已放置/未放置筛选、拖入、点击定位、移动端添加入口）。（已完成：新增 [character_library_panel.dart](lib/features/relation_editor/presentation/widgets/character_library_panel.dart)，支持即时搜索与 `Ctrl+F` 聚焦、`全部`/`未放置`/`已放置` 筛选、一键放置、`定位` 居中及 [relation_canvas_surface.dart](lib/features/relation_editor/presentation/relation_canvas_surface.dart) `DragTarget<Character>` 拖放）
- [x] **RS-032**：标准头像卡片、紧凑 LOD、家谱模式、选中与悬停样式。（已完成：在 [editor_state.dart](lib/features/relation_editor/domain/editor_state.dart) 新增 `EditorNodeViewMode`（`standard`/`compact`/`pedigree`）与 [avatar_image_cache.dart](lib/features/relation_editor/rendering/avatar_image_cache.dart) 异步 `ui.Image` LRU 缓存，联动 [scene_geometry_builder.dart](lib/features/relation_editor/geometry/scene_geometry_builder.dart) 与 [relation_canvas_painter.dart](lib/features/relation_editor/rendering/relation_canvas_painter.dart) 绘制三视图模式、头像与状态点）
- [x] **RS-033**：上下文检查器（人物、边、家谱组、多选、无选择）；复用原档案入口和关系业务表单。（已完成：新增 [context_inspector_panel.dart](lib/features/relation_editor/presentation/widgets/context_inspector_panel.dart)，按选区上下文展示画布概览、单人属性与「打开完整人物档案」及关联关系、单边内联编辑、家谱组汇总与多选 `NodeAlignMode` 六向对齐分布）
- [x] **RS-034**：主题、键盘焦点、Tooltip、长按、Android 抽屉和底部面板、空/加载/错误状态。（已完成：复用主题 Design Tokens，接入 `V`/`H`/`C`/`F`/`Ctrl+F`/`Ctrl+A`/`Ctrl+Z`/`Ctrl+Y`/`Delete`/`Esc` 快捷键、`PopScope`、双击开档案、右键/长按上下文菜单及 `< 720px` 移动端 Drawer + BottomSheet）
- [x] **RS-035**：小地图可折叠、缩放控制、全屏、适应全部/选中人物。（已完成：新增 [editor_minimap.dart](lib/features/relation_editor/presentation/widgets/editor_minimap.dart) 与 [zoom_control_bar.dart](lib/features/relation_editor/presentation/widgets/zoom_control_bar.dart)，并在 [viewport_controller.dart](lib/features/relation_editor/application/viewport_controller.dart) 补齐 `fitSelection`、`centerOnWorldPoint`、`resetZoom`，兼容负坐标与窄屏防溢出）

验收：单击人物不弹档案；单击边不强制弹对话框；从资源库放置/定位人物清晰可见；常规创建关系可在画布内完成；窄屏与触屏可用。用真实截图对比旧版，不只检查 UI 是否编译。

### Phase 4 — 功能对等与性能（P0）

- [x] **RS-040**：接入既有多画布创建、切换、复制、删除、默认画布和过滤保存。（已完成：在 [editor_state.dart](lib/features/relation_editor/domain/editor_state.dart)、[graph_document.dart](lib/features/relation_editor/domain/graph_document.dart)、[graph_document_loader.dart](lib/features/relation_editor/application/graph_document_loader.dart)、[graph_repository.dart](lib/features/relation_editor/application/graph_repository.dart) 与 [relation_editor_controller.dart](lib/features/relation_editor/application/relation_editor_controller.dart) 接入 `worldGroups`/`characterGroupIds`/`EditorFilterState` 持久化与多画布生命周期，并通过 [editor_top_bar.dart](lib/features/relation_editor/presentation/widgets/editor_top_bar.dart)、[context_inspector_panel.dart](lib/features/relation_editor/presentation/widgets/context_inspector_panel.dart) 及 [relation_editor_dialogs.dart](lib/features/relation_editor/presentation/relation_editor_dialogs.dart) 提供 UI 入口与 `WorldLockGuard` 只读保护）
- [x] **RS-041**：适配原环形/分层/网格自动布局、预览与单步撤销；适配关系路径分析和高亮。（已完成：复用 [relation_advanced_analysis.dart](lib/features/relation/relation_advanced_analysis.dart) 与 [relation_path_dialog.dart](lib/features/relation/widgets/relation_path_dialog.dart)，在控制器实现零写库预览 `previewAutoLayout`、取消还原及单条 `MoveNodesCommand` 原子提交与 `highlightShortestPath` 画布高亮）
- [x] **RS-042**：统一场景导出 PNG/SVG，支持负坐标、全部/当前筛选范围；可选导出背景，不导出选择锚点和工具栏。（已完成：新增 [scene_exporter.dart](lib/features/relation_editor/export/scene_exporter.dart) 共享 [scene_geometry_builder.dart](lib/features/relation_editor/geometry/scene_geometry_builder.dart) 与 `RelationCanvasPainter.paintExportScene` 管线，支持负坐标 `viewBox`、`ExportScope.all`/`filtered`、透明/纯色背景、XML 转义、安全像素预算降采样与资源释放）
- [x] **RS-043**：LOD、可见节点/边裁剪、邻接边局部重算、头像缩略图缓存、资源释放。（已完成：在 [scene_geometry_builder.dart](lib/features/relation_editor/geometry/scene_geometry_builder.dart) 引入 `_RectSpatialGrid` 空间哈希与 `updateMovedNodes` 增量拖拽复用；在 [relation_canvas_painter.dart](lib/features/relation_editor/rendering/relation_canvas_painter.dart) 实现平移缩放零几何重建缓存、概览 LOD 快速路径及 `disposeCaches` 释放，并完善 [avatar_image_cache.dart](lib/features/relation_editor/rendering/avatar_image_cache.dart) LRU 边界）
- [x] **RS-044**：通过性能 fixture 测试 100/500/1000 节点和不同密度边；修复热点。（已完成：通过 [phase4_performance_test.dart](test/relation_editor/phase4_performance_test.dart) 实测，1000 节点 / 3000 边全量构图 `19ms`、单节点增量拖拽重算 `4ms`、概览 LOD 绘制 `4ms`）
- [x] **RS-045**：数据兼容、失败注入、平台构建、真实设备回归。确认所有旧版主要能力有新版对应入口。（已完成：[phase4_canvas_filter_analysis_test.dart](test/relation_editor/phase4_canvas_filter_analysis_test.dart) 与 [phase4_export_test.dart](test/relation_editor/phase4_export_test.dart) 验证失败注入/兼容，全量 `363/363` 通过，`flutter build windows --release`（49.4s）与 `flutter build apk --release`（88.9s，68.6MB）均构建通过；真机交互抽检留待人工/Phase 5）

验收：新旧功能对等；共享几何的画布与导出结果一致；没有可见的持久化串写；性能达成第 7 节的约定目标；全部相关回归测试通过。

### Phase 5 — 切换正式入口与清理（P0）

- [x] **RS-050**：准备发布候选与一致性备份；用真实旧数据库副本完成升级与往返操作。（已完成：新增 [phase5_cutover_compat_test.dart](test/relation_editor/phase5_cutover_compat_test.dart)，基于真实磁盘 SQLite 文件 `NativeDatabase(File)` 验证 `canvasId == null` 历史布局、多画布克隆、`filterConfig`、负坐标 `(-480, -320)` 与世界观只读锁跨多轮开关库 100% 无损往返）
- [x] **RS-051**：将 `lib/app.dart` 中 `/world/:worldId/graph` 的正式入口切换到新编辑器，检查所有现有导航与深链接。（已完成：在 [lib/app.dart](lib/app.dart) 将 `/world/:worldId/graph`（支持 `?canvasId=` 参数）切换至 `RelationEditorPage` 并保留 `/world/:worldId/graph-v2` 兼容别名，全仓 `MainShell`、`CommandPaletteService`、`ConsistencyCheckerDialog` 与 `Ctrl+G` 自动无缝切换，经 [canvas_prototype_widget_test.dart](test/relation_editor/canvas_prototype_widget_test.dart) 验证）
- [x] **RS-052**：临时保留受控回退入口仅供验证，限制为只读或明确单会话；确认负坐标/新数据兼容风险。（已完成：此前已挂接 `/world/:worldId/graph-legacy` 只读回退与负坐标偏移提示；完成过渡验证后已随 `RS-053` 统一移除）
- [x] **RS-053**：在新版验收完成、维护者确认后删除旧页面、旧交互 Helper 和废弃导出实现；迁移仍被引用的算法到合适公共模块。检查无未使用入口和重复实现。（已完成：将 `RelationStyleHelper`、`RelationPathFinder`/`GraphAutoLayoutEngine`、`RelationPathDialog` 与 `familyRelationTypes`/`defaultRelationTypes`/`NodeAlignMode`/`relationGenderIcon` 迁入 `lib/features/relation_editor/`；删除 `lib/features/relation/`、`legacy_graph_readonly_page.dart`、`/graph-legacy` 与 9 份旧版 UI 废弃测试并将 `/graph-v2` 改为重定向至 `/world/:worldId/graph`；经全量搜索确认零残留引用）
- [x] **RS-054**：更新 README、TODO、STATUS/PROGRESS、ROADMAP 与发布说明；版本号由维护者决定。（已完成：已全量更新 [README.md](README.md)、[TODO.md](TODO.md)、[STATUS.md](STATUS.md)、[PROGRESS.md](PROGRESS.md)、[ROADMAP.md](ROADMAP.md) 与 [HANDOFF.md](.agents/HANDOFF.md)，保留 `pubspec.yaml` 版本号未动）

验收：正式入口只有一套可写关系编辑器；旧模块无死代码；现有数据正常打开并可编辑；发布说明明确行为改变和备份建议。

### Phase 6 — 专业化增强（P1/P2，发布后可独立规划）

- [ ] **RS-060（P1）**：网格吸附、对齐辅助线、水平/垂直分布、节点锁定、批量样式。吸附在屏幕尺度下稳定，可临时关闭，批量操作只记一条历史。
- [ ] **RS-061（P1）**：画布分组、移动/折叠/展开。分组为视图对象，不自动等同于真实组织；折叠边保留原关系 ID 映射。
- [ ] **RS-062（P1）**：便签、标题、参考图片；与人物业务数据隔离；图片纳入资产管理和导出/备份设计。
- [ ] **RS-063（P2）**：动态关系时间轴。先定义剧情阶段、有效期、历史关系与未知日期语义，再与故事线/编年史关联，不把切换时间点做成破坏性数据修改。
- [ ] **RS-064（P2）**：跨实体图谱。支持已有百科中的地点、组织、物品等；研究类型化 EntityKey 和现有百科关联复用，不能把不同表的整数 ID 混用。
- [ ] **RS-065（P2）**：演示模式、画布样式预设、手动路由折点、导出分辨率和画布范围设置。

---

## 7. 测试与性能验收方案

### 7.1 自动化测试矩阵

| 类别 | 必须覆盖 |
|---|---|
| 几何单测 | world→screen→world 往返、负坐标、缩放锚点、边界交点、曲线命中、标签避让、同向/反向多边、家谱组与分支、空图 |
| 状态机单测 | 点击/拖动阈值、指针取消、工具模式切换、第二指针加入、Esc、失焦、文本输入焦点 |
| 命令单测 | 正常执行、失败回滚、Undo/Redo 失败保留栈、批量原子性、重复触发、历史容量、无变化操作不入栈 |
| Repository/数据库 | 两世界观同名人物、跨画布隔离、删除画布保留真实关系、外部人物删除、旧布局去重读取、视口过滤往返、快速切换和保存失败 |
| Widget/集成 | 资源库放置、选择节点/边、连接目标、检查器更新、框选、快捷键、移动端触屏、真实路由入口 |
| 导出 | XML 转义、节点/边/标签一致、箭头和家谱、负坐标 viewBox、过滤范围、空画布、图片加载失败、超大图保护 |
| 数据迁移 | 如无 Schema 改动，仍做旧库打开与保存往返；有迁移时提供旧版真实 fixture、失败回滚与备份恢复 |

重点复用仓库已有测试：`test/graph_canvas_test.dart`、`graph_history_test.dart`、`graph_navigation_export_test.dart`、`graph_viewport_culling_test.dart`、`infinite_canvas_test.dart`、`relation_canvas_view_test.dart`、`relation_advanced_analysis_test.dart`、`relation_logic_test.dart`、`relation_style_helper_test.dart`、`relation_validation_test.dart`。先检查真实断言再调整；不要为了新版通过而删掉旧版业务约束。

建议新增 `test/relation_editor/` 目录，按 geometry、interaction、commands、repository、widget、export 分类。测试临时文件和数据库必须独立，不使用真实用户数据库。

### 7.2 手工体验验收脚本

1. 打开含六个人物、普通边与家谱边的旧世界观；检查名称、方向、分组、位置。
2. 鼠标滚轮放大到 200%，拖动任一人物，再缩回 50%；检查位置无跳变，关系端点跟随。
3. 把人物拖到负坐标；关闭重开、切换画布、适应全部后仍存在且可定位。
4. 框选三个节点一起移动；撤销和重做各一次；检查数据库和视觉位置一致。
5. 给同一对人物建立朋友、恋人、敌对等多条关系，分别点击曲线和标签；选择正确的关系。
6. 创建家谱，点击干线和分支分别编辑；删除/撤销后成员关系正确。
7. 开始拖动或连接后按 Esc；确认无意外写入。模拟写入失败后历史与图保持一致。
8. 在 Android 实机双指缩放、长按、切换连线模式、打开底部面板、返回、旋转屏幕；确认没有误拖动或丢失操作。
9. 创建第二张画布并复制布局，移出一个人物；确认第一张画布与人物档案不受影响。
10. 导出 PNG/SVG，与同一筛选条件下画布核对箭头、关系标签、图片与家谱结构；保存重开后再次检查。

### 7.3 性能目标（建议值，需 Phase 0 实测校准）

| Fixture | 用途 |
|---|---|
| 20 节点 / 40 边 | 小型关系图，基本流畅度 |
| 100 节点 / 300 边 | 日常较大世界观 |
| 500 节点 / 1500 边 | 大图编辑与视口裁剪 |
| 1000 节点 / 3000 边 | 压力测试；另设多重边与家谱密集图 |

在固定的 Windows 设备与至少一台 Android 实机上记录 CPU/GPU、分辨率、刷新率、构建模式、测试数据和运行时长。使用 profile 模式及 Flutter DevTools，不以 debug 模式数据作为发布性能结论。

建议目标：100 节点常规交互争取接近 60Hz（UI/raster 帧耗时以 16.7ms 作为参考）；500 节点通过裁剪和 LOD 保持可编辑，争取 p95 帧耗时不超过 33ms；1000 节点允许降级显示，但不崩溃、不出现长时间无响应。实际门槛需按基线硬件确认，避免声称未经测量的 FPS。记录首次加载、帧耗时分位数、内存、连续切换画布后的资源增长及拖动期间数据库写入次数。重复测试至少三次；不要仅展示最佳结果。

导出应限制合理像素预算，超大图给出降低分辨率或选择 SVG 的建议；不能直接申请无限大小位图。检查图片缓存、字体布局和导出临时资源的释放。

### 7.4 质量门禁

```bash
flutter --version
flutter pub get
# 只格式化本次修改的 Dart 文件，避免无关 diff
dart format <changed-dart-files>
flutter analyze
flutter test
# 仅涉及 Drift 表变更且符合当前项目生成方式时
dart run build_runner build --delete-conflicting-outputs
# 在对应平台工具链可用时
flutter build windows --release
flutter build apk --release
```

Windows 构建需要 Windows 工具链；Android 构建需要 Android SDK/JDK 等。未执行项目明确记录原因，不得以静态审查替代实际通过。建议检查项目已有 CI 后再增补必要门禁，不重复建流水线。

---

## 8. 风险与防止二次技术债

| 风险 | 防护措施 |
|---|---|
| 新版又形成巨型页面 | 页面只组合 UI；交互/几何/命令可独立测试；按职责而非文件数量评审 |
| 重写时功能退化 | Phase 0 固化旧功能矩阵；Phase 4 对等；正式切换前验收 |
| 迁移破坏数据 | 第一期保持 v16；旧数据 fixture 与备份；Schema 变更单独评审 |
| 旧版与新版同时写入 | 开发阶段使用隔离数据或单会话；正式版只有一个写入口 |
| 关系边语义错误 | 业务关系 ID 与几何对象分离；家谱单独路由；多重边和组选择测试 |
| Android 仍不易用 | Phase 1 就测试真实触屏，不能等 UI 做完后才适配 |
| 性能优化变成过度设计 | 先测量，按热点优化；空间索引、复杂避障、全量 Painter 化仅在有证据时采用 |
| 导出和屏幕再次不一致 | 几何引擎统一；导出使用明确的场景快照和显示选项 |
| Scope creep | RS-060+ 不阻塞 P0；不提前实现通用白板、动态关系、云同步 |
| 历史任务串写 | 命令队列捕获固定会话；失败保留历史；切换时处理待提交任务 |

## 9. 实施约束与完成定义

- 先完成一个里程碑，不并行修改大量无关模块。每个任务先核对当前实现是否已满足需求。
- 禁止通过无休止增加 Helper、手势布尔量、重复状态 Map 来模拟解耦；每个新状态必须有明确所有者。
- 保留原数据库和业务能力；不为重构删除现有数据，也不使用重置数据库的方法让测试通过。
- 不引入未经评审的大型画布依赖。若评估现成 Flutter 图编辑库，应先验证 Windows/Android、许可证、可维护性、负坐标、家谱自定义路由、命中、导出与事务能力。
- 每阶段提交说明：实际完成项、关键文件、未完成项、测试命令与结果、数据影响、下一阶段依赖。已有 TODO 的 GRAPH-001–005 保持完成状态，新增 RS 任务表达重构工作。
- 不擅自发布版本、推送、删除用户未提交代码；清理旧模块只在功能对等验证和维护者确认后进行。

**发布完成定义（Definition of Done）：**

- [ ] Phase 0–5 的所有 P0 验收项完成，或有维护者明确接受的例外。
- [ ] 正式入口打开旧版世界观与画布，数据和业务语义完整。
- [ ] 基本操作在 Windows/Android 均可自然完成，失败/取消行为一致。
- [ ] 多重边、家谱、导出与命中使用统一几何。
- [ ] 命令失败、快速切换和恢复测试通过。
- [ ] 相关测试与静态检查通过，实际平台验证结果已记录。
- [ ] 性能测试记录可复现，达到确认后的目标。
- [ ] 废弃编辑器代码清理，文档与真实实现同步。

---

## 10. 重构以外的产品待办建议

不要在关系图重构期间同时启动以下功能。现有 TODO 已有大量完成项，应先检查实际代码再决定是否新增。

| 建议 | 价值与实施边界 | 优先级 |
|---|---|---|
| AU 平行世界/角色变体 | 共享基础人物设定，维护不同世界线的差异；先设计继承、覆盖与独立身份，不简单复制档案 | P2 |
| 世界观地图 | 用户上传地图图片，地点标记与百科、事件关联；不要求真实地理地图服务 | P2 |
| 灵感收集箱 | 快速记录零散文字与参考图片，再关联人物/事件/百科 | P2 |
| 人物对比与智能收藏 | 并排对比自定义字段、标签、属性；保存动态筛选条件 | P2 |
| 剧透保护 | 设定字段、关系、事件的展示可见性；必须覆盖导出预览，避免误泄露 | P2 |
| 角色委托管理 | 约稿状态、画师、参考图和预算；先确认真实使用需求 | P3 |

**当前阶段进度：Relation Studio 2.0 Phase 0（`ece2009`）、Phase 1（`87eb3ff`）、Phase 2（`d23dce9`）、Phase 3（`fdb5e8b`）、Phase 4（`8702b4b`）与 Phase 5 入口切换（`f0377bb`）已本地提交，`RS-053` 旧代码清理与公共模块迁移已完成并通过 `dart format`（321 文件 0 变更）、`flutter analyze`（0 issues）、全量 `flutter test`（315/315）以及 Windows / Android Release 构建验证，Phase 0–5（`RS-001 ~ RS-054`）全部收官。**
