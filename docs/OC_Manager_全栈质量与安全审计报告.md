# OC Manager 全栈质量、安全与架构审计报告

> **审计基准**：Git 分支 `main` @ `47f754d`（已与 `origin/main` 同步）· 数据库 Schema v17 · `lib/` 非生成 Dart 源码 **246 文件 / 67,877 LOC** · `test/` 测试文件 **70 个**。  
> **审计范围**：只读静态审计 + 基线验证（未修改任何源码），基于 `agent-skills`（`code-review-and-quality`、`security-and-hardening`、`performance-optimization`、`test-driven-development`、`frontend-ui-engineering`）4 路并行审计汇总。

---

## 1. 基线验证实测结果

| 检查项 | 实测结果 | 备注 |
| :--- | :--- | :--- |
| `flutter analyze` | **No issues found** | 全库零错误、零警告 |
| `flutter test --reporter compact` | **360 / 360 通过** | 全量通过；分片跑 `test/relation_editor` 时 `editor_session_repository_test.dart:134` 曾因 220ms 外部监听超时偶发失败，单跑 `3/3` 通过 |
| `dart pub` / CVE CLI 扫描 | 未执行 | 依赖审阅基于 `pubspec.yaml` 与 `pubspec.lock` 静态检查 |

---

## 2. Critical（高危阻断：安全漏洞、数据损坏与交互 Bug）

### C1. 只读世界观锁（`WorldLockGuard`）在非图谱写路径全面失守 + 看板拖拽误清空分组
- **定位**：
  - [`lib/providers/relation_provider.dart:29-215, 240-322, 335-407`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/providers/relation_provider.dart#L29-L407)
  - [`lib/providers/character_provider.dart:152-260`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/providers/character_provider.dart#L152-L260)（`updateField` / `setStats` / `updateStat` / `addStat` / `deleteStat` / `addGalleryImage` / `updateGalleryCaption` / `deleteGalleryImage` / `setPrimaryGalleryImage`）
  - [`lib/providers/lore_provider.dart:99-235`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/providers/lore_provider.dart#L99-L235)、[`lib/providers/story_provider.dart:78-271`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/providers/story_provider.dart#L78-L271)、[`lib/providers/timeline_provider.dart:88-142`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/providers/timeline_provider.dart#L88-L142)、[`lib/providers/group_provider.dart:56-104`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/providers/group_provider.dart#L56-L104)、[`lib/providers/tag_provider.dart:46-52`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/providers/tag_provider.dart#L46-L52)、[`lib/providers/revision_provider.dart:33-509`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/providers/revision_provider.dart#L33-L509)
  - [`lib/features/world/views/world_kanban_view.dart:199-230`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/world/views/world_kanban_view.dart#L199-L230)、[`lib/features/trash/drafts_page.dart:115-175`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/trash/drafts_page.dart#L115-L175)、[`lib/core/export/package/oc_package_importer.dart:113-165`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/export/package/oc_package_importer.dart#L113-L165)、[`lib/providers/trash/character_trash_handler.dart:232-257`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/providers/trash/character_trash_handler.dart#L232-L257)
- **现象**：仅 `WorldActions`、部分 `CharacterActions` 与 `DriftGraphRepository` 调用 `WorldLockGuard.assertUnlocked`。其余 Provider 写操作、`.ocpkg` 指定 `targetWorldId` 覆写导入、回收站恢复及 UI 直调 DAO（`WorldKanbanView`、`DraftsPage`）均可在锁定世界观下改删数据；且 `WorldKanbanView` 拖拽分组调用 `setCharacterGroups(char.id, [col.groupId!])` 会静默抹除角色原有的其他分组归属。
- **修复建议**：在所有写 Provider Action、`.ocpkg` 导入器与回收站恢复入口统一强制校验 `WorldLockGuard.assertUnlocked`；移除 Widget 对 DAO 的直连写操作；看板改用 `addCharacterToGroup` / `removeCharacterFromGroup`。

### C2. 图片路径任意绝对路径 / Windows UNC 越权解析与删除风险
- **定位**：
  - [`lib/core/storage/image_storage_service.dart:95-102, 114-125, 149-157`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/storage/image_storage_service.dart#L95-L157)
  - [`lib/core/export/package/oc_package_importer.dart:201-202, 319-320`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/export/package/oc_package_importer.dart#L201-L320)
  - [`lib/core/export/package/oc_package_v2_importer.dart:62-65, 271-274`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/export/package/oc_package_v2_importer.dart#L62-L274)
  - [`lib/core/export/booklet/booklet_html_builder.dart:33-40`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/export/booklet/booklet_html_builder.dart#L33-L40)、[`lib/core/export/package/oc_package_exporter.dart:163-169`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/export/package/oc_package_exporter.dart#L163-L169)
- **现象**：`resolveImageFile` / `tryResolveSync` 接受任意存在且为图片扩展名的绝对路径（Windows 下包含 `\\attacker-host\share\img.png` 等 UNC 路径），`deleteImage` 直接删除解析出的 `File`；而 `.ocpkg` v1/v2 导入在 `mediaMap` 未命中时直接回退写入 JSON 原始字符串 `rawPath`。
- **风险**：恶意 `.ocpkg` 导入后可诱导客户端发起外部 SMB 请求（泄露 Windows Net-NTLMv2 凭据与 IP）、在渲染/设定集或分享包二次导出时读取并打包沙盒外本地图片，或触发越权删文件。
- **修复建议**：将 `resolveImageFile` / `tryResolveSync` / `deleteImage` 严格收口至规范化后的应用图片沙盒目录内（`p.isWithin(canonicalBaseDir, canonicalTarget)`），拒绝 UNC 与外部绝对路径；`.ocpkg` 导入时未命中 `mediaMap` 一律置 `null` / `''`。

### C3. 备份恢复（`ProjectBackupService.restoreBackup`）非原子且可造成 WAL 丢失与单例 DB 崩溃
- **定位**：[`lib/core/backup/project_backup_service.dart:258-287, 326-392`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/backup/project_backup_service.dart#L258-L392)
- **现象**：在 `await db.close()` 前直接复制 `dbFile` 作 `.rollback_bak`，未执行 `PRAGMA wal_checkpoint(TRUNCATE)` 即删除 `-wal` 与 `-shm`；媒体文件直接原地覆盖至 `baseDir`，中途失败仅回滚 `dbFile` 而不回滚媒体目录；`db.close()` 后未触发 `databaseProvider` 失效重建。
- **修复建议**：恢复前使用 `AppDatabase.backupTo` 或先执行 `PRAGMA wal_checkpoint(TRUNCATE)` 生成安全回滚点；DB 与媒体先全部解压至临时 Staging 目录校验无误后再整体切换并保留旧媒体备份；恢复完成及失败回滚时同步重建 `databaseProvider`。

### C4. `.ocpkg` 导入、包预览与备份恢复存在解压炸弹（OOM DoS）
- **定位**：
  - [`lib/core/export/package/oc_package_importer.dart:43-73`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/export/package/oc_package_importer.dart#L43-L73)
  - [`lib/core/export/package/package_inspection_service.dart:27-55`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/export/package/package_inspection_service.dart#L27-L55)
  - [`lib/core/backup/project_backup_service.dart:207-222, 308-319`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/backup/project_backup_service.dart#L207-L319)
- **现象**：`oc_package_importer.dart` 先全量 `ZipDecoder().decodeBytes(bytes)` 并解析 `data.json` 才检查条目与体积上限，且直接信任可伪造的 ZIP 头 `f.size`；`PackageInspectionService` 未校验单文件与总解压字节上限；`_inspectProjectBundle` 无任何大小与条目上限检查。
- **修复建议**：改用 `InputFileStream` 流式逐项解压，按**实际解压字节数**实时累计计数并设单文件/总计硬熔断，覆盖导入、预览与备份全路径。

### C5. 壳层、列表与详情页交互 Bug
1. **移动端 Drawer 三连同步 `Navigator.pop`**：[`main_shell.dart:210-237`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/main_shell.dart#L210-L237) + [`tree_sidebar.dart:121-135`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/sidebar/tree_sidebar.dart#L121-L135) 点击人物连续触发 3 个回调，各跑一次 `Navigator.pop(context)`；应合并为单一原子选择回调并通过 `ScaffoldState.closeDrawer()` 关闭。
2. **置顶草稿角色在卡片视图重复出现**：[`world_detail_page.dart:415-422`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/world/world_detail_page.dart#L415-L422) `drafts` 缺少 `!c.isPinned` 过滤条件。
3. **自定义字段保存漏 `await` 致异常静默逃逸**：[`character_field_rows.dart:102-122`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/character/widgets/character_field_rows.dart#L102-L122) `_save` 同步调用返回 `Future<void>` 的 `updateField`，失败时报错 `SnackBar` 永不触发；且缺少 `didUpdateWidget` 同步与强类型 `CharacterField`。
4. **首页世界观卡片删除入口误接编辑弹窗**：[`workspace_hub_view.dart:124-127`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/shell/workspace_hub_view.dart#L124-L127) `WorldCard.onDelete` 打开了 `WorldDialog(world: world)` 而非删除确认流。

### C6. Android 窄屏（`<720px`）横向溢出现象
- [`world_table_view.dart:104-200`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/world/views/world_table_view.dart#L104-L200)：筛选工具栏单行非折行 `Row` 塞入 `Expanded TextField` + 2 下拉框 + 2 `FilterChip`。
- [`knowledge_network_toolbar.dart:54-196`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/world/knowledge_network/knowledge_network_toolbar.dart#L54-L196) & [`knowledge_node_inspector.dart:76`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/world/knowledge_network/knowledge_node_inspector.dart#L76)：顶栏单行不折行溢出，节点浮卡硬编码 `width: 340` 在 `<356px` 屏幕溢出并遮挡画布。
- [`story_workbench_page.dart:183-348`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/story/story_workbench_page.dart#L183-L348)：`_buildWorkHeader` 单行无换行适配。
- [`revision_history_dialog.dart:346-369`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/world/revision_history_dialog.dart#L346-L369)：`width: 290` 侧栏与右侧工作区硬并排无移动端分页/折叠。
- [`world_analytics_dialog.dart:183-229`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/world/world_analytics_dialog.dart#L183-L229) & [`analytics_metrics_row.dart:20-67`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/world/widgets/analytics_metrics_row.dart#L20-L67)：固定 2 列 / 4 列 `Row` 在窄屏下挤压溢出。

---

## 3. Required（必改项：架构拆分、数据保真、安全与测试/文档缺口）

### R1. 回收站恢复、画布重命名、草稿发布与跨画布布局数据损坏
- **回收站丢 `canvasType` 与多画布布局**：
  - [`world_trash_handler.dart:124-139, 374-384, 418-438`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/providers/trash/world_trash_handler.dart#L124-L438) 未序列化/恢复 `GraphCanvases.canvasType`（恢复后 `'family'` 画布静默变成 `'relation'`），且恢复 `characterTags` 未校验目标 `tagId` 是否仍存在（可触发外键失败）。
  - [`character_trash_handler.dart:36-41, 391-403`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/providers/trash/character_trash_handler.dart#L36-L403) 仅备份 `limit(1)` 条 `graphLayouts` 且丢失 `canvasId`。
- **DAO 忽略 `canvasId` 跨画布误删**：[`trash_dao.dart:48-80, 93-117`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/data/database/daos/trash_dao.dart#L48-L117) 的 `saveLayout` 与 `cleanupDuplicateLayouts` 仅按 `(worldId, characterId)` 查询/删除，与 v16 唯一索引 `(world_id, COALESCE(canvas_id, -1), character_id)` 冲突。
- **`renameCanvas` 潜在重置 `canvasType`**：[`graph_repository.dart:651-665`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/application/graph_repository.dart#L651-L665) 与 [`relation_provider.dart:275-289`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/providers/relation_provider.dart#L275-L289) 调用 `CanvasDao.updateCanvas`（`replace`）传入未带 `canvasType` 的 `Companion`（表默认 `'relation'`）。
- **草稿发布清空字段与硬删外键失败**：[`drafts_page.dart:115-175`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/trash/drafts_page.dart#L115-L175) 发布草稿构造 `CharactersCompanion` 遗漏 `gender`/`description` 导致清空；硬删草稿及 [`group_dao.dart:35-37`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/data/database/daos/group_dao.dart#L35-L37) 在 `PRAGMA foreign_keys = ON` 下未清理关联子表直接报错。

### R2. 安全加固与导出边界修复
- **故事 HTML 导出存储型 XSS**：[`story_script_html_builder.dart:187`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/export/story/story_script_html_builder.dart#L187) `${ch.status}` 未经过 `_escape(...)`（`.ocpkg` v2 导入允许最多 30 字符任意字符串进入 `status`）。
- **Markdown ZIP 导出 Zip-Slip 段名漏洞**：[`story_script_markdown_builder.dart:284-286`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/export/story/story_script_markdown_builder.dart#L284-L286) `_sanitizeFileName` 允许 `.` 或 `..` 直接进入 ZIP 路径段。
- **YAML Frontmatter 与 SVG XML 边界**：[`booklet_markdown_builder.dart:159-165`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/export/booklet/booklet_markdown_builder.dart#L159-L165) 未转义双引号与换行；[`booklet_radar_svg.dart:51`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/export/booklet/booklet_radar_svg.dart#L51) 在 SVG 中使用 `escapeHtml`（输出 `&#039;`）。
- **只读备份预览原地写迁移 & 缺哈希/符号链接校验**：[`project_backup_service.dart:180-199, 229, 340-367`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/backup/project_backup_service.dart#L180-L367) `_inspectDatabaseSnapshot` 使用 `AppDatabase.forTesting` 会原地触发 `onUpgrade` 修改用户的备份 `.db` 文件；`restoreBackup` 跳过 `databaseSha256`、`schemaVersion` 与 `f.isSymbolicLink` 检查。
- **媒体同毫秒命名碰撞覆盖**：[`image_storage_service.dart:63-88`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/storage/image_storage_service.dart#L63-L88) 在批量导入循环内同毫秒生成同名文件静默覆盖前图。

### R3. 架构膨胀（6 个超千行文件）与 Relation Studio 性能/生命周期隐患
以下 6 个文件已明显超出千行健康阈值（同时 `CLAUDE.md` 约定需“单文件瘦身”）：

| 文件 | 非空/总行数（实测） | 建议拆解方向 |
| :--- | :--- | :--- |
| [`scene_geometry_builder.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/geometry/scene_geometry_builder.dart) | 2,909 行 | 拆为 `spatial_grid.dart`、`alias_node_placer.dart`、`family_pedigree_router.dart`（合并常规与跨代家谱走廊重复逻辑）、`normal_edge_router.dart` |
| [`context_inspector_panel.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/widgets/context_inspector_panel.dart) | 2,211 行 | 按场景拆为 5 个子组件 + 共享图例组件，移除已不可达的 `isFamilyMode` 死分支（`263-294`, `1000-1119`, `1499-1570`） |
| [`relation_editor_dialogs.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/relation_editor_dialogs.dart) | 2,061 行 | 按域拆为关系弹窗、家谱弹窗（合并双份配偶/分析预览逻辑）、画布弹窗、布局与导出弹窗 |
| [`relation_canvas_painter.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/rendering/relation_canvas_painter.dart) | 1,595 行 | 抽取共享 `SceneGeometryCache`、`NodeCardPainter`、`PedigreeEdgePainter` |
| [`relation_editor_page.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/relation_editor_page.dart) | 1,547 行 | 抽离快捷键处理器、导出协调器、快捷亲属操作协调器 |
| [`relation_editor_controller.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/application/relation_editor_controller.dart) | 1,489 行 | 拆出 `CanvasManagementCoordinator` 与 `PedigreeActionCoordinator` |

伴随的结构与性能问题：
- **Painter 资源泄漏 & 缓存抖动**：[`relation_canvas_surface.dart:77-84`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/relation_canvas_surface.dart#L77-L84) 每次 `build` 新建 Painter 却从未调用 `disposeCaches()`；`paintExportScene`（`91`）的临时 `ValueNotifier` 未 `.dispose()`；`_nodeLabelCache` 满 512 项直接全量 `.clear()`。
- **60fps 帧内 UI 重建与重复谱系计算**：11 个 `ValueListenableBuilder` 直接订阅单一 `renderNotifier`，平移/缩放/悬停时连带重建侧栏、小地图与检查器，并在 `ContextInspectorPanel` 重复运行 `PedigreeAnalyzer.analyze` / `PedigreeAliasPlanner.plan`。
- **家谱拖拽绕过增量更新**：`family` 模式下 `SceneGeometryBuilder.updateMovedNodes` 直接回退全量 `build()`，且 `InteractionController` 与 `RelationCanvasPainter` 各自维护两套缓存重复计算两次。
- **全表流监听与 N+1 查询**：[`graph_repository.dart:217-220`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/application/graph_repository.dart#L217-L220) `watchExternalChanges` 监听全库 `relations` 表无 `worldId` 过滤；[`group_provider.dart:33-44`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/providers/group_provider.dart#L33-L44) 未按世界过滤且树侧栏/看板存在 N+1 分组流查询。
- **编辑弹窗静默覆盖关系类型**：[`relation_editor_dialogs.dart:493-504`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/relation_editor_dialogs.dart#L493-L504) 反转端点后若原预设不合法直接静默改写为 `'亲子'`。
- **多命令撤销碎片与状态竞争**：[`relation_editor_controller.dart:594-693, 980-1247, 1601-1614`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/application/relation_editor_controller.dart#L594-L1614) 一键整理与快捷加亲属拆成多步 Undo，撤销 `applyFamilyPedigreeLayout` 未还原 `aliasPositions`；`didUpdateWidget` 未处理 `workspaceMode` 切换与 `flushPendingSave`。

### R4. 测试覆盖盲区与验证强度缺口
- **关键零测试 / 缺边界测试项**：
  1. `ProjectBackupService.restoreBackup` 端到端恢复、`.rollback_bak` 故障回滚、SHA-256 校验与 Zip 炸弹测试。
  2. 全量 Provider 写接口、`.ocpkg` `targetWorldId` 与 `DraftsPage` 的 `WorldLockGuard` 拦截测试。
  3. 回收站恢复 `GraphCanvases.canvasType` 与多画布 `graphLayouts.canvasId` 回归测试、`renameCanvas` 保留 `canvasType` 测试。
  4. `applyFamilyPedigreeLayout` 持久化/撤销、`createCharacterAndPlace`、`showQuickAddRelativeDialog`、`.ocpkg` 损坏/Zip 炸弹/v2 冲突策略测试。
  5. `database_migration_test.dart` 当前 `v15->v16` 与 `v16->v17` 测试用新表 `DROP COLUMN` 模拟旧库而非真实旧 DDL 夹具，且 `v1->v17` 缺扩展表数据夹具。
  6. 零 Widget 测试页面：`SettingsPage`、`TrashPage`、`DraftsPage`、`TagManagementPage`、`TreeSidebar`、`WorldDialog`、`CharacterDialog`、`LoreEncyclopediaPage`、`LoreEntityDialog`、`ChronicleEventEditDialog`。

### R5. 窄屏工具栏、触屏替代入口、UI 遗留页面、死代码与文档漂移
- **触屏对等缺口 & 窄屏工具栏**：[`world_kanban_view.dart:537`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/world/views/world_kanban_view.dart#L537) 分组看板缺少点选菜单移动分组的替代入口；`LoreEncyclopediaPage`、`ChroniclePage`、`ConsistencyCheckerDialog`、`LoreEntityDetailDialog` 顶部按钮行在窄屏下易挤压溢出。
- **未迁移 UI 阶段三子页面**：[`oc_avatar.dart:69,122,157`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/design/components/oc_avatar.dart#L69-L157) 及设置/检索/标签/模板/草稿/回收站/知识网络/历史对比/故事工坊/看板表格等 20+ 文件仍残留 `Colors.grey`/`Colors.red`/`Colors.amber`/`CircleAvatar`/`ElevatedButton`。
- **死代码与过时版本字符串**：[`app_constants.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/constants/app_constants.dart) 全项目零引用；[`settings_page.dart:82,402`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/settings/settings_page.dart#L82) 硬编码显示 `'版本 1.5.1'` / `'版本：1.5.0'`（实际 `pubspec.yaml` 为 `2.2.0+6`）。
- **文档严重漂移**：[`CLAUDE.md:7,15`](file:///C:/Users/IceLolly/Music/idea/oc_manager/CLAUDE.md#L7) 错写 `Schema v16` 与已删除的 `relation/`；[`TODO.md:65-88, 305`](file:///C:/Users/IceLolly/Music/idea/oc_manager/TODO.md#L65-L88) 仍指向已删除文件；[`README.md:9,181-211,239,273`](file:///C:/Users/IceLolly/Music/idea/oc_manager/README.md#L9) 测试数写为 `325/325`、目录树未反映新模块；[`PROGRESS.md:36-40,201-228`](file:///C:/Users/IceLolly/Music/idea/oc_manager/PROGRESS.md#L36-L40) Schema 历史止步 `v9` 且保留旧类与未勾选完成项；[`REQUIREMENTS.md:102-192`](file:///C:/Users/IceLolly/Music/idea/oc_manager/REQUIREMENTS.md#L102-L192) 与已实现能力/已注释 `local_auth` 不对齐。

---

## 4. Optional & Nit（建议优化与细节卫生）

- **主题对比度与局部布局（Optional）**：
  - [`app_theme.dart:78-79`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/theme/app_theme.dart#L78-L79) 暗色模式 `secondary`（`#A0A7B5`）配 `onSecondary = Colors.white` 对比度仅约 `2.4:1`；多处硬编码 `AppColors.brand` 应统一改用 `AppColors.accent(isDark)`，[`relation_canvas_painter.dart:1656`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/rendering/relation_canvas_painter.dart#L1656) 应改用 `AppColors.textMuted(isDark)`。
  - [`character_detail_page.dart:241`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/character/character_detail_page.dart#L241) 与 [`workspace_hub_view.dart:235`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/shell/workspace_hub_view.dart#L235) 可用 `Stack + Positioned` 替代 `IntrinsicHeight` 消除二次测量；[`main_shell.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/main_shell.dart) 与子页双层 52px `AppBar` 建议合并以释放纵向画布空间。
  - [`world_table_view.dart:111-121`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/world/views/world_table_view.dart#L111-L121) 筛选清除按钮未清空 `TextField` 文本（缺 `TextEditingController`）。
  - [`relation_editor_page.dart:231, 1077`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/relation_editor_page.dart#L231) 页面层直接修改 `renderNotifier.value`，以及同步 `exportSvgString`（`807-874`）可在超大图时移至 `Isolate.run`。
- **工程细节（Nit）**：
  - [`.gitignore`](file:///C:/Users/IceLolly/Music/idea/oc_manager/.gitignore) 建议增加 `*.db`、`*.sqlite*`、`.env*`。
  - [`project_backup_service.dart:119`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/backup/project_backup_service.dart#L119) 清单硬编码 `'appVersion': '1.8.0'`。
  - [`relation_editor_page.dart:31`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/relation_editor_page.dart#L31) 注释仍称挂载于 `/graph-v2`；[`tree_sidebar.dart:151-180`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/sidebar/tree_sidebar.dart#L151-L180) 与 [`character_detail_page.dart:541-618`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/character/character_detail_page.dart#L541-L618) `.then((_) => controller.dispose())` 存在弹窗退场动画竞态。
  - [`editor_session_repository_test.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/test/relation_editor/editor_session_repository_test.dart) 等 3 个测试可消除固定 `Future.delayed` / 全局 `Directory.systemTemp` 污染。

---

## 5. 推荐整改批次路线（供后续排期执行）

1. **Batch 1 — 安全与数据保真红线（最高优先）**：
   - 全链路写 Provider / 导入 / 回收站接入 `WorldLockGuard`；
   - 收紧 `ImageStorageService` 沙盒边界、移除 `.ocpkg` rawPath 回退、流式解压防炸弹 + 唯一媒体文件名；
   - 重做 `ProjectBackupService` 只读预览（`OpenMode.readOnly`）、SHA-256 校验、Staging 原子恢复与 `databaseProvider` 刷新；
   - 修复回收站 `canvasType`/`canvasId`、[`TrashDao`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/data/database/daos/trash_dao.dart#L48-L117) 跨画布误删、草稿发布丢字段、HTML `status` XSS 与 Markdown ZIP 段名校验，并补齐对应回归测试。
2. **Batch 2 — 交互 Bug、Android 窄屏适配与 UI 第三阶段收官**：
   - 修复移动端 Drawer 三连 Pop、置顶草稿重复、`CharacterFieldRow` 漏 `await`、`WorldCard.onDelete` 误接与 `WorldTableView` 清除框；
   - 修复 6 处 `<720px` 窄屏溢出、补齐看板触屏移组菜单，并推进全库剩余 20+ 子页面/弹窗视觉统一、修正 `SettingsPage` 硬编码版本号及对齐项目文档（`CLAUDE.md` / `TODO.md` / `README.md` / `PROGRESS.md` / `REQUIREMENTS.md`）。
3. **Batch 3 — 巨型文件解耦与图谱渲染性能优化**：
   - 拆解 `relation_editor/` 6 个超千行文件、清除死代码/死分支；
   - 拆分 `renderNotifier`、缓存谱系分析结果、修复 `TextPainter` 释放并恢复家谱拖拽增量更新、`worldId` 作用域流过滤及看板 N+1 查询合并。
