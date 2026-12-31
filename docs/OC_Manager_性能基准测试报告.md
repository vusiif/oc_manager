# OC Manager 性能基准测试报告 (Baseline · v2.2.0+6)

> **测试时间**：2026-12-12  
> **代码基线**：`main` @ `c321e77`（Flutter `3.47.7` stable / Dart `3.13.5` / Drift `2.22.1` + `sqlite3` `3.x` / Schema `v17`）  
> **运行环境**：Windows 11（`flutter test` JIT VM + `NativeDatabase.memory()` / 临时磁盘 SQLite）  
> **复现命令**：`flutter test tool/perf_benchmark.dart --reporter expanded`  
> **工程质量基线**：`flutter analyze` 0 issues（26.6s）；全量测试 `flutter test --reporter compact` **404 / 404** 通过（约 58s，Runner 总耗时 1m3s）

---

## 一、全链路性能测试汇总表

### 1. 工程测试与分发产物体积基线

| 类别 | 指标项 | 实测数据 | 备注 / 观察 |
| :--- | :--- | :--- | :--- |
| 静态分析 | `flutter analyze` | **0 issues / 26.6s** | 全仓无警告 |
| 自动化测试 | `flutter test --reporter compact` | **404 / 404 通过 (~58s)** | Runner 总耗时 1m3s |
| Windows 产物 | `dist/windows/` 免安装目录（16 文件，2026-12-11） | **34.31 MiB** (`35,973,023 B`) | 含 `flutter_windows.dll` (20.29 MiB)、`app.so` (11.17 MiB)、`sqlite3.dll` (1.59 MiB) |
| Windows 安装包 | `Output/OCManager_Setup_v2.2.0.exe`（2026-12-06） | **11.98 MiB** (`12,559,947 B`) | Inno Setup 单文件包 |
| Android 产物 | `dist/android/oc_manager-release.apk`（2026-12-07） | **67.77 MiB** (`71,056,938 B`) | 未按 ABI split 构建，含全 ABI 原生库 |

---

### 2. 数据库持久化、检索与备份层 (SQLite / Drift Schema v17)

| 模块 | 测试项与数据规模 | 中位数 (Median) | 均值 (Mean) | 最小 / 最大 (Min ~ Max) | 样本数 | 评价 |
| :--- | :--- | ---: | ---: | ---: | ---: | :--- |
| 批量写入 | 内存库播种 (1000C + 1500R + 1000E + 500L) | **244.49 ms** | 244.49 ms | 244.49 ~ 244.49 ms | 1 | 事务批插高效 |
| 批量写入 | 磁盘默认连接播种 (1000C + 1500R + 500L) | **166.10 ms** | 166.10 ms | 166.10 ~ 166.10 ms | 1 | 注意 `_openConnection()` 未显式启用 `WAL` / `synchronous=NORMAL` |
| 索引查询 | `CharacterDao.getCharactersByWorld(1000)` 内存 | **12.19 ms** | 12.25 ms | 11.45 ~ 13.12 ms | 5 | 良好 |
| 索引查询 | `CharacterDao.getCharactersByWorld(1000)` 磁盘 | **11.33 ms** | 11.53 ms | 10.79 ~ 12.69 ms | 5 | 良好 |
| 索引查询 | `RelationDao.getRelationsByWorld(1500)` | **25.49 ms** | 25.80 ms | 24.18 ~ 27.90 ms | 5 | 走 `INNER JOIN characters`，仍有优化空间 |
| 索引查询 | `TimelineDao.getEventsByWorld(1000)` | **8.33 ms** | 8.46 ms | 7.46 ~ 9.67 ms | 5 | 良好 |
| 索引查询 | `LoreDao.getEntitiesByWorld(500)` | **7.10 ms** | 6.85 ms | 5.99 ~ 7.59 ms | 5 | 良好 |
| 深度搜索 | `CharacterDao.searchCharactersDeep(1000)` | **0.93 ms** | 1.21 ms | 0.90 ~ 1.95 ms | 5 | 极佳 |
| 全局搜索 | `GlobalSearchService.searchAll(2500+)` | **3.28 ms** | 3.35 ms | 2.85 ~ 3.92 ms | 5 | 极佳 |
| 数据备份 | `ProjectBackupService.exportDatabaseSnapshot` (`VACUUM INTO`) | **7.66 ms** | 8.00 ms | 7.41 ~ 8.94 ms | 3 | 极佳 |
| 项目打包 | `ProjectBackupService.exportFullProjectBundle` (`.zip`) | **32.09 ms** | 41.00 ms | 29.89 ~ 61.00 ms | 3 | 无媒体文件场景下很快 |

---

### 3. 关系图与家谱工作台 (Relation Studio 2.0)

> 视口固定为 `1280×800`；Full LOD 测试点 `scale=1.0`，Overview LOD 测试点 `scale=0.16`。

| 操作 | 100N / 300E (Median) | 500N / 1500E (Median) | 1000N / 3000E (Median) | 60fps 帧预算对比 (16.67ms) |
| :--- | ---: | ---: | ---: | :--- |
| `GraphDocumentLoader.load` | **6.69 ms** | **29.18 ms** | **74.01 ms** | 一次性加载可接受，千节点可进一步并行查询 |
| `SceneGeometryBuilder.build` (全量建图) | **3.69 ms** | **5.71 ms** | **16.98 ms** | 优秀（千节点仅略超单帧） |
| `SceneGeometryBuilder.updateMovedNodes` (单节点拖拽) | **0.69 ms** | **1.65 ms** | **6.37 ms** | 极佳（远低于 16.67ms） |
| `RelationCanvasPainter.paint` (**1.0x Full LOD**) | **17.02 ms** | **64.25 ms** | **210.95 ms** | **🔴 严重超标**：100N 已超 16.67ms；1000N 跌至 ~4.7 FPS |
| `RelationCanvasPainter.paint` (**0.16x Overview LOD**) | **0.91 ms** | **2.65 ms** | **5.53 ms** | 极佳 |
| `SceneHitTester.hitTestAll` | **0.02 ms** | **0.11 ms** | **0.20 ms** | 极佳 |
| `GraphAutoLayoutEngine` (`circular`) | **0.06 ms** | **0.30 ms** | **0.46 ms** | 极佳 |
| `GraphAutoLayoutEngine` (`hierarchical`) | **0.26 ms** | **2.10 ms** | **5.27 ms** | 极佳 |
| `RelationPathFinder.findShortestPath` (BFS) | **0.03 ms** | **0.17 ms** | **0.24 ms** | 极佳 |
| `FamilyPedigreeLayoutEngine.computeFullLayout` | **9.38 ms** | **169.01 ms** | — | **🟡 中等偏慢**：500N 约 169ms |
| `SceneExporter.exportSvgString` | **7.42 ms** | **20.57 ms** | — | 良好 |
| `SceneExporter.renderPngBytes` | **786.09 ms** | **1516.89 ms** | — | **🟡 较慢**：主线程全场景光栅化 + PNG 编码 |

---

### 4. 知识网络视图 (Knowledge Network · LORE-007)

> 2026-12-31 起，`knowledge_network_painter.dart` 与 `knowledge_network_page.dart` 已移除，网络图改由 `lib/features/world/widgets/graph_viewport.dart` 绘制；下表中 `KnowledgeNetworkPainter` 的数字只作历史记录。新图的数字见 `docs/UI重构收尾计划.md` 的 R3。

| 操作 | 200N / 500E (Median) | 500N / 1200E (Median) | 1000N / 2500E (Median) | 评价 |
| :--- | ---: | ---: | ---: | :--- |
| `KnowledgeNetworkLayoutEngine` (`galaxy`) | **0.10 ms** | **0.14 ms** | **0.14 ms** | 极佳 |
| `KnowledgeNetworkLayoutEngine` (`force` · 60 轮) | **73.69 ms** | **226.17 ms** | **865.48 ms** | **🔴 卡顿瓶颈**：同步 `O(N²)` 物理循环阻塞 UI 线程近 0.87s |
| `KnowledgeNetworkPainter.paint` (1.0x 裁剪后) | **6.60 ms** | **47.42 ms** | **175.15 ms** | **🔴 严重超标**：500N/1000N 单帧超时（47ms / 175ms） |
| `KnowledgeNetworkPainter.paint` (0.2x 全局概览) | **13.20 ms** | **98.37 ms** | **397.00 ms** | **🔴 严重超标**：1000N 单帧达 397.00ms（< 3 FPS） |

---

### 5. 一致性检查、数据分析、维基双链与版本 Diff

| 模块 | 测试项与规模 | 中位数 (Median) | 均值 (Mean) | 最小 / 最大 (Min ~ Max) | 评价 |
| :--- | :--- | ---: | ---: | ---: | :--- |
| 一致性检查 | `checkWorld(1000C + 1500R + 1000E + 500L + 100S)` | **167.06 ms** | 167.15 ms | 162.87 ~ 171.53 ms | 🟡 尚可，但存在重复正则与全库扫描 |
| 一致性检查 | `checkCharacter(千人世界单角色)` | **97.38 ms** | 96.37 ms | 91.54 ~ 99.36 ms | **🟡 偏慢**：单角色检查仍全量加载千人/事件/百科及跨世界名称 |
| 数据大盘 | `WorldAnalyticsEngine.analyze(1000C, 1500R)` | **1.49 ms** | 1.39 ms | 0.99 ~ 1.51 ms | 极佳 |
| 维基双链 | 1,000 人物小传全扫描 (`Backlinks`) | **2.17 ms** | 2.32 ms | 2.03 ~ 2.72 ms | 短小传下仅 2.2ms，但依赖正则建 `Set`，长小传场景随字数线性上升 |
| 版本 Diff | `TextDiffUtil.computeLineDiff` (300×300 行 LCS) | **1.34 ms** | 3.06 ms | 1.00 ~ 10.39 ms | 良好 |
| 版本 Diff | `TextDiffUtil.computeLineDiff` (750×750 行快速路径) | **0.34 ms** | 0.49 ms | 0.32 ~ 1.10 ms | 极佳 |

---

### 6. 出版导出、分享包导入与图像色卡提取

| 模块 | 测试项与规模 | 中位数 (Median) | 均值 (Mean) | 最小 / 最大 (Min ~ Max) | 评价 |
| :--- | :--- | ---: | ---: | ---: | :--- |
| HTML 设定集 | `BookletExportService` HTML (300C, 600R, 200E, 200L) | **67.38 ms** | 59.84 ms | 44.48 ~ 67.65 ms | 🟡 注意：当前无过滤地拉取全库 `stats`/`galleries`/`relations` |
| MD ZIP 设定集 | `BookletExportService` Markdown ZIP (同上) | **86.89 ms** | 90.12 ms | 82.92 ~ 100.55 ms | 🟡 同上，多世界观共存时存在多余全表读取 |
| `.ocpkg` 导出 | `OcPackageService.exportWorldPackage` (300C, 200L) | **55.27 ms** | 62.56 ms | 31.54 ~ 100.88 ms | 🟡 同样存在 `select(relations).get()` 全库拉取 |
| `.ocpkg` 预检 | `OcPackageService.inspectPackage` (300C, 200L) | **24.10 ms** | 29.78 ms | 13.17 ~ 52.06 ms | 良好 |
| `.ocpkg` 导入 | `OcPackageService.importPackage(renameCopy)` (300C, 200L) | **245.46 ms** | 245.46 ms | 211.94 ~ 278.99 ms | 🟡 逐行 `insert` 而非批量 `batch` 插入 |
| 图像提色 | `PaletteExtractor.extractFromBytes` (512×512 PNG) | **5.56 ms** | 5.73 ms | 2.31 ~ 10.95 ms | 极佳 |

---

### 7. UI 组件树构建与交互响应 (Widget Test @ 1,000C / 500L)

| 页面 / 视图 | 测试场景 | 实测耗时 | 评价 |
| :--- | :--- | ---: | :--- |
| `WorldDetailPage` (Cards) | 1,000 人物卡片流首屏 `pumpAndSettle` | **892 ms** | 🟡 接近 0.9 秒（已虚拟化，主要消耗在流加载与首帧布局） |
| `WorldTableView` | 1,000 人物多维表格首屏 `pumpAndSettle` | **1,321 ms** | **🔴 偏慢**：首帧超 1.3 秒 |
| `WorldTableView` | 1,000 人物表格 **翻页** (`下一页` -> `pumpAndSettle`) | **767 ms** | **🔴 严重卡顿**：翻一页耗时 767ms，每次 `build()` 重跑全量过滤、排序与性别集合 |
| `WorldKanbanView` | 1,000 人物按状态 4 列看板首屏 `pumpAndSettle` | **362 ms** | 🟢 较快（列内已使用 `ListView.builder`） |
| `LoreEncyclopediaPage` | 500 百科词条首屏 `pumpAndSettle` | **122 ms** | 🟢 流畅 |
| `TreeSidebar` | 展开含 **1,000** 未分组角色的世界观节点 | **1,135 ms** | **🔴 严重卡顿**：`WorldTreeNode` 用 `Column` 一次性实例化全部子节点 |

---

## 二、已定位核心性能瓶颈与优化优先级

通过源码核对与本次实测数据交叉验证，当前最影响大世界观流畅度（P0/P1）的瓶颈集中在以下 6 处：

### P0（直接导致 4~15 FPS 掉帧或近 1 秒 UI 阻塞）

1. **Relation Studio 2.0 Full LOD 绘制超时 (`17.02ms` @ 100N → `210.95ms` @ 1000N)**
   - **定位**：[`pedigree_edge_painter.dart`](../lib/features/relation_editor/rendering/pedigree_edge_painter.dart) 与 [`relation_canvas_painter.dart`](../lib/features/relation_editor/rendering/relation_canvas_painter.dart)
   - **根因**：
     1. 关系标签 `badgePainter` 未缓存，每帧为所有可见边反复执行 `TextPainter.layout()`；
     2. 虚线连线调用 `RelationStyleHelper.drawDashedPath` 触发昂贵的 `Path.computeMetrics()`；
     3. 每条可见边重复 `new Path()` + `new Paint()`，且 `paintEdges` / `paintFamilyGroups` 全量遍历两遍 `geometry.edges`（未建立空间块索引或单遍分桶）；
     4. 跨图长连线仅用 AABB `pathBounds` 判断，跨越视口时仍命中大量非端点可见边。
2. **知识网络力导向算法阻塞 (`865.48ms` @ 1000N) 与 Canvas 绘制超时 (`175.15ms`~`397.00ms`)**
   - **定位**：[`knowledge_network_layout_engine.dart`](../lib/features/world/knowledge_network/knowledge_network_layout_engine.dart)、[`knowledge_network_painter.dart`](../lib/features/world/knowledge_network/knowledge_network_painter.dart)
   - **根因**：
     1. `_computeForceDirectedLayout` 在主线程跑 60 轮 `O(N²)` 双重循环，内部频繁使用 `Map<String, Offset>` 哈希查找与 `sqrt`；
     2. `KnowledgeNetworkPainter` 每帧对可见边重新调用 `TextPainter.layout()`（无缓存）、重复构建 `Paint` / 虚线循环；在 `scale < 0.45` 仍执行复杂直线与箭头绘制。
3. **`WorldTableView` 翻页卡顿 (`767ms`) 与 `TreeSidebar` 非虚拟化膨胀 (`1,135ms`)**
   - **定位**：[`world_table_view.dart`](../lib/features/world/views/world_table_view.dart)、[`world_tree_node.dart`](../lib/features/sidebar/widgets/world_tree_node.dart)
   - **根因**：
     1. `WorldTableView.build()` 在任何 `setState`（包括仅翻页 `_currentPage++`）时都会重新执行全量 `.where()` 过滤、`.sort()` 排序与 `allGenders` 遍历；
     2. `WorldTreeNode` 将全部分组外角色塞进普通 `Column`（非虚拟化），千人世界展开瞬间一次性构造 1,000 个 `Draggable` + `InkWell` Widget 树。

### P1（中大规模操作与后台 IO 效率提升）

4. **导出的跨世界观全表查询冗余 (`BookletExportService` & `OcPackageExporter`)**
   - **定位**：[`booklet_export_service.dart`](../lib/core/export/booklet_export_service.dart#L71-L116)、[`oc_package_exporter.dart`](../lib/core/export/package/oc_package_exporter.dart#L109)
   - **根因**：导出单个世界观时调用 `db.select(db.relations).get()`、`db.select(db.characterGroups).get()`、`db.select(db.characterStats).get()`、`db.select(db.characterGalleries).get()` 拉取全库所有世界观数据再在内存中过滤；`booklet_html_builder.dart` 按组归类成员时使用嵌套 `.where()`（`O(G × C)`）。
5. **一致性检查单人物模式过载 (`97.38ms`) & `OcPackageImporter` 逐行写入 (`245.46ms`)**
   - **定位**：[`consistency_checker_engine.dart`](../lib/core/consistency/consistency_checker_engine.dart#L104-L165)、[`oc_package_v2_importer.dart`](../lib/core/export/package/oc_package_v2_importer.dart)
   - **根因**：`checkCharacter` 仍拉取全量表和跨世界全量实体名；导入 `.ocpkg` 时存在逐条 SQL `insert` 往返，未充分合并为 `batch`。
6. **磁盘 SQLite 连接缺少性能 PRAGMA 调优 & `Backlinks` 重复正则**
   - **定位**：[`app_database.dart`](../lib/data/database/app_database.dart#L374-L380)、[`backlink_provider.dart`](../lib/providers/backlink_provider.dart)
   - **根因**：`_openConnection()` 未设置 `PRAGMA journal_mode = WAL;`、`PRAGMA synchronous = NORMAL;`、`PRAGMA temp_store = MEMORY;`、`PRAGMA cache_size = -16384;`；`characterBacklinksProvider` 对每篇小传先建 `Set` 再全量扫描，缺少前置 `contains('[[')` 快速剪枝与缓存。

### P2（体验与专项算法打磨）

7. **`FamilyPedigreeLayoutEngine` 500N 布局 (`169.01ms`) 与 `SceneExporter.renderPngBytes` (`1516.89ms`)**
   - 可针对大连通分量做增量剪枝或异步调度（如 `Isolate` 卸载离线排版计算），以及优化全场景 PNG 导出管线中的重复 `TextPainter` 与抗锯齿开销。
8. **`WorldDetailPage` 卡片流首帧优化 (`892ms`)** 与 **Android APK 分 ABI 瘦身 (`67.77 MiB`)**。

---

## 三、优化实验验证记录表（OPT-01 ~ OPT-06 全量实测复核 · 2026-12-12）

> 全部优化在保持 Drift Schema `v17` 不变与现有语义完全兼容的前提下实施；最终统一以 `flutter test tool/perf_benchmark.dart --reporter expanded`（总耗时 `29s → 12s`）与全量 `flutter test --reporter compact`（`426 / 426` 通过，总耗时 `58s → 26s`）及 `flutter analyze`（`0 issues`）复测记录。

| 编号 | 优化项 | 关键指标变化 (Before → After，最终整套复测 `task-170`) | 全量测试 (`flutter test`) | 结论 |
| :--- | :--- | :--- | :--- | :--- |
| **OPT-01 (P0)** | Relation Studio 2.0 渲染管线（徽章 `TextPainter` O(1) LRU 缓存、去非选中态逐项高斯模糊、解析式单 Path 虚线、单遍前景分桶与子元素视口裁剪） | `RS[100N].paintFull(1.0x)`: `17.02ms → 4.75ms` (**-72.1%**)；`RS[500N].paintFull`: `64.25ms → 10.76ms` (**-83.3%**)；`RS[1000N].paintFull`: `210.95ms → 13.07ms` (**-93.8%**, **16.1x 提速**，全规模进入 60fps 帧预算) | 426 / 426 通过（含新增 7 项渲染优化单测） | ✅ 保留（巨大收益） |
| **OPT-02 (P0)** | 知识网络力导向算法（`Float64List`/`Int32List` 平铺数值数组 + 零分配空间哈希网格）与 Canvas 绘制（低倍率跳箭头/简实线、单 Path 虚线 + 视口裁剪、O(1) LRU 边标签缓存与 `Paint` 复用） | `KN[1000N].Layout(force_60iter)`: `865.48ms → 11.59ms` (**-98.7%**, **74.7x 提速**)；`KN[1000N].Painter(1.0x)`: `175.15ms → 0.71ms` (**-99.6%**)；`KN[1000N].Painter(0.2x)`: `397.00ms → 2.03ms` (**-99.5%**) | 426 / 426 通过（含新增 3 项知识网络与缓存单测） | ✅ 保留（数量级提速） |
| **OPT-03 (P0)** | `WorldTableView` 过滤排序缓存 + 固定列宽虚拟化 `ListView.builder`（替换 `DataTable` 固有列宽测量与 50 路 `DropdownButton`）；`TreeSidebar` / `WorldTreeNode` / `GroupTreeNode` Sliver 虚拟化 (`SliverFixedExtentList`) | `WorldTableView` 首屏: `1,321ms → 547ms` (**-58.6%**)；`WorldTableView` 翻页: `767ms → 305ms` (**-60.2%**)；`TreeSidebar` 展开 1,000 未分组角色: `1,135ms → 77ms` (**-93.2%**, **14.7x 提速**) | 426 / 426 通过（含新增 3 项侧栏/表格虚拟化 Widget 测试） | ✅ 保留（大幅消除卡顿） |
| **OPT-04 (P1)** | 设定集与 `.ocpkg` 导出查询按 `worldId`/分块 `isIn(450)` 下推、未勾选选项跳查询、`BookletHtmlBuilder` `O(C+R+E)` 线性归组、`.ocpkg` 事务内 `db.batch` 批量写入 | `Import.importPackage(renameCopy)`: `245.46ms → 85.76ms` (**-65.1%**, **2.9x 提速**)；`Export.OcPackage`: `55.27ms → 45.18ms` (**-18.3%**)；消除多世界观全表扫描与 >999 SQLite 参数溢出隐患 | 426 / 426 通过（含新增 5 项多世界隔离/千人分块/批插回滚测试） | ✅ 保留（吞吐与边界双收益） |
| **OPT-05 (P1)** | 磁盘 SQLite 性能 PRAGMA (`WAL`/`synchronous=NORMAL`/`temp_store=MEMORY`/`cache_size=-16384`/`busy_timeout=5000`)；`ConsistencyCheckerEngine.checkCharacter` 按需并发查询与规则剪枝；`WikiLinkParser` / `Backlinks` 快速子串剪枝 | `Consistency.checkCharacter(1char/1000C)`: `97.38ms → 4.56ms` (**-95.3%**, **21.4x 提速**)；`Backlinks.scan_1000`: `2.17ms → 0.70ms` (**-67.7%**)；磁盘 WAL 与 `VACUUM INTO` 备份恢复兼容性验证通过 | 426 / 426 通过（含新增 4 项 PRAGMA/等价性与 SQL 跳过拦截/双链测试） | ✅ 保留（极高收益） |
| **OPT-06 (P2)** | `PedigreeAnalyzer`（DAG 可达性前置度剪枝、零分配 `_hasIntersection`、增量队列代际对齐替换每对全图 `Map.from` + 全量拓扑扫描、二分插入拓扑排序）与 `FamilyPedigreeLayoutEngine`（`O(deg(a)×deg(b))` 局部增量相邻交换减交叉） | `RS[100N].FamilyPedigreeLayout`: `9.38ms → 4.07ms` (**-56.6%**)；`RS[500N].FamilyPedigreeLayout`: `169.01ms → 21.46ms` (**-87.3%**, **7.9x 提速**) | 426 / 426 通过（原有 17 项家谱分析/排布/分身单测 100% 绿灯） | ✅ 保留（高收益且数学等价） |

> **剩余可观测项说明**：`SceneExporter.renderPngBytes` 500N 仍约 `1.6s`（瓶颈主要为 Skia `toByteData(png)` 对大图像素的原生 PNG 压缩编码，属于单次导出操作）；`WorldDetailPage` 卡片流首屏约 `836ms`（主要为首帧 Riverpod 异步流就绪与网格首屏渲染）；Android Release APK 分 ABI 瘦身可在发布构建时通过 `flutter build apk --release --split-per-abi` 按需启用。
