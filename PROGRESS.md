# OC Manager 开发进度

## 技术栈
- Flutter + Riverpod + drift (SQLite ORM) + go_router
- 平台：Windows + Android
- GitHub：https://github.com/vusiif/oc_manager

## 当前版本
- **已发布版本**：`v2.3.0+7`（家族谱系图、Relation Studio 2.0、界面改版与数据安全整改）
- **开发中版本**：`3.0.0`（已完成备份上限放宽、检查更新代码、Android 正式签名与包名配置、CI 发版流程、审查修复、v2.3.0 备份的自动化迁移演练与界面重构；真机试用、实机搬家演练与发版流程试跑尚未进行，最新进度与测试数量见 [`STATUS.md`](STATUS.md)）

---

## 阶段性成果概览 (Milestones & Quality Bar)
- **数据库架构与迁移保障**：Drift ORM 统一 Schema v17（`graph_canvases.canvas_type` 隔离关系/家谱画布，含 31 个高频外键索引与画布级布局唯一约束），`safeAddColumn` 与 `safeCreateTable` 具备双模式列名比对 (`name` 与 `$name`) 及异常吸收，已验证 v1 / v6 / v15 / v16 到 v17 全路径迁移幂等无崩溃。
- **无限动态画布与手势互斥锁**：关系图谱解除物理视口限制（`constrained: false`），引入 `_isNodeInteracting` 手势互斥锁彻底解决平移抢夺；三级 LOD (`full`, `medium`, `overview`) 全部支持桌面右键与触屏长按，平移缩放无边界限制。
- **全工程单文件行数合规**：严格执行模块化拆分，保持高内聚低耦合；核心列表已全面虚拟化/分页。
- **资源安全与无泄漏生命周期**：移除已 EOL 的 `sqlite3_flutter_libs` 直连 `sqlite3` 3.x；补齐世界观只读防误改锁与回收站/导出包全量百科与故事线覆盖。
- **自动化测试套件**：当前测试总数、静态分析与格式化状态以 [`STATUS.md`](STATUS.md) 实时实测记录为准。

### 3.0 界面重构 (2026-12-31 · UI-001 · 零 Schema 变更)
- [x] **新外壳与页面**：世界观内用人物、关系、百科、时间线、故事五个入口，宽屏在左侧、窄屏在底部；其余功能收进“更多”。原来的侧栏树、命令面板和旧弹窗已移除，下文旧条目里提到的相关文件不再存在。
- [x] **统一搜索**：世界观、人物、词条、事件、故事与操作一处搜索，名字认拼音，操作认拼音和英文。
- [x] **图与大量内容**：关系图、家谱、网络图可缩放、拖动、查找；时间线与故事大纲只绘制看得见的部分。
- [x] **草稿与回收站**：草稿人物用虚线框区分，可隐藏；回收站保留天数可更改。
- [x] **收尾**：旧入口逐条核对，旧测试改为检查新界面，删除走不到的旧文件。
- [ ] 真机试用。

### Helium 全量审查整改闭环 (2026-12-24 · Batch A–D · 零 Schema 变更)
- [x] **Batch A（P0 热修与回收站自动清理）**：补全世界观专属模板外键快照清理、`trashActionsProvider` 随 `databaseProvider` 重建与恢复后路由重置、启动幂等 30 天过期回收站自动清理、`ProjectBackupService` 回滚顺序/SHA-256/核心表/流式打包加固、`AndroidManifest.xml` 关闭自动备份、修复命令面板 pop 竞态、知识网络空筛选死循环与拖拽重绘、以及 4 处下拉框断言崩溃；
- [x] **Batch B（数据安全隔离与领域引擎）**：`LoreRelations` 事务查重、`RelationActions.update` 保留分组并校跨界/自环、全链路补齐锁守卫与 `createdAt` 保护、`.ocpkg` `skip`/`overwrite` 与 `filterConfig` ID 重映射、剧本跨世界隔离、版本历史去重与单事务安全恢复、一致性解析与分析引擎公式修正、`PaletteExtractor` 原生释放；
- [x] **Batch C（Relation Studio 2.0 稳定性）**：修复 `switchCanvas` 外部同步断链、`saveViewport` 屏蔽自重载、单步复合拖拽撤销、交叉联姻拓扑与谱系缓存、`SceneHitTester` 家族徽章优先级、SVG 控制字符清理、文本焦点空格吞噬、触屏空白长按、头像等比解码、Android 顶栏 100px 防溢出及 11 处弹窗控制器生命周期；
- [x] **Batch D（UI/无障碍/CI/测试与包装卫生）**：全应用锁定只读态与异常反馈、海报/雷达图原生资源释放、侧栏/看板拖放隔离、搜索清空竞态、WCAG AA 对比度与大字号/360px 适配、v6/v12→v17 迁移测试、消除延时测试、Windows 元数据/`SetupIconFile`/CI Windows 测试与产物上传。

### 全链路性能优化闭环 (2026-12-12 · OPT-01 ~ OPT-06)
- [x] **图形渲染与力导向排布优化 (OPT-01 & OPT-02)**：`RelationCanvasPainter` / `PedigreeEdgePainter` 落地徽章 `TextPainter` O(1) LRU 缓存、去非选中态逐项高斯模糊、解析式单 `Path` 虚线与单遍前景分桶，1,000N/3,000E Full LOD 单帧由 `210.95ms` 降至 **`13.07ms` (-93.8%)**；`KnowledgeNetworkLayoutEngine` 改用 `Float64List`/`Int32List` + 空间哈希网格、`KnowledgeNetworkPainter` 落地概览 LOD 裁剪与 O(1) LRU 边标签缓存，1,000N 力导向排布由 `865.48ms` 降至 **`11.59ms` (-98.7%)**，1.0x/0.2x 帧耗时降至 **`0.71ms`/`2.03ms` (-99.5%+)**；
- [x] **大列表 UI 虚拟化与缓存 (OPT-03)**：`WorldTableView` 缓存过滤/排序结果并改用固定列宽表头 + `ListView.builder` 虚拟化与轻量状态菜单（千人首屏 `1,321ms → 547ms`、翻页 `767ms → 305ms`）；`TreeSidebar` / `WorldTreeNode` / `GroupTreeNode` 全面切换至 `CustomScrollView` + `SliverFixedExtentList.builder`（千人未分组节点展开 `1,135ms → 77ms`，**-93.2%**）；
- [x] **数据层查询、导入导出与谱系算法加速 (OPT-04 ~ OPT-06)**：设定集与 `.ocpkg` 导出查询按 `worldId`/分块 `isIn(450)` 下推且 `.ocpkg` 事务内批量 `db.batch` 写入（300C+200L 导入 `245.46ms → 85.76ms`，**-65.1%**）；磁盘 SQLite 启用 `WAL`/`synchronous=NORMAL`/`temp_store=MEMORY`/`cache_size=-16384`/`busy_timeout=5000`；`ConsistencyCheckerEngine.checkCharacter` 按需并发加载（`97.38ms → 4.56ms`，**-95.3%**）且 `Backlinks` 前置快速子串剪枝（`2.17ms → 0.70ms`）；`PedigreeAnalyzer` 与 `FamilyPedigreeLayoutEngine` 升级增量队列代际对齐与局部 `O(deg(a)×deg(b))` 减交叉（500N 家谱排布 `169.01ms → 21.46ms`，**-87.3%**）。

### 全栈质量、安全与架构审计整改闭环 (2026-12-11)
- [x] **安全与数据保真加固 (Batch 1)**：全链路写 Provider / `.ocpkg` `targetWorldId` / 回收站 / `DraftsPage` / `WorldKanbanView` 接入 `WorldLockGuard`；`ImageStorageService` 严格校验沙盒边界（拦截外部绝对/Windows UNC 路径与符号链接越界，修复同毫秒文件覆盖）；新增 `SafeZipSession` 流式防 Zip 炸弹与符号链接校验；`ProjectBackupService` 升级为 `OpenMode.readOnly` 真只读预览、SHA-256 与 Schema 版本校验、WAL-checkpoint + Staging 原子双回滚与 `SettingsPage` `databaseProvider` 失效重建；修复回收站丢失 `canvasType` / 多画布 `graphLayouts`、`TrashDao` 多画布键冲突、`GroupDao` 删除外键约束、HTML `ch.status` XSS、MD ZIP `.`/`..` 路径段与 YAML/SVG 转义；
- [x] **交互缺陷、窄屏适配与工程卫生 (Batch 2)**：修复移动端 Drawer 三连 `Navigator.pop`、置顶草稿重复渲染、`CharacterFieldRow` 漏 `await`、`WorldCard.onDelete` 误接编辑弹窗、看板拖拽误清其他分组并补齐触屏移组菜单；修复 `WorldTableView`、`KnowledgeNetwork`、`StoryWorkbench`、`RevisionHistoryDialog`、`WorldAnalytics`、`LoreEncyclopedia`、`Chronicle`、`ConsistencyChecker`、`LoreEntityDetail` 在 `360px` 窄屏下的横向溢出；对齐 `SettingsPage` `2.2.0` 版本号与暗色 `onSecondary` WCAG AA 对比度（7.94:1），清理死文件 `app_constants.dart` 并补充 `.gitignore` 规则；
- [x] **Relation Studio 架构瘦身与渲染优化 (Batch 3)**：拆解 `scene_geometry_builder.dart`（3,099→510）、`context_inspector_panel.dart`（2,258→307）、`relation_editor_dialogs.dart`（2,139→4 barrel）、`relation_canvas_painter.dart`（1,719→305）、`relation_editor_page.dart`（1,635→785）、`relation_editor_controller.dart`（1,615→962）；修复 `renameCanvas` 保留 `canvasType`、`watchExternalChanges` 按 `worldId` 过滤、编辑弹窗反转端点防静默覆写、一键整理/快捷加亲属单步复合撤销（含 `aliasPositions`）、`didUpdateWidget` 模式切换与保存刷盘、`PainterTextCache` O(1) LRU 与释放、`SelectiveRenderBuilder` 消除 60fps 侧栏/检查器无效重建及 `PedigreeAnalysisCache` 缓存；稳定化 `editor_session_repository_test.dart`。

### Relation Studio 2.0 重构与关系/家谱双图分离 (最新进度)
- [x] **现代精工创作工作台 UI 升级 · 阶段二（世界详情 / 人物档案 / Relation Studio 工作台壳层与浮层）**：精修 [`world_detail_page.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/world/world_detail_page.dart)（角色数徽章、`SegmentedButton` 视图切换、分段式工作台入口、只读防误改保护栏与发丝分割线节头）、[`character_detail_page.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/character/character_detail_page.dart)（Studio Dossier 人物档案主卡：性别/品牌左侧强调条、`84px` 立绘框、精致 `_DossierMetaPill` 属性标签及统一工具菜单）、[`editor_top_bar.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/widgets/editor_top_bar.dart)（52px 顶栏、分段 Undo/Redo 与面板开关、画布与锁状态胶囊）、[`character_library_panel.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/widgets/character_library_panel.dart)（胶囊筛选 Tab、内缩圆角角色行与左选中条）以及 [`floating_mode_toolbar.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/widgets/floating_mode_toolbar.dart) / [`zoom_control_bar.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/widgets/zoom_control_bar.dart) / [`editor_minimap.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/widgets/editor_minimap.dart) 统一精工浮层样式；
- [x] **现代精工创作工作台 UI 升级 · 阶段一（Design Tokens / AppTheme 控件底座 / 主壳与工作台首页）**：重塑 [`design_tokens.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/design/design_tokens.dart)（Studio Cobalt 主色、Warm Paper 浅色、Obsidian Graphite 无紫偏暗色及紧凑 4/6/8/12px 圆角体系）与 [`app_theme.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/theme/app_theme.dart)（手写 `ColorScheme` 禁用 `surfaceTint`，统一 `AppBar`/按钮/输入框/Chip/弹窗/菜单/Tooltip/SnackBar/Scrollbar 控件底座）；升级 [`main_shell.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/main_shell.dart)（52px 顶栏、分段世界观工具条与 `Ctrl+K` 命令触发胶囊）、[`tree_sidebar.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/sidebar/tree_sidebar.dart)（工作区树左指示条与无 `Colors.grey` 语义配色）、[`workspace_hub_view.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/shell/workspace_hub_view.dart)（去除紫色渐变横幅，改用精工工作台欢迎卡）、[`workspace_recent_section.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/shell/workspace_recent_section.dart) 及 [`world_card.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/design/components/world_card.dart) / [`oc_card.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/design/components/oc_card.dart) / [`empty_state.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/design/components/empty_state.dart)；
- [x] **家族谱系人性化设置重构 & 一键智能谱系整理（自然语言交互 / 行内建角 / 防交叉排布）**：[`PedigreeGenderRules`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/domain/pedigree_gender_rules.dart) 新增 `buildNaturalRelationOptions` / `describeNaturalEdge`；[`ContextInspectorPanel`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/widgets/context_inspector_panel.dart) 在严格保持 `relation` 关系工作台不变的前提下，将 `family` 检查器重构为极简“父母 / 配偶 / 子女”三张家庭卡片、点击切换的自然语言关系卡、未定向长幼一键提醒及默认折叠的“显示与图例 / 高级排布与诊断 / 筛选视图 / 特殊设定与高级”；[`relation_editor_dialogs.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/relation_editor_dialogs.dart) 与 [`RelationEditorController`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/application/relation_editor_controller.dart) 新增 `showQuickAddRelativeDialog` + `createCharacterAndPlace` 支持选人或原地新建角色并自动关联家庭与配偶；[`FamilyPedigreeLayoutEngine`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/analysis/family_pedigree_layout.dart) 新增 `computeFullLayout` 与相邻交换减交叉优化，`applyFamilyPedigreeLayout` 支持一键纳管未入图亲属并计算分身坐标，[`SceneGeometryBuilder`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/geometry/scene_geometry_builder.dart) 修复同对“配偶+性转”同居时的水平 `=` 婚姻线与上方拱形性转连线；
- [x] **家族谱系设置逻辑重构（性别约束/同源性转多节点/性转自交/自回环）**：新增 [`PedigreeGenderRules`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/domain/pedigree_gender_rules.dart) 实现双性别语义分类、按两端点性别严格过滤亲子预设（男-男禁用 `母女/母子/父女`，但男-女保留 `母子/父女/性转` 并支持选择 `母子/父女` 时自动对齐父母→子女端点）及同名角色自动消歧；新增“一键生成性转形态”工作流（同源同名不同性别独立节点 + 双向 `性转` 同源连线）与“添加自回环”（支持 `A→A` 自繁衍及多节点 `A(男)+A(女)→A(男)` 性转自交、因果闭环）；升级 [`PedigreeAnalyzer`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/analysis/pedigree_analyzer.dart)、[`PedigreeAliasPlanner`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/analysis/pedigree_alias_planner.dart)（修复 Rule C 直接自环重定向目标节点）及 `SceneGeometryBuilder` / Painter / SVG 导出；升级 `showCreateFamilyGroupDialog` 家谱单元向导（搜索、允许自回环开关、自动配偶配对、实时谱系预览标签）；
- [x] **家族谱系生物学性别形状框与关键人物分身节点 (`PedigreeAliasPlanner`)**：`family` 模式默认采用 68×68 居中生物学性别边框（`□` 男、`○` 女、`◇` 其他，内嵌头像与下方名字徽章）；新增确定性分身规划器 `PedigreeAliasPlanner`（自动识别跨代结合、多配偶高扇出中心人物与血缘回环，同时支持检查器“拆出分身简化连线 / 取消强制分身”和全局“关键人物分身简图”开关），主节点双层实线外框 + 实心 `①`、分身节点虚线外框 + 空心 `①` + 悬停/选中临时身份回响弧，Canvas 渲染与 SVG 导出同步支持且 `FamilyPedigreeLayoutEngine` 为分身预留独立槽位；
- [x] **选线高亮辨识度与复杂血缘谱系全面升级**：`RelationStyleHelper` / `RelationCanvasPainter` 改用语义提亮/压暗与外柔光+高对比白描边及实心高对比徽章（选中边/组顶层渲染，不再整条变紫）；新增 `PedigreeAnalyzer`（确定性破环、`baseGen` 预先识别跨代结合、精确祖先交集判定近亲与血缘回环）；升级 `FamilyPedigreeLayoutEngine`（hub 居中的伴侣簇、4 轮双向重心扫描与 PAV 无重叠 X 求解、独立家族横向分区）；`SceneGeometryBuilder` / Painter / SVG 导出统一支持教材式婚姻中点直连出干、同代近亲双横线 `=`、跨代侧走廊正交旁路、非相邻配偶桥接及血缘环/未定向边隔离标注，检查器接入“谱系结构诊断”与四色图例；
- [x] **关系图与家族谱系图双工作台分离（Schema v17）**：新增独立路由 `/world/:worldId/family-tree`、主壳顶栏与命令面板入口及顶栏互跳；通过 `graph_canvases.canvas_type` 隔离关系图（隐藏亲子线）与家族谱系图（聚焦父母/配偶/子女）；落地 `FamilyPedigreeLayoutEngine`（首次进图自动按代际分层 + 一键代际整理）、配偶婚姻连线、多走廊防穿卡家谱干支线以及选中节点“添加父母 / 添加配偶 / 添加子女”快捷操作；
- [x] **纯 Dart Canvas 核心与统一几何 (`RS-001 ~ RS-025`)**：`lib/features/relation_editor/` 落地世界/视口变换（支持负坐标）、`CommandEngine` 事务撤销重做、`WorldLockGuard` 只读保护、`SceneGeometry` 多边 lane + 家谱正交干支线路由与精准曲线命中；
- [x] **三栏响应式工作台、功能对等与性能优化 (`RS-030 ~ RS-045`)**：完成人物资源库（搜索/筛选/拖拽/定位）、三视图头像节点（`AvatarImageCache` LRU）、上下文检查器、可折叠小地图、多画布与 `filterConfig` 持久化、自动布局预览+单步撤销、最短路径高亮、PNG/SVG 统一场景导出及 1000 节点压测优化；
- [x] **正式入口切换与旧模块清理 (`RS-050 ~ RS-054`)**：`/world/:worldId/graph` 已切换为唯一可写关系编辑器（`/graph-v2` 重定向兼容），迁出公共算法与样式模块并完成实盘 SQLite 往返测试，清理 `lib/features/relation/` 与废弃旧 UI 测试，Windows / Android Release 双端打包通过；
- [x] **工作台 UX 与模板生态闭环**：完成 `UX-002`（最近访问与固定收藏）、`UX-003`（全应用快捷键与帮助面板）、`UX-004`（一键示例世界观）、`UX-006`（移动端 `Drawer` 抽屉、返回键分级回退与 APK 构建）及 `TPL-001/002`（纯字段模板导出导入与 5 套官方预设）。

---

## 已完成功能

### Relation Studio 2.0 架构演进与性能闭环 (v2.2.0)
- [x] **纯 Dart Canvas 统一工作台**：取代旧版 `lib/features/relation/` 与 `relation_graph_page.dart`，全面切换至 `lib/features/relation_editor/`（含 `/world/:worldId/graph` 人物关系图与 `/world/:worldId/family-tree` 家族谱系图双工作台）；
- [x] **几何路由、渲染缓存与视口裁剪**：支持负坐标无限画布、三级 LOD (`full`/`medium`/`overview`)、空间网格索引、O(1) LRU `PainterTextCache` 与 `SelectiveRenderBuilder` 局部刷新；
- [x] **模块化拆分与行数治理**：将几何路由、检查器、弹窗、绘制器、协调器全面拆分为高内聚子模块，全部保持在健康行数范围内。

### 故事工坊与篇章场景编排 (v2.1.0 升级 - STORY-001 ~ STORY-003)
- [x] **故事作品三级层级模型**：`StoryWorks`、`StoryChapters`、`StoryScenes`（Schema v15），与世界观强隔离；
- [x] **剧情场景看板与流式工作台**：场景卡片大纲管理、状态统计、字数统计、登场角色与发生地点强类型绑定；
- [x] **角色故事出场分析大盘**：登场频次排名、首次/末次出场场景溯源、角色出场深度透视；
- [x] **多格式剧本导出引擎**：支持脱机打印级 HTML 剧本与章节树 Markdown ZIP 打包。

### 知识网络多类型可视化 (v2.0.0 升级)
- [x] **知识图谱全域网状图 (`KnowledgeNetworkPage`)**：集成人物与百科实体，支持力导向聚类、分类着色、视口裁剪；
- [x] **实体相互关系网络 (`LoreEntityRelations`)**：支持势力间同盟、敌对、从属、贸易以及地缘边界推演。

### 设定版本历史与快照恢复 (v1.8.0 升级 - P2-03 闭环)
- [x] **实体快照历史表结构 (`EntityRevisions` 表，Schema v11)**：支持追踪角色小传与百科实体正文的历史变迁（字段包括 `id`, `worldId`, `entityType`, `entityId`, `title`, `content`, `charCount`, `createdAt`）；
- [x] **DAO 幂等去重与滚动修剪 (`RevisionDao`)**：自动比对最新历史内容，内容未发生实质变更时跳过写入；超出 `maxRetain`（默认 20 条）时自动修剪清理最早版本；
- [x] **安全快照归档与回滚恢复 (`RevisionActions`)**：在保存小传与百科正文时自动记录快照；一键恢复历史版本时，自动先将当前最新内容打快照归档，再行安全覆盖；
- [x] **版本历史弹窗与差分对比 (`RevisionHistoryDialog`)**：
  - 左侧版本时序列表（时间戳、字数统计、当前版本高亮标识）；
  - 右侧字数差值对比（绿色 `+N` / 红色 `-N`）与设定文本实时预览；
  - 设定小传操作区与百科词条详情顶栏快捷入口；
- [x] **全自动化测试套件扩充**：新增 `test/revision_history_test.dart`，总测试数达 **88/88 项全部 100% 绿色通过**。

### 设定一致性检查器 (v1.7.0 升级 - P2-02 闭环)
- [x] **纯规则一致性诊断引擎 (`ConsistencyCheckerEngine`)**：离线轻量规则引擎，覆盖生卒年矛盾、事件超出生存期、自环连线、情感矛盾关系、双向坏链断链、沙盒图片丢失、孤岛空白角色五维深度检测；
- [x] **健康指数评分大盘 (`ConsistencyCheckerDialog`)**：支持 0~100 动态健康得分计算、自洽等级评估、严重度过滤、具体证据切片展示与一键路由跳转定位；
- [x] **全自动化测试套件扩充**：新增 `test/consistency_checker_test.dart`，总测试数达 **84/84 项全部 100% 绿色通过**。

### 世界观百科实体库 (v1.6.0 升级 - P2-01 闭环)
- [x] **通用实体模型架构 (`LoreEntities` 表，Schema v10)**：突破单纯角色限制，扩展为包含地点、组织/阵营、种族、物品、能力/魔法、其他概念六大维度的通用实体知识库；
- [x] **结构化专有属性**：采用灵活安全的 JSON 键值对动态管理各实体的专有属性（如地点坐标、组织首领、物品品级、能力消耗等）；
- [x] **全景百科大厅 (`LoreEncyclopediaPage`)**：提供实时分类过滤 Chips、全域模糊搜索、自适应卡片流式网格与悬停微动效；
- [x] **词条详情与交互弹窗 (`LoreEntityDetailDialog` & `LoreEntityDialog`)**：支持图鉴封面上传、分类切换、属性管理与设定正文撰写；
- [x] **维基双链扩展 (`WikiLinkParser`)**：升级 `buildWikiSpans` 支持识别百科词条 `[[词条名]]`，以特异性分类图标与主题色胶囊渲染，点击瞬间弹出词条详情；
- [x] **全自动化回归测试套件升级**：新增 `test/lore_entity_test.dart`，总测试数达 **80/80 项全部 100% 绿色通过**。

### 稳定性、双轨备份与性能约束 (v1.5.2 升级 - P1 全部完成)
- [x] **导入文件系统与数据库事务原子性 (P1-01)**：解压写入受控沙盒临时暂存区，数据库事务异常时自动回滚并彻底清理所有已复制的沙盒孤儿图片；内置 2000 个文件、单文件 50MB、解压总量 500MB 防 Zip 炸弹安全保护。
- [x] **双轨备份与演练恢复 (P1-02)**：
  - **数据库快照**：基于 SQLite 原生 `VACUUM INTO` 导出紧凑且物理一致的 `.db` 文件；
  - **完整项目包**：将数据库、沙盒媒体文件夹（头像/画廊）与 `manifest.json` 元数据打包为单一 ZIP，带 SHA-256 完整性指纹校验；
  - **防灾还原点与损坏回滚**：恢复前自动生成 `.rollback_bak`，若解压或写入失败自动安全回滚至初始状态；
  - 设置页面提供结构化元数据预检卡片与危险覆盖提示。
- [x] **全局搜索升级与防竞态覆盖 (P1-03)**：
  - 引入 250ms 输入防抖与 `_queryVersion` 查询版本号，阻断并发旧请求覆盖最新输入结果；
  - 覆盖姓名、人设小传上下文切片、自定义字段、所属标签、组织阵营全域深度检索；
  - 支持世界观 + 创作状态组合过滤芯片；卡片就地显示匹配字段胶囊与状态徽标。
- [x] **关系图业务约束与去重 (P1-04)**：
  - **自连与跨界拦截**：底层阻断同一角色指向自身、阻断跨世界观角色连线（`ArgumentError`）；
  - **家谱亲属环校验**：阻断同一角色同时处于家谱父母与子女集合、阻断跨世界观成员；
  - **历史布局去重与批量事务写入**：`cleanupDuplicateLayouts` 清理历史多余坐标行，`batchSaveLayouts` 事务级 upsert 大幅提高多节点拖动与一键排列吞吐。
- [x] **测试套件扩充**：新增 `test/project_backup_test.dart`、`test/search_page_test.dart`、`test/relation_validation_test.dart`，总测试数达 **75/75 项 100% 绿色通过**。

### 数据完整性与隔离自愈 (v1.5.1 升级 - P0 闭环)
- [x] **目标世界观内同名冲突检测 (P0-01)**：`inspectPackage` 与 `importPackage` 将重名预检与冲突解决严格限定于目标 `targetWorldId` 内部，阻断跨世界观同名角色的误判、误覆盖与跨界映射；支持批量内重复名称自动递增消歧（`_resolveRenameCopy`）。
- [x] **关系分组 `relationGroupId` 完整导入与组重映射 (P0-02)**：`.ocpkg` 导入人际纽带时完整保留 `relationGroupId`，自动进行局部组映射以防止跨世界观碰撞，保持单亲、双亲、多子女家谱同组语义。
- [x] **单角色回收站关系快照与连线自愈 (P0-03)**：单角色软删除时，入边、出边、双向边、多重边及 `relationGroupId` 完整写入回收站快照；恢复时原子自愈人际连线，若对端角色已被永久物理删除则安全跳过，绝不触发 SQLite 外键约束异常。
- [x] **全自动化回归测试套件升级**：测试用例扩充至 **63/63 项 100% 绿色通过**。

### 出版与互通 (v1.5.0 升级 - Milestone 4 全部完成)
- [x] **出版级 HTML 单文件设定集 (`BookletExportService`)**：内置 A4 打印优化、自绘纯 SVG 矢量雷达图、小传 `[[角色名]]` 胶囊标记、Base64 内嵌立绘，脱机即看，浏览器 Ctrl+P 导出 PDF。
- [x] **Markdown 文档树归档 (.zip)**：Obsidian / Notion 兼容，包含 `index.md` 目录索引、YAML Frontmatter 元数据、相对图片引用与关系网络拓扑。
- [x] **独立数据分享包 (`.ocpkg`)**：一键打包导出全部数据与沙盒资源，支持预检与三维冲突解决策略（`renameCopy` / `overwrite` / `skip`）。

### 矩阵与分析 (v1.4.0 升级 - Milestone 3 全部完成)
- [x] **泳道看板视图 (Kanban View)**：按创作状态（构思/细化/定稿/归档）或阵营组织分列，支持拖拽卡片实时流转。
- [x] **多维表格矩阵 (Table View)**：Notion / Airtable 式高密度信息网格，支持排序、就地快速修改状态与过滤。
- [x] **全景数据大盘与度中心性分析 (`WorldAnalyticsEngine`)**：自绘环形图占比统计，图网络度中心性（Degree Centrality）自动计算核心纽带人物（Hubs）榜单。

### 叙事与编年史 (v1.3.0 升级 - Milestone 2 全部完成)
- [x] **世界大事件编年史大厅 (`ChroniclePage`)**：支持公历与虚构纪元标记，提供 6 大分类与 1~3 星重要度筛选。
- [x] **角色生平时间线 (`CharacterTimelineSection`)**：挂载于人物详情页的垂直流动时间轴。
- [x] **维基双向链接引擎 (`WikiLinkParser`)**：`[[角色名]]` 双链解析、快捷候选气泡插入与反向引用面板（Backlinks）。

### 视觉与属性 (v1.2.0 升级 - Milestone 1 全部完成)
- [x] **六维属性战力/性格雷达图 (Stats Radar Chart)**：自定义 3~8 个维度、多套预设属性模板、实时变形预览。
- [x] **角色专属画廊与差分管理 (Costume & Expression Gallery)**：多立绘/表情差分管理、手势缩放灯箱预览、Top 5 调色盘主色 Hex 提取。
- [x] **人设排版长图海报导出 (Character Poster Generator)**：4 大主题视觉风格（现代杂志/传奇卷轴/赛博霓虹/绝密档案），无损长图海报导出（1x/2x/3x）。

### 基础架构与设计系统 (v1.1.0 升级)
- [x] 项目初始化：Riverpod + drift + go_router
- [x] 数据库 schema v6（自动迁移）
- [x] 全局设置：主题切换（浅色/深色/跟随系统）、基本信息字段配置
- [x] **设计系统规范 (`DesignTokens`)**：Indigo 品牌色、男女/多元性别语义色、间距阶梯 (`AppSpacing`)、圆角阶梯 (`AppRadius`)
- [x] **全局主题重构 (`AppTheme`)**：深度定制浅色与暗色模式卡片、弹窗、顶栏分割线与微动效
- [x] **高保真复用组件**：`OcCard` (悬停动态光晕/微标)、`OcAvatar` (本地立绘与首字兜底)、`EmptyStateView` (引导空状态)、`showConfirmDialog` (统一二次确认)
- [x] **桌面信息架构重构 (`MainShell`)**：AppFlowy 风格三栏布局、动态面包屑指示器（`工作台 > 世界观 > 分组 > 人物`）、世界观卡片网格 Hub 首页

### 世界观管理
- [x] CRUD、锁定
- [x] 世界观卡片网格 Hub 与详情页
- [x] 跨世界观数据隔离校验（阻止跨世界观将角色加入异属分组或关联）

### 人物管理
- [x] CRUD、收藏、置顶、状态（正式/草稿）
- [x] 性别字段（男/女/自定义）
- [x] 详细描述字段（大文本，失焦自动保存）
- [x] 自定义字段（附加信息）
- [x] 角色对话框：创建/编辑，含性别选择与本地立绘实时上传
- [x] 角色详情页：Hero 立绘头像 + 基本信息 + 附加字段 + 标签 + 分组 + 详细描述 + 关系
- [x] **本地立绘沙盒存储 (`ImageStorageService`)**：相对路径持久化，防跨机迁移失效
- [x] 字段模板套用与模板管理 UI

### 分组系统
- [x] 分组 CRUD（世界观下的分组）
- [x] 人物多对多分组（一个人物可属于多个分组）
- [x] 分组 FilterChip 选择器（人物详情页）
- [x] 拖拽人物到分组/世界观节点
- [x] 批量设置分组事务保障与跨世界观隔离强拦截

### 侧栏导航（3.0 起由五个入口与顶部分组筛选代替）
- [x] 可折叠侧栏树：世界观 → 分组 → 人物
- [x] 未分组人物直接显示在世界观节点下
- [x] 点击世界观：右侧显示全部人物
- [x] 点击分组：右侧显示该分组人物
- [x] 点击人物：右侧显示人物详情
- [x] 侧栏可收起/展开

### 标签系统
- [x] 创建、选择、删除标签
- [x] 标签管理页面
- [x] 人物标签选择器

### 搜索
- [x] 按名称搜索人物
- [x] **路由直达修复 (B-01)**：点击搜索结果直接跳转人物详情页 (`/world/:worldId/character/:characterId`)

### 草稿箱
- [x] 显示草稿状态人物，可转正式/删除

### 回收站与数据恢复 (v1.1.0 升级)
- [x] 软删除（人物/世界观删除时存入回收站）
- [x] 恢复、永久删除、清空
- [x] 删除时间和自动清理倒计时
- [x] **全量关联快照级联事务 (D-02)**：删除角色时，字段、标签、分组映射、画布坐标全量打包快照并级联清理；恢复时 100% 等价还原所有子数据

### 数据备份与恢复 (v1.1.0 升级)
- [x] **SQLite 在线一致性备份 (D-01)**：采用 `PRAGMA wal_checkpoint(FULL)` + `VACUUM INTO` 导出事务一致独立快照
- [x] **安全还原点与回滚机制**：恢复数据前自动创建 `.rollback_bak` 还原点，执行 `PRAGMA integrity_check` 完整性校验，异常自动原子回滚并清理 WAL/SHM 文件

### 关系图谱与家谱树 (v1.1.0 升级)
- [x] 侧栏拖放式画布（从侧栏拖出，在画布上移动）
- [x] 网格背景
- [x] **连线实时跟随刷新 (G-01)**：引入 `_graphRevision` 状态计数，节点拖动时光速重绘所有关联边
- [x] **反向边与切线方向修正 (G-02)**：按单条边真实起止人物独立计算切线方向与箭头指向，单向/双向/多重弧线无混淆
- [x] **异步竞态保护 (G-03)**：等待数据库布局加载完成后增量同步坐标，不被空布局冲刷
- [x] **精确外框几何算法 (G-04, `GraphGeometry`)**：根据男性（方形）、女性（圆形）、其他（菱形）精确计算切线边界交点，箭头贴紧轮廓，不穿透内部
- [x] **单亲与复杂家谱支持 (G-05)**：完整支持单亲及双亲家族分支总线绘制
- [x] **标签暗色自适应 (G-07)**：圆角微徽标自适应深色主题，消除突兀白底
- [x] **连线点击选中与快捷管理**：点击关系连线/标签呈现光晕高亮，弹出快捷管理弹窗（双向切换、反转箭头、编辑备注、安全删除）
- [x] **节点悬停手柄直连建关系**：鼠标移入节点显示 `+` 锚点，拖拽连线至目标节点直接创建关系
- [x] **自适应居中与缩放 (Fit to View)**：一键平滑自适应全图节点
- [x] **无损 PNG 导出**：基于 `ui.PictureRecorder` 自动计算边界裁剪，一键导出高清关系图图片

### 打包发布
- [x] Windows 安装包（Inno Setup）
- [x] Android APK
- [x] GitHub Release v1.0.0
- [x] 全套自动化测试用例通过（当前数量见 [`STATUS.md`](STATUS.md)）

---

## 数据库 Schema 历史

| 版本 | 变更 |
|------|------|
| v1 | 初始表 (Worlds, Characters, Relations, Tags, CharacterTags, CharacterFields, Trash, GraphLayouts) |
| v2 | Relations 加 relationGroupId |
| v3 | Characters 加 gender |
| v4 | Characters 加 description |
| v5 | 新增 Settings + BasicInfoFields 表 |
| v6 | 新增 Groups + CharacterGroups 表 |
| v7 | 新增 CharacterStats (六维数值属性维度与极值) |
| v8 | 新增 CharacterGalleries (差分画廊相册与主立绘标记) |
| v9 | 新增 TimelineEvents (编年史与角色生平时间线大事件) |
| v10 | 新增 LoreEntities (世界观通用百科实体表) |
| v11 | 新增 EntityRevisions (设定版本历史快照表) |
| v12 | 新增 GraphCanvases 多命名画布表；GraphLayouts 增加 canvasId |
| v13 | LoreEntities 增加 parentId 层级；新增 LoreRelations 人物-百科稳定关联表 |
| v14 | 新增 LoreEntityRelations 百科实体间外交/空间/血脉关系表 |
| v15 | 新增 StoryWorks / StoryChapters / StoryScenes 故事创作工坊三级表 |
| v16 | 清理 GraphLayouts 重复坐标并补充 31 个高频外键二级索引与画布级唯一索引 |
| v17 | GraphCanvases 增加 canvasType (`relation` / `family`) 隔离关系图与家族谱系图 |

---

## 后续长线规划（详见 `TODO.md`）
- 历史阶段二 / 阶段三项（P1-01 ~ P1-04、P2-01 ~ P2-03）已全部交付闭环。
- 当前待调研远期议题（Research Only，需先设计评审再开发）：`SYNC-001` 跨设备记录级同步、`SEC-001` 本地加密、`AI-001` 只读 AI 设定问答、`ECOSYS-001` 扩展接口。
