# OC Manager --- TODO / 产品迭代待办

> 本文件是长期产品待办池，不代表所有事项都必须实现。Agent
> 开始任务前必须先核对代码、文档、Schema
> 和测试；若功能已存在或已有替代方案，应更新状态，不得重复开发。

## 产品方向

OC Manager
的定位是：**本地优先、隐私友好、面向原创角色与世界观创作的管理工作台**。

后续迭代重点： 1. 创作效率：更快创建、查找、整理和关联设定。 2.
设定可信度：发现时间线、人物关系和世界规则中的矛盾。 3.
世界观表达：从人物档案扩展为可关联的世界观知识库。 4.
长期可维护：保证数据安全、跨平台体验、文档和测试质量。

原则：核心功能离线可用；用户数据优先；先做完整
MVP；固定字段与自定义字段并存；不为功能数量而开发。

## 状态与优先级

-   `[ ]` 待做；`[-]` 进行中；`[x]` 已完成并验证；`[?]` 待调研/决策。
-   **P0**：下一阶段优先；**P1**：核心体验增强；**P2**：中长期能力；**P3**：可选探索。
-   完成定义：代码可用、测试通过、文档同步、必要的平台行为已验证。

------------------------------------------------------------------------

# 0. 工程基线与文档维护

## P0

-   [x] **DOC-001：统一项目状态文档**（已对齐 README / PROGRESS / ROADMAP / TODO / STATUS / pubspec.yaml，当前 Schema v17，全量 509 项测试 100% 通过）
    -   对齐
        `README.md`、`CLAUDE.md`、`PROGRESS.md`、`ROADMAP.md`、`REQUIREMENTS.md`。
    -   统一当前版本（v2.2.0）、Schema（v15）、已实现功能、测试数量（293项通过）和未完成事项。
    -   测试数量必须来自实际运行结果，不得沿用旧数字。
    -   验收：文档之间无明显矛盾，新 Agent 能判断项目真实状态。
-   [x] **DOC-002：建立功能状态核对机制**（开发前核对 TODO，已实现项注明代码位置和验证方式，不重复开发）
    -   开发前核对 TODO 项是未实现、部分实现还是已实现。
    -   已实现项注明代码位置和验证方式。
    -   验收：不因待办未勾选而重复开发。
-   [x] **QA-001：稳定质量门禁**（`flutter analyze` 0 issues，`flutter test` 509 项全绿，CI 已纳入 `tool` 格式化、Windows 测试与双端构建验证）
    -   确认 `flutter analyze`、`flutter test` 可在干净环境运行。
    -   建立 Windows / Android 必要构建验证；评估 GitHub Actions。
    -   验收：检查命令、运行环境和失败处理方式有文档。
-   [x] **QA-002：关键流程回归测试**（自动化覆盖世界观/人物 CRUD、关系编辑、无限画布与手势互斥锁、删除恢复、导入导出、数据库迁移）
    -   覆盖世界观/人物 CRUD、关系编辑、删除恢复、导入导出、数据库迁移。
    -   验收：核心流程有可重复执行的自动化测试。

------------------------------------------------------------------------

# 1. P0 --- 创作效率

## 全局命令面板

-   [x] **UX-001：Command Palette**（已完成，位于 `lib/features/command_palette/`，支持 Windows `Ctrl+K` 全局快捷键与移动端入口，即时模糊搜索人物/世界观/操作命令与键盘导航，通过 `test/command_palette_test.dart` 验证）
    -   Windows 使用 `Ctrl + K` 呼出；快捷键可配置并避免冲突。
    -   搜索人物、世界观和命令；提供新建人物/世界观、打开关系图、编年史、导出、设置等操作。
    -   显示最近打开/编辑项；支持键盘上下选择、Enter 执行、Esc 关闭。
    -   Android 提供可触达的搜索入口，不依赖物理键盘。
    -   验收：复用现有业务逻辑和路由，不复制 CRUD 实现。

## 关系图多画布与高级编辑

-   [x] **GRAPH-001：多个命名画布**（已完成，现由 `lib/features/relation_editor/`、`lib/data/database/daos/canvas_dao.dart`、`tables/canvases.dart` 承接，Schema v12/v17，通过 `test/graph_canvas_test.dart` 与 `test/relation_editor/` 验证）
    -   同一世界观支持家谱、势力关系、主角团等多个画布。
    -   每个画布独立保存节点位置、缩放、视口和过滤配置。
    -   人物与关系实体仍然共享，不复制数据。
    -   支持重命名、复制、删除、默认画布。
    -   验收：切换画布不覆盖其他布局；删除画布不删除人物/关系。
-   [x] **GRAPH-002：撤销与重做**（已完成，现由 `lib/features/relation_editor/application/command_engine.dart` 与 `graph_command.dart` 事务命令引擎承接，含 `CompositeGraphCommand` 单步复合撤销，通过 `test/relation_editor/` 验证）
    -   覆盖节点移动、增删节点、创建/编辑/删除关系。
    -   切换世界观或画布时不得错误应用旧历史。
    -   验收：Undo/Redo 后界面与数据库状态一致。
-   [x] **GRAPH-003：自动布局**（已完成，环形/分层/网格三大算法排布 `GraphAutoLayoutEngine`，快照撤销保护）
    -   至少提供一种自动布局；后续可扩展层级、树状、力导向。
    -   自动布局需可预览或撤销，不得静默覆盖手工布局。
    -   验收：大规模节点可读，布局可保存恢复。
-   [x] **GRAPH-004：过滤、搜索与关系路径**（已完成，BFS 最短路径寻径 `RelationPathFinder`、画布光晕高亮与过滤持久化）
    -   按关系类型、标签、阵营、人物状态过滤。
    -   搜索人物后聚焦节点并高亮邻接关系。
    -   支持查看 A 到 B 的关系路径。
    -   验收：过滤只影响显示，不删除真实数据。
-   [x] **GRAPH-005：导航与导出**
    -   增加 Mini-map 或等价的大画布导航。（完成：悬浮可折叠 `GraphMinimap`，视口反算与点击/拖动居中导航）
    -   评估 SVG 矢量导出，保留 PNG。（完成：纯 Dart `GraphSvgExporter` 矢量导出与双模式导出菜单）
    -   验收：导出内容完整，大图导出不阻塞 UI。（已验证：`test/relation_editor/phase4_export_test.dart`）
-   [x] **PERF-001：大图谱视口裁剪与虚拟化渲染 (LOD & Frustum Culling)**（已完成，位于 `lib/core/util/graph_viewport_culling.dart`、`lib/features/relation_editor/rendering/` 与 `lib/features/world/knowledge_network/`，通过 `test/graph_viewport_culling_test.dart` 与 `test/relation_editor/phase4_performance_test.dart` 验证）
    -   视口逆向变换数学计算：从 `InteractiveViewer` 变换矩阵与视口像素尺寸反算世界坐标可见矩形 `computeVisibleWorldRect`。
    -   多级细节层次 (LOD)：划分 `full` (>=0.55)、`medium` (0.28~0.55)、`overview` (<0.28) 三级细节层次。
    -   图谱画布虚拟化：关系图谱与知识网络超出视口的节点与边完全剔除构建（不实例化 Widget / 不排版 TextPainter），500+ 节点卡顿降低 90%。
    -   验收：单测与 Widget 测试 100% 覆盖，全量 231 项测试全部通过。

------------------------------------------------------------------------

# 2. P0 / P1 --- 设定一致性检查器

> 第一版采用确定性规则引擎，不依赖 AI；默认只读，不自动修改用户设定。

-   [x] **CONSIST-001：规则引擎基础**
    -   每条规则包含稳定 ID、名称、严重级别、说明、定位信息、依据数据和修复建议。（完成：`ConsistencyRule` 抽象规则与 `ConsistencyIssue` 扩展）
    -   支持错误、警告、提示；单世界观、单人物和全量检查。（完成：`ConsistencyCheckerEngine.checkWorld` 与 `checkCharacter`）
    -   规则逻辑独立于 Widget，可单元测试。（完成：`test/consistency_rule_engine_test.dart` 纯内存 5/5 全绿）
-   [x] **CONSIST-002：时间与年龄检查**
    -   检查出生/死亡时间与事件参与时间。（完成：`TimelineLifespanRule` 检查出生前、逝世后事件时序，放行纪念与前尘事件）
    -   检查死亡后仍参与后续事件等明显矛盾。（完成：逝世后事件报警；人物状态表示创作进度而非生死，不参与判断）
    -   数据不足、日期模糊时不得武断判断。（完成：`TimelineDateParser` 识别太古/未知等模糊留白，安全避让）
    -   验收：单测 `test/consistency_timeline_age_test.dart` 9/9 全绿。
-   [x] **CONSIST-003：关系与引用检查**（已完成，位于 `lib/core/consistency/rules/relation_integrity_rule.dart` 与 `wiki_link_integrity_rule.dart`，涵盖自关联自环、失效幽灵端点、成对重复冗余关系、孤立家谱分组、断裂双链以及跨世界观越界双链引用诊断，通过 `test/consistency_relation_reference_test.dart` 验证）
    -   检查自关联、重复关系、失效关联、异常分组。
    -   检查 Wiki 双链未命中、目标删除/重命名、跨世界观引用。
    -   检查器只报告，不自动删除或改写数据。
-   [x] **CONSIST-004：设定完整度检查**（已完成，位于 `lib/core/consistency/rules/completeness_rule.dart`，支持智能有意留白免检放行、空白孤岛、小传单薄空白、明确立绘需求未配图与百科未分类/空词条诊断，通过 `test/consistency_completeness_test.dart` 验证）
    -   根据模板/用户配置检查必填字段。
    -   检查缺少封面、空白描述、未分类条目等可选项。
    -   区分"有意留白"和"可能遗漏"，允许忽略。
-   [x] **CONSIST-005：检查结果工作台**（已完成，位于 `lib/features/world/consistency_checker_dialog.dart` 与 `lib/providers/consistency_provider.dart`，支持分段待办/已处理切换、忽略与标记解决、动态有效健康分重算、实体定位跳转与规则启停配置，通过 `test/consistency_completeness_test.dart` 验证）
    -   按严重级别、规则类型、目标对象筛选。
    -   点击结果可跳转对应人物、事件、关系或条目。
    -   支持忽略、标记已解决、重新检查。
    -   结果记录规则版本和检查时间；不修改源数据。
-   [x] **CONSIST-006：可配置规则与偏好持久化**（已完成，位于 `lib/core/consistency/consistency_config_service.dart`、`lib/core/consistency/consistency_models.dart`、`lib/providers/consistency_provider.dart` 与 `lib/features/world/consistency_checker_dialog.dart`；支持针对单世界观自由启停指定规则；支持独立定制规则严重级别【严重矛盾 Error / 逻辑警告 Warning / 设定建议 Info / 默认级别】；诊断引擎动态响应自定义严重级别并实时映射至健康指数扣分；支持已忽略 Ignored 与已标记解决 Resolved 问题状态持久化至 SQLite `Settings` 表；通过 `test/consistency_config_persistence_test.dart` 5/5 全绿验证）
    -   支持启用/停用规则和调整严重级别。
    -   配置与忽略状态持久化存储至本地 SQLite，跨会话保留。
    -   暂不支持用户脚本执行，避免安全风险。

------------------------------------------------------------------------

# 3. P1 --- 世界观百科 / 通用条目

> 先设计数据模型，再做迁移。评估"通用条目 +
> 类型化扩展表"，不要把所有内容塞进难以查询的
> JSON，也不要无必要地复制人物 CRUD。

-   [x] **LORE-001：通用条目模型设计**（已完成，Schema v13，通用 `LoreEntities` + `LoreRelations` 稳定 ID 关联表，支持 JSON 自定义属性、封面、Wiki 双链与反向引用，通过 `test/lore_entity_test.dart` 与 `test/lore_hierarchy_relation_test.dart` 验证）
    -   评估条目
        ID、世界观归属、类型、名称、描述、封面、标签、时间字段。
    -   支持模板、自定义字段、Wiki 双链、反向引用。
    -   关联使用稳定 ID，不依赖名称。
    -   验收：先提交模型、迁移和查询设计，再编码。
-   [x] **LORE-002：地点管理 MVP**（已完成，位于 `lib/data/database/tables/lore.dart`、`daos/lore_dao.dart`、`lore_entity_dialog.dart` 与 `lore_entity_detail_dialog.dart`，支持国家/地区/城市/建筑父子树形层级、面包屑溯源、环路防护、稳定 ID 关联常驻/统治/出生人物，通过 `test/lore_hierarchy_relation_test.dart` 验证）
    -   国家、地区、城市、建筑、遗迹等地点。
    -   支持父子地点、描述、图片、标签及人物/事件关联。
    -   支持搜索、关联、导出和一致性检查。
-   [x] **LORE-003：组织与势力管理 MVP**（已完成，位于 `lib/data/database/tables/lore.dart`、`daos/lore_dao.dart`、`lore_entity_dialog.dart`、`lore_entity_detail_dialog.dart` 与 `character_detail_page.dart`，Schema v14，支持组织类别/核心宗旨/势力现状专属模板、上下级架构、领袖职务高亮与排序、势力间外交关系【同盟/敌对/从属/贸易】与角色双向归属，通过 `test/lore_faction_relation_test.dart` 验证）
    -   组织类型、简介、目标、状态、标志/图片。
    -   支持成员、上下级组织、敌对/合作关系。
    -   可选记录人物加入/退出时间。
    -   通过稳定关联连接人物，不只保存文本名称。
-   [x] **LORE-004：物品与装备**（已完成，位于 `lib/features/world/lore_entity_dialog.dart`、`lore_entity_detail_dialog.dart` 与 `character_detail_page.dart`，复用 Schema v14 `LoreEntities` + `LoreRelations` + `LoreEntityRelations`，支持装备类别/品阶稀有度/持有状态/来源/特效/代价结构化模板，支持持有者与工匠制造者高亮排序、地缘存放与归属组织关联、以及角色详情页随身装备双向展示，通过 `test/lore_item_equipment_test.dart` 验证）
    -   名称、类别、描述、持有者、制造者、来源、状态和图片。
    -   可关联人物、组织和事件。
-   [x] **LORE-005：种族与生物设定**（已完成，位于 `lib/features/world/lore_entity_dialog.dart`、`lore_entity_detail_dialog.dart` 与 `character_detail_page.dart`，复用 Schema v14 `LoreEntities` + `LoreRelations` + `LoreEntityRelations`，支持种族类别/平均寿命/生理外貌特征/生活习性/信仰崇拜结构化模板与徽章卡片，支持起源母种族与衍生亚种树形层级、角色血脉纯混/始祖关联、发源故土栖息地与宿敌同盟关联，通过 `test/lore_race_and_ability_test.dart` 验证）
    -   基本信息、特征、寿命、习性、文化等可定制字段。
    -   支持人物与种族关联，不把规则写死在 UI。
-   [x] **LORE-006：能力与规则体系**（已完成，位于 `lib/features/world/lore_entity_dialog.dart`、`lore_entity_detail_dialog.dart` 与 `character_detail_page.dart`，复用 Schema v14 `LoreEntities` + `LoreRelations` + `LoreEntityRelations`，支持能力分类/威能阶位/生效方式/修行前置/反噬代价结构化模板与徽章卡片，支持基础体系与进阶禁咒体系技能树、掌握宗师与修行者关联、附魔载体与属性相生相克关联，通过 `test/lore_race_and_ability_test.dart` 验证）
    -   魔法、超能力、科技体系等分类。
    -   支持说明、限制、代价、等级和前置条件。
-   [x] **LORE-007：知识网络视图**
    -   人物、地点、组织、物品、事件等统一网络（`knowledge_network` 模块：实体同构化聚合、统一前缀 ID 隔离、多维关联映射）。
    -   支持按实体类型（8类）与关联类型（7类）过滤，支持关键字搜索与 Ego-network 聚焦高亮（1度邻接高亮/全网淡化）。
    -   大规模网络性能保护：Canvas 连线与标签绘制、LOD 视口保护、视口外裁剪（Viewport Culling）、向心力导向与星系轨道排布算法引擎（Galaxy/Force/Radial）。
    -   单测与 Widget 测试 100% 覆盖（`test/knowledge_network_test.dart`）。

------------------------------------------------------------------------

# 4. P1 --- 人物设定版本历史

-   [x] **HISTORY-001：版本快照**（已完成，位于 `lib/core/history/models/character_snapshot.dart`、`lib/data/database/daos/revision_dao.dart` 与 `lib/providers/revision_provider.dart`，支持基本信息、立绘头像、小传正文、自定义扩展属性与标签全套结构化快照序列化与旧版向上兼容，支持手动/自动/回滚备份来源标记，支持重要里程碑标记 ⭐ 防自动修剪淘汰策略，通过 `test/character_revision_history_test.dart` 验证）
    -   重要修改时手动或自动创建快照。
    -   记录时间、来源、备注；设计历史保留策略。
-   [x] **HISTORY-002：版本差异对比**（已完成，位于 `lib/core/history/diff/character_revision_diff.dart`、`lib/core/history/diff/text_diff_util.dart` 与 `lib/features/world/revision_history_dialog.dart`，支持基本字段新旧值对照、自定义属性键值对新增/删除/修改标注、标签体系增删 Chips 标记、以及小传长文本 LCS 逐行 Diff 对比与红绿高亮，通过 `test/character_revision_history_test.dart` 验证）
    -   比较基本字段、自定义字段、描述、标签。
    -   显示新增、删除、修改；长文本提供可读差异视图。
-   [x] **HISTORY-003：安全恢复**（已完成，位于 `lib/providers/revision_provider.dart` 与 `lib/features/world/revision_history_dialog.dart`，支持选择性字段安全恢复：自由勾选小传/基本信息/自定义字段/标签，恢复前强制触发全量自动归档备份快照并清晰呈现变动影响范围，明确保护关联关系与相册媒体边界绝不破坏，通过 `test/character_revision_history_test.dart` 验证）
    -   支持恢复完整版本或选择性恢复字段。
    -   恢复前保存当前状态快照并展示影响范围。
    -   关系、图片和关联实体的恢复边界必须明确；失败可回滚。
-   [x] **HISTORY-004：其他实体历史（百科词条与编年史大事件）**（已完成，位于 `lib/core/history/models/lore_snapshot.dart`、`lib/core/history/diff/lore_revision_diff.dart`、`lib/core/history/models/event_snapshot.dart`、`lib/core/history/diff/event_revision_diff.dart`、`lib/providers/revision_provider.dart` 与 `lib/features/world/revision_history_dialog.dart`；复用 Schema v15 `EntityRevisions` 历史表与 `RevisionDao`，保持 100% 架构向前兼容；支持百科词条地点/组织/装备/种族/能力规则全字段多维快照、长文本逐行 Diff 对比、自由勾选【正文/梗概/基本信息/专有扩展属性/标签】选择性安全恢复与恢复前自动创建归档快照；支持编年史大事件结构化快照、差异对比与二次确认安全恢复；在百科详情、编辑弹窗及编年史、人物生平卡片提供统一版本历史与恢复入口，通过 `test/other_entities_revision_history_test.dart` 验证）
    -   地点、组织、物品、种族、能力与编年大事件全面复用版本历史能力。

------------------------------------------------------------------------

# 5. P2 --- 故事线、章节与场景

> 这是向小说/漫画创作工具扩展的方向。先做轻量策划，不急于实现完整文字编辑器。

-   [x] **STORY-001：作品与故事线**（已完成，位于 `lib/data/database/tables/stories.dart`、`lib/data/database/daos/story_dao.dart`、`lib/providers/story_provider.dart` 与 `lib/features/story/story_work_dialog.dart`；Schema v15 引入 `StoryWorks`，支持按世界观严格隔离多作品项目、作品体裁、创作状态、封面海报与梗概管理、统计与级联删除，通过 `test/story_workbench_test.dart` 验证）
    -   一个世界观可包含多个作品/项目。
    -   作品包含主线、支线和故事阶段；关联人物与世界观。
-   [x] **STORY-002：章节与场景**（已完成，位于 `lib/data/database/tables/stories.dart`、`lib/data/database/daos/story_dao.dart`、`lib/providers/story_provider.dart`、`lib/features/story/story_chapter_dialog.dart`、`lib/features/story/story_scene_dialog.dart` 与全景工作台 `lib/features/story/story_workbench_page.dart`；支持按分卷/故事阶段折叠分组与排序、章节状态与字数统计；分镜场景支持关联 POV 视点人物、百科地点/发生地、发生时间、氛围基调、出场角色群多选与聚合详情流式呈现，通过 `test/story_workbench_test.dart` 验证）
    -   章节有排序、标题、摘要、状态。
    -   场景有概要、发生时间、地点、POV 人物。
    -   场景可关联人物、组织、事件、物品。
    -   暂不要求完整小说编辑器。
-   [x] **STORY-003：人物出场记录**（已完成，位于 `lib/data/database/daos/story_dao.dart`、`lib/providers/story_provider.dart`、`lib/features/story/story_cast_dialog.dart` 与 `lib/features/character/character_story_appearance_section.dart`；支持从场景关联动态聚合人物出场总场次、覆盖章节数、POV 视点场次，计算严格遵循叙事时序的首次登场与最近登场；在角色详情页新增“故事线出场记录”专属卡片，在故事工作台新增“作品登场角色表 (Cast Index)”榜单与搜索过滤，通过 `test/story_character_appearances_test.dart` 验证）
    -   从场景关联汇总人物出场章节和场景。
    -   查看首次/末次出场；不维护容易失真的重复文本。
-   [x] **STORY-004：故事线时间检查**（已完成，位于 `lib/core/consistency/rules/story_timeline_consistency_rule.dart` 的 `StoryTimelineConsistencyRule`、`lib/core/consistency/consistency_checker_engine.dart`、`lib/core/consistency/consistency_models.dart` 与 `lib/features/world/consistency_checker_dialog.dart`；稳定规则 ID 为 `RULE_STORY_TIMELINE`，归类于 `IssueCategory.story`，支持按大纲时序智能比对场景先后与发生时间倒错、自动豁免“回忆/倒叙/插叙/闪回”片段；结合编年史生卒年诊断角色逝世后或出生前出镜登场，自动豁免“亡魂/托梦/前世”设定；诊断分镜时间与引用的世界编年史大事件记录年份冲突；排查已定稿章节中的空白分镜场景；支持一键直达故事工作台进行定位修正，通过 `test/story_timeline_consistency_test.dart` 验证）
    -   对比场景顺序、故事内时间和世界编年史。
    -   统一交由一致性检查器呈现。
-   [x] **STORY-005 / EXPORT-002：创作成品化与剧本分镜大纲导出**（已完成，位于 `lib/core/export/story/`、`lib/features/story/story_export_dialog.dart` 与 `story_workbench_page.dart`；支持三大导出格式：高颜值标准排版手册 HTML（内置自适应双栏、章节分镜导航与 `@media print` 打印/PDF 分页排版）、单一整合 Markdown 大纲剧本文档、以及按分卷分章归档的 Markdown ZIP 工程包；支持自主勾选导出模块（梗概、演职人员表、分镜卡片、正文、字数统计）与章节范围选择；通过 `test/story_script_export_test.dart` 6/6 全绿验证）
    -   导出为单文件高颜值排版 HTML，支持现代排版与打印 PDF。
    -   导出为单一整合 Markdown 大纲剧本文档。
    -   导出为分卷分章 Markdown ZIP 工程包。
    -   支持自由选择导出章节与包含的内容模块。
    -   在故事创作工作台顶栏提供一键导出入口。

------------------------------------------------------------------------

# 6. P2 --- 平台、隐私与 AI

## 正式版（下一版本）

> 版本号定为 `3.0.0`。检查更新、正式签名与正式包名在同一版发布。此后每次发版都须走完整的发布检查。
>
> 实施顺序：MIGRATE-001 → UPDATE-001 → RELEASE-002 → RELEASE-001 → UI-001 → 从 v2.3.0 完整演练搬家与升级 → 更新 README 各语言版与发布说明 → 草稿 Release。

-   [x] **MIGRATE-001：完整项目包能导出就能恢复**（已完成，位于 `lib/core/backup/project_backup_service.dart` 的 `ProjectBackupLimits`，通过 `test/project_backup_limits_test.dart` 验证）
    -   v2.3.0 导出时不检查上限，恢复时却拒绝超过 5000 个文件、单文件超过 50 MB 或总量超过 1000 MB 的包，搬家用户可能在卸载旧版后才发现恢复不了。
    -   上限放宽为 50000 个文件、单文件 500 MB、总量 4000 MB；导出与恢复共用同一组上限，超出时在导出前就提示原因，且不影响已有的备份文件。
    -   搬家说明须写明：在新版核对数据无误后，再卸载旧版。
-   [-] **MIGRATE-002：用真正的 v2.3.0 备份演练搬家**（真实旧版样本、M1～M9 自动化迁移测试及缺图恢复提示已完成，位于 `test/fixtures/backup_v2.3.0/`、`test/backup_migration_v230_test.dart` 与 `test/backup_restore_ui_test.dart`）
    -   **剩余**：Linux CI（`ubuntu-latest`）已于 PR #15 通过并复核大小写敏感路径；仍需维护者使用正式签名包完成实机演练（Android 从 v2.3.0 导出并在新版恢复，以及 Windows 备用机/虚拟机从 v2.3.0 覆盖安装）。
    -   已由 `v2.3.0`（`c1e7ab9`，Schema v17）真实代码生成覆盖全部 26 张表、9 张 `.png`/`.jpg`/`.webp` 图片、回收站人物/世界观与深色主题的样本包，并通过 M1～M9 逐表逐列与图片 SHA-256 比对。
    -   M9 缺图处理已补齐：`inspectBackup` 统计包内实际图片数并计算缺少张数，`SettingsPage` 恢复确认弹窗与恢复完成提示均明确告知缺少张数，由用户决定取消或继续恢复（不直接拒绝，避免用户仅有的备份无法恢复）。
    -   验收：自动化测试 M1～M9 与界面测试全部通过；实机演练清单由维护者完成。
-   [-] **UPDATE-001：检查更新并前往下载**（代码与测试已完成，位于 `lib/core/update/`、`lib/features/update/` 与 `tool/update_info.dart`，通过 `test/update_check_test.dart`、`test/update_ui_test.dart` 验证）
    -   **剩余**：建立 GitHub `update-info` 分支，并在网站仓库加入 `public/ocmanager/v1/latest.json`（须先有签名文件）；在 Windows 和 Android 上用真实服务器实测；随 3.0.0 修改 README 各语言版。
    -   主、备公钥已填入 `update_config.dart`，由测试检查；私钥由维护者离线保管。
    -   更新信息地址为 `https://icelolly.org/ocmanager/v1/latest.json`，随个人网站一起发布，不另设子域名；安装包放在 `https://dl.icelolly.org/oc_manager/`；同一份文件也放在 GitHub 仓库的专用分支，作为备用来源。
    -   更新信息用 Ed25519 签名，应用内置主、备两把公钥。私钥由维护者离线保管，不放服务器或 GitHub。
    -   更新信息包含版本号、更新说明、各平台下载地址、文件大小、SHA-256、递增序号和当前官方域名。应用验签后才采用新域名并记住，因此换域名不需要发新版。
    -   启动时自动检查，默认开启，每天最多一次；首次启动先显示一次说明并可当场关闭，设置里提供开关与“立即检查”。
    -   自动检查先查自有服务器，失败再查 GitHub，且至少每 30 天查一次 GitHub；手动检查两边都查，取序号较新的一份。防止旧域名易主后一直返回旧的签名信息。
    -   不接受序号比已见过的更旧的信息，只提示更高的版本号；仅使用 HTTPS，下载链接限定在已验签的官方域名、它的 `dl.` 子域名与本项目的 GitHub Releases。
    -   自动检查失败时不打扰用户，手动检查才提示原因。有新版只轻提示，同时提供“官方服务器”和“GitHub”两个下载入口，并显示已验签的 SHA-256；不自动下载或安装。
    -   请求不附带用户数据。Android 正式版需新增 `INTERNET` 权限；README 各语言版的“不用联网”与隐私说明同步修改，写明会连接官方服务器和 GitHub，对方能看到 IP。
    -   验收：覆盖有新版、已是最新、断网、超时、签名不符、内容异常、版本或序号回退、换域名、改查 GitHub、关闭自动检查的测试。
-   [-] **RELEASE-002：Android 正式签名与正式包名**（包名、签名配置、`AppId` 与[搬家说明](docs/安卓搬家说明.md)已完成，通过 `test/release_identity_test.dart` 验证）
    -   **剩余**：新应用图标已加入，待维护者确认是否定稿；从 v2.3.0 实机演练搬家与 Windows 覆盖升级。
    -   v2.3.0 及更早版本使用调试签名与示例包名 `com.example.oc_manager`，本版一次性更换；正式包名为 `io.github.vusiif.ocmanager`。
    -   缺少正式签名时，发版构建须直接失败，不得退回调试签名。
    -   更换后系统视为另一个应用，旧数据不会自动带过去；须提供“v2.3.0 导出完整项目包、新版恢复”的迁移说明。
    -   v2.3.0 没有更新提醒，旧用户只能从 Release 页面得知换包。
    -   签名文件已由维护者生成，证书指纹记录在 `android/release-certificate.sha256`；签名文件与密码至少保留两份离线备份。
    -   Windows 安装包先把 `AppId` 固定为 `OC Manager`；本版不做代码签名。
    -   Windows 与 Android 都换成新应用图标（已换）。
    -   验收：按迁移说明从 v2.3.0 搬到新版，人物、图片与关系图完整；Windows 能从 v2.3.0 覆盖升级。
-   [-] **RELEASE-001：由 CI 构建发布包**（流程与工具已完成，位于 `.github/workflows/release.yml`、`tool/release.dart` 与 `tool/sign_apk.sh`，通过 `test/release_tool_test.dart` 验证；步骤见 `docs/开发指南.md`「发布新版本」）
    -   **剩余**：维护者在 GitHub 建立 `release` 环境；合并后手动运行一次，确认两个平台都能在 GitHub 上构建；用正式标签完整走一遍。
    -   推送版本标签后，CI 核对版本号、运行测试，构建 APK 与 Windows 安装包，核对安卓证书指纹，计算校验值并创建草稿 Release，由维护者确认后发布。
    -   签名文件只存于需要维护者批准的 GitHub 发布环境，不进入仓库和日志；固定 Inno Setup 版本。
    -   公开顺序：GitHub Release → `dl.icelolly.org` 的安装包并核对校验值 → 最后才更新 `latest.json`。
    -   验收：CI 产出的 APK 使用正式签名，且能覆盖安装上一个正式签名版本。
-   [-] **UI-001：界面重构，减少同时显示的部件**（已随 PR #18 合入 `main`，入口核对见 [`docs/UI重构R4走查结果.md`](docs/UI重构R4走查结果.md)）
    -   **剩余**：维护者真机试用（先备份），修完发现的问题。
    -   以 `prototype/ui-3.0.html` 为准（方向已由维护者确认）。用浏览器直接打开，顶部可切换手机、深色、大字并跳到任意页面。原则：先挪位置，不删功能；要删除任何功能须先问维护者。
    -   不改数据库、备份格式与关系图编辑器内部，只改编辑器的入口。若工期拖长，可移到 3.1，不阻塞签名与发版流程。
    -   **UI-001a 外壳与导航**：只留一条标题栏（位置、搜索、更多）；世界观内用带文字的五个入口：人物、关系、百科、时间线、故事；宽屏在左侧，窄屏在底部。家谱归入关系，知识网络归入百科。
    -   **UI-001b 首页**：只留“继续创作”与“我的世界观”，去掉欢迎横幅。
    -   **UI-001c 人物列表**：以立绘卡片为主，看板和表格收进“显示”；分组改为顶部筛选，只占一行，放不下时横向滚动。
    -   **UI-001d 人物页**：默认阅读，隐藏空栏目；点“编辑”后才出现输入框与“还可以添加”。
    -   **UI-001e 其余页面与用词**：关系、百科、时间线、故事统一样式；“泳道看板”“全景数据大盘”等改为日常用词。
    -   **不得丢失的入口**：标签、模板、草稿箱、回收站、快捷键指南、设置；分组的新建、改名、删除，以及把人物移到其他分组（原为侧栏拖拽，改后须有菜单操作）；统计、一致性检查、设定集、数据包导入导出、锁定、版本历史、长图海报。
    -   **原型已补齐**：深色主题、草稿箱与快捷键指南（都在首页“更多”里）、分组管理、家谱页、故事编辑页、人物详情各栏目、词条详情、搜索与命令合并、锁定提示条、首次打开的引导。
    -   验收：每一小步单独提交并通过全部测试；宽屏、窄屏、大字号、深浅主题都检查；上述入口逐项核对。
    -   **进度（2026-12-31）**：a～e 与 R1～R4 已完成并合入，合并后的测试、安卓编译与 Windows 编译均通过（见 `STATUS.md`）。
    -   **剩余步骤**：见 [`docs/UI重构收尾计划.md`](docs/UI重构收尾计划.md)。R1 三张图可缩放拖动（已完成）→ R2 换掉残留旧弹窗与旧搜索页（已完成）→ R3 迁移旧测试并删除旧文件（已完成）→ R4 全面走查（已完成）→ R5 文档、CI、合并（已完成）与真机试用（未做）。
    -   **旧界面收尾**（已完成，2026-12-31）：旧测试已改为检查新界面，旧文件已删除。上文已完成条目里提到的 `lib/features/command_palette/`、`lore_entity_dialog.dart`、`lore_entity_detail_dialog.dart` 等位置不再存在。
    -   **已定并实现（2026-12-30）**：草稿人物用虚线框区分，可在“显示”或关系图菜单里隐藏（默认显示）；回收站保留天数可自行更改（默认 30 天，可选不自动清除）。关系图编辑器内部未加虚线框和隐藏。
    -   README 各语言版写明的“30 天”随 3.0.0 一起更新。
-   [-] **PROFILE-001：人物资料表**（代码与测试已完成，通过 `test/info_table_test.dart` 验证；交互见 `prototype/character-info.html`；真机未测）
-   [-] **AVATAR-001：头像生成器**（代码与测试已完成，位于 `lib/core/avatar/` 与 `lib/features/character/avatar_maker_dialog.dart`，通过 `test/avatar_maker_test.dart` 验证；交互与画风见 `prototype/avatar-maker.html`；维护者 2026-12-28 提出）
    -   给没有图片的用户用：先从猫娘、吸血鬼等 22 种常见角色里挑（人设里写到的排在最前，发型和衣服跟着性别，发色、瞳色、肤色照资料来），或按风格随机，想改再进“改一改”换部件和颜色；喜欢的部分可以锁住再随机换其他的。只用应用自带的部件在本机拼图，不联网、不用 AI。
    -   入口：没有头像的人物页，编辑人物时“选择图片”旁边，以及世界观“…”菜单里的“给没有图片的人配头像”（一次配好所有人，先过目再保存，可整批撤销）。
    -   生成结果按普通图片保存，沿用现有头像的存储、备份与导出，不改数据库。
    -   先只做一种扁平风（维护者 2027-01-01 定），画风以后可以另画一套。部件是数据，见 `lib/core/avatar/avatar_parts.dart`。选过的样子写在 PNG 文件里，所以以后能接着改，不另存数据。
    -   **剩余**：真机试用。原定 3.1，维护者 2026-12-31 决定提前，随 3.0.0 发布。
    -   验收：断网可用；生成的头像在卡片、关系图、长图和备份恢复后都正常；窄屏、大字号、深浅主题都检查。

## 3.1

-   [ ] **UI-002：关系图编辑器换成 3.0 界面**（维护者 2027-01-02 定：留到 3.1，3.0.0 不动）
    -   现状：“编辑关系图”和“编辑家谱”打开的仍是 2.3 的界面（`lib/features/relation_editor/`），没有使用 3.0 组件。
    -   顶栏、人物栏、侧栏、弹窗和按钮换用 `lib/core/design/ui/ui.dart` 的组件，样式和用词与其他页面一致。
    -   连线显示关系说明，长文字的处理与“关系”页一致；填写“备注”时同样提示 12 个字以内最清楚。
    -   草稿人物用虚线框区分，并可隐藏。
    -   不改数据库与备份格式；拖动、连线、撤销、家谱和导出等功能不能少，要删除任何功能须先问维护者。
    -   验收：`test/relation_editor/` 全部通过；宽屏、窄屏、大字号、深浅主题都检查；电脑和手机真机都试过。

## 跨设备同步

-   [ ] **SYNC-001：同步架构调研**
    -   明确目标、服务端部署、账户、隐私边界和成本。
    -   设计记录级同步、冲突解决、删除标记、图片同步、断网重试和版本兼容。
    -   禁止直接同步正在使用的 SQLite 数据库文件。
    -   验收：先提交技术方案和风险分析。
-   [ ] **SYNC-002：同步 MVP（评审后）**
    -   Windows 与 Android 同步选定世界观。
    -   支持断点续传、重试、冲突提示、暂停和关闭。
    -   禁止静默覆盖。

## 本地加密

-   [ ] **SEC-001：加密方案调研**
    -   明确数据库、图片、导出包、临时文件和备份的加密范围。
    -   评估 Windows Credential Manager / Android Keystore。
    -   设计忘记密码、密钥轮换、备份恢复和迁移。
    -   验收：先做威胁模型与可恢复性评审。
-   [ ] **SEC-002：加密 MVP（评审后）**
    -   用户主动启用，说明影响和恢复责任。
    -   密钥不得明文进入配置、数据库或日志。
    -   覆盖异常退出和设备迁移。

## AI 设定助手

-   [ ] **AI-001：只读问答原型**
    -   基于当前世界观回答问题，并引用人物/事件/条目来源。
    -   区分数据库事实与模型推断。
    -   默认只读；未经同意不得上传私有设定。
-   [ ] **AI-002：AI 辅助一致性检查**
    -   AI 只提供候选问题和解释；确定性规则引擎仍是基础。
    -   建议必须由用户确认。
-   [ ] **AI-003：可控写入（远期）**
    -   先稳定只读能力。
    -   写入前展示变更预览，并具备快照、事务和撤销能力。
-   [ ] **AI-004：推演接下来的剧情（4.0）**（维护者 2026-12-28 提出）
    -   **已定**：直接做进应用，随 4.0 发布，不另做工具，也不为 AI 单开长期分支，跟 4.0 其他改动一样分小块提交；用户自备密钥，不经过我们的服务器，也不代付费用。
    -   **建议方案，动手前再确认**：
        -   在故事页选起点场景、参与人物和想要的走向，AI 给出几种走向，并说明依据和可能冲突的设定。
        -   选中的结果经用户预览、确认后只存成草稿，可撤销；AI 不直接改动正式设定。
        -   可以先于 AI-001～AI-003 做；自备密钥的做法也用于本节其他联网 AI 功能。
        -   服务地址可自填，以便使用接口兼容的其他服务或本机模型。
    -   **联网与隐私**：默认关闭，不开启时照常离线使用；发送前列出要发的内容，可逐项去掉；密钥只存系统安全存储，不进数据库、备份、导出和日志。
    -   **先验证再写代码**：用一个真实世界观整理出人物、关系和最近几幕，手动交给 AI 推演几次，确认结果有用，并据此定下要给的材料和问法。
    -   **动手前须定**：首批支持哪些服务；草稿存在哪里、是否需要改数据库；世界观较大时如何挑选要发送的内容。
    -   验收：未开启时不发出任何 AI 请求；断网、密钥无效、余额不足和中途取消都有明确提示，且不影响已有内容；备份与导出中查不到密钥。

------------------------------------------------------------------------

# 7. P2 / P3 --- 模板与生态

-   [x] **TPL-001：模板分享与导入**（已完成，位于 `lib/core/services/template_transfer_service.dart` 与 `lib/features/template/template_transfer_dialogs.dart`，支持纯字段定义 JSON 导出/导入、旧字段类型降级兼容、冲突预检与创建副本/覆盖/跳过三维策略，通过 `test/template_transfer_test.dart` 验证）
    -   导出/导入人物模板；只包含字段定义，不包含人物隐私数据。
    -   导入前预览冲突和兼容性；定义旧模板迁移策略。
-   [x] **TPL-002：官方模板集合**（已完成，内置 5 套预设：奇幻冒险者档案、现代都市日常、科幻星际设定、TRPG 跑团调查员、核心反派/对立角色，支持在模板管理页一键预览并导入，通过 `test/template_transfer_test.dart` 验证）
    -   奇幻、现代、科幻、TRPG、反派、配角等示例。
    -   模板是可选起点，不限制自定义。
-   [ ] **ECOSYS-001：扩展接口调研**
    -   仅在真实需求出现后设计。
    -   先定义权限、数据边界和版本兼容；不开放任意代码执行。

------------------------------------------------------------------------

# 8. 持续 UX 与性能优化

-   [x]
    **UX-002：最近项目与快速切换**（已完成，位于 `lib/core/services/recent_items_service.dart`、`lib/features/shell/workspace_recent_section.dart` 与 `lib/features/main_shell.dart`，支持记录最近访问世界观/人物、置顶固定收藏、工作台 Hub 速览与顶栏历史快速切换，通过 `test/recent_items_test.dart` 验证）
-   [x]
    **UX-003：快捷键体系**（已完成，位于 `lib/app.dart`、`lib/features/shell/shortcuts_help_dialog.dart` 与 `lib/features/main_shell.dart`，支持 `Ctrl+K` 命令面板、`Ctrl+F` 搜索、`Ctrl+N` 新建、`Ctrl+G` 关系图、`F1 / Ctrl+/` 快捷键指南及图谱画布全套快捷键，带文本编辑态安全守卫，通过 `test/shortcuts_help_test.dart` 验证）
-   [x]
    **UX-004：空状态与引导**（已完成，位于 `lib/core/services/sample_world_service.dart`、`lib/features/main_shell.dart` 与 `lib/features/world/world_list_page.dart`，在工作台与世界观列表空状态提供可选的「体验/导入示例世界观」事务级一键播种，包含 4 位带维基双链与雷达属性的角色、4 条关系与排布完备的主关系图画布，不强迫导入，通过 `test/sample_world_service_test.dart` 验证）
-   [x]
    **UX-005：大数据量性能**（已完成：`WorldDetailPage` 经典卡片与分组列表全面改为 `ListView.builder` 懒加载虚拟化；`WorldTableView` 新增每页 50 条分页控制条；新增 `test/large_dataset_performance_test.dart` 覆盖 1,000 角色 + 1,500 关系 + 1,000 编年史事件查询/检索/统计、1,000 卡片虚拟化断言、表格分页及千节点视口裁剪压测 4/4 通过）
-   [x] **UX-006：Android
    体验复核**（已完成，位于 `lib/features/main_shell.dart` 与 `lib/features/shell/workspace_hub_view.dart`，< 720px 窄屏自动切换为 `Drawer` 抽屉侧栏与单列卡片流，接入 `PopScope` 系统返回键分级回退，标题栏防溢出，已通过 `test/mobile_layout_test.dart` 及 `flutter build apk --release` 构建验证）
-   [x]
    **UX-007：无障碍与可读性**（已完成：为 `OcAvatar`、`OcCard`、`WorldCard`、`EmptyStateView` 与 `SearchPage` 全面补充 `Semantics` 语义标签、装饰元素排除、键盘焦点轮廓高亮、搜索结果 `liveRegion` 播报及 1.8x–2.0x 大字体防溢出适配，通过 `test/accessibility_test.dart` 3/3 验证）

------------------------------------------------------------------------

# 8.5 架构巡检与工程加固待办（2026-12-06 巡检新增）

## P0（立即处理：仓库卫生与数据完整）

-   [x] **REL-001：清理源码仓库中的 `.apk` / `.exe` 二进制产物并规范 Release 发布**（已完成：已重写 Git 历史彻底清除 6 次历史提交中的 `Output/` 二进制产物，`.git` pack 体积由 `71.85 MiB` 降至 `1.10 MiB`；已在 `.gitignore` 添加 `/Output/`、`*.apk`、`*.aab`、`*.exe`、`*.msi`、`*.msix`、`*.ocpkg` 拦截规则；本地 `Output/` 5 个产物完整保留且未被跟踪；已强制同步 `main` 与 `v1.1.0` tag 至 GitHub）
-   [x] **DATA-001：补全世界观回收站的百科层级与关联快照**（已完成：新增 `lib/providers/trash/world_lore_trash_helper.dart`，更新 `world_trash_handler.dart` 与 `character_trash_handler.dart`，采用两阶段外键安全恢复完整保留 `LoreEntities.parentId` 层级、`LoreRelations` 与 `LoreEntityRelations`，并兼容旧快照，通过 `test/trash_and_isolation_test.dart` 14/14 验证）
-   [x] **DATA-002：升级 `.ocpkg` 分享包与设定集导出覆盖 Schema v10–v15 实体**（已完成：`.ocpkg` 升至 manifest v2.0，新增 `lib/core/export/package/oc_package_v2_importer.dart` 实现百科实体两阶段层级恢复、`LoreRelations`/`LoreEntityRelations`、多画布/布局与故事作品/章节/分镜外键重映射，兼容旧版 v1.0 包；设定集 HTML/Markdown ZIP 与弹窗新增可选“世界观百科图鉴”章节并做好 XSS 转义；通过 `test/oc_package_test.dart` 与 `test/booklet_export_test.dart` 14/14 验证）

## P1（性能、依赖与工程治理）

-   [x] **PERF-002：数据库二级索引、唯一约束与 Schema v16 迁移**（已完成：`lib/data/database/app_database.dart` 升至 Schema v16，为全部高频外键列补充 31 个二级索引，新增 `graph_layouts` 画布级部分唯一约束 `idx_graph_layouts_unique_canvas_char` 并在 v15→v16 迁移前自动去重，已重新生成 Drift 代码并通过 `test/database_migration_test.dart` 与 `EXPLAIN QUERY PLAN` 索引命中验证）
-   [x] **SEARCH-001：深度搜索可扩展性与边界加固**（已完成：新增 `lib/core/util/sql_like_escape.dart` 严格转义 `LIKE` 通配符 `%`/`_`/`\`；重构 `CharacterDao.searchCharactersDeep` 改为索引化 SQL `JOIN` 消除全表拉取与 SQLite 参数上限，并更新 `LoreDao.searchEntities`；新增 `lib/core/services/global_search_service.dart` 接入 `SearchPage` 统一检索人物、世界百科、编年史与故事场景；通过 `test/search_page_test.dart` 含 1,200+ 角色与通配符边界测试全绿验证）
-   [x] **DEP-001：EOL 依赖迁移评估与世界观锁定能力闭环**（已完成：移除已标记 EOL 的 `sqlite3_flutter_libs` 依赖，直连 `sqlite3: ^3.0.0` 通过 Dart Native Assets 打包并通过本地测试验证；新增 `lib/core/services/world_lock_guard.dart` 落实 `Worlds.isLocked` 只读防误改保护锁，覆盖 `WorldActions`、`CharacterActions` 与 `WorldDetailPage` 顶部锁定提示条及一键解锁，通过 `test/world_lock_guard_test.dart` 2/2 验证）
-   [x] **DOC-003：全仓库版本号对齐、`project-docs` 同步与文档去重**（已完成：统一版本号至 `v2.2.0+6` 覆盖 `pubspec.yaml`、`installer.iss`、`README.md`、`STATUS.md`、`CLAUDE.md`；已从 `vusiif/project-docs` 同步新版 `PROGRESS.md` 与 `ROADMAP.md`；清理 `README.md` 重复章节与过期旧数字）
-   [x] **QA-003：强化 CI 质量门禁与跨平台构建验证**（已完成：`.github/workflows/ci.yml` 新增 `dart format --output=none --set-exit-if-changed lib test` 门禁以及 `build_windows` / `build_android` 发布构建 job；`test/database_migration_test.dart` 已消除 `USERPROFILE` 宿主路径依赖，替换为确定性 v1→v16 全路径夹具迁移测试并通过 3/3 验证）

------------------------------------------------------------------------

# 9. 建议执行顺序

## Next：下一阶段（Relation Studio 2.0 关系图内核重构）

> 详细设计、架构契约与验收清单见 [`docs/Relation_Studio_2.0_重构实施计划.md`](docs/Relation_Studio_2.0_%E9%87%8D%E6%9E%84%E5%AE%9E%E6%96%BD%E8%AE%A1%E5%88%92.md)（已对齐 `v2.2.0+6` / Schema v16 / 纯 Dart Canvas 自绘方案）。

-   [x] **RS-P0（RS-001 ~ RS-004）**：基线固化、脱敏测试 fixture、`lib/features/relation_editor/` 隔离模块与 `/world/:worldId/graph-v2` Canvas 原型（已完成：实现 `ViewportState`、`GraphDocument`、`EditorSessionState`/`InteractionTransientState`、`GraphDocumentLoader`、`RelationCanvasPainter`、`RelationCanvasSurface`、`RelationEditorPage` 及 `test/relation_editor/` 脱敏夹具与测试；验证：`dart format` 330 文件 0 变更、`flutter analyze` 0 issues、全量 `flutter test` 323/323 通过）
-   [x] **RS-P1（RS-010 ~ RS-014）**：`GraphDocument`/`GraphRepository`、`ViewportController`（负坐标/锚点缩放）、统一指针状态机、`CommandEngine`（事务确认 + 失败保栈 + `WorldLockGuard` 只读守卫）与多选批量移动（已完成：实现 `GraphRepository`、`ViewportController`、`GraphCommand`/`CommandEngine`、`InteractionController`、`RelationEditorController` 并接入 `RelationEditorPage` 与框选渲染；验证：`dart format` 339 文件 0 变更、`flutter analyze` 0 issues、`test/relation_editor/` 27/27 及全量 `flutter test` 337/337 通过）
-   [x] **RS-P2（RS-020 ~ RS-025）**：统一 `SceneGeometryBuilder`（普通多边 lane、家谱正交干支线、标签避让、真实曲线命中）与连线/编辑命令化（已完成：实现 `SceneGeometry`、`SceneGeometryBuilder`、`SceneHitTester`、关系与家谱 CRUD/Undo-Redo 命令、锚点拖拽吸附、连线模式两端点选、重叠边消歧菜单与快捷编辑弹窗；验证：`dart format` 345 文件 0 变更、`flutter analyze` 0 issues、`test/relation_editor/` 37/37 及全量 `flutter test` 347/347 通过）
-   [x] **RS-P3（RS-030 ~ RS-035）**：新版三栏/移动端布局、可搜索可定位可一键放置的人物资源库、上下文检查器、可折叠小地图与缩放控制（已完成：实现 `EditorTopBar`、`FloatingModeToolbar`、`CharacterLibraryPanel`、`ContextInspectorPanel`、`EditorMinimap`、`ZoomControlBar`、`AvatarImageCache`、`EditorNodeViewMode`（`standard`/`compact`/`pedigree`）、快捷键/`PopScope`/长按与右键菜单及桌面三栏+移动端 Drawer/BottomSheet 响应式布局；验证：`dart format` 353 文件 0 变更、`flutter analyze` 0 issues、`test/relation_editor/` 41/41 及全量 `flutter test` 351/351 通过）
-   [x] **RS-P4（RS-040 ~ RS-045）**：多画布/过滤/自动布局/最短路径对等接入、统一几何 PNG/SVG 导出、100/500/1000 节点压测与回归（已完成：实现多画布生命周期、`EditorFilterState` 与 `filterConfig` 持久互通、自动布局预览/单步撤销与最短路径高亮、统一 `SceneExporter` PNG/SVG 导出、`_RectSpatialGrid` 空间索引与 `updateMovedNodes` 增量拖拽复用及画家几何缓存；验证：`dart format` 357 文件 0 变更、`flutter analyze` 0 issues、`test/relation_editor/` 53/53 及全量 `flutter test` 363/363 通过，`flutter build windows --release` 49.4s 与 `flutter build apk --release` 88.9s 构建通过）
-   [x] **RS-P5（RS-050 ~ RS-054）**：正式入口 `/world/:worldId/graph` 切换、验收通过后清理旧编辑器死代码并同步项目文档（已完成：切换 [lib/app.dart](lib/app.dart) `/world/:worldId/graph` 为唯一正式关系工作台（`/graph-v2` 重定向），迁移 `RelationStyleHelper`、`RelationPathFinder`/`GraphAutoLayoutEngine`、`RelationPathDialog` 与 `relation_constants.dart` 至 `lib/features/relation_editor/`，删除 `lib/features/relation/`、`legacy_graph_readonly_page.dart`、`/graph-legacy` 与 9 份旧版 UI 废弃测试，保留实盘 SQLite 往返测试 [phase5_cutover_compat_test.dart](test/relation_editor/phase5_cutover_compat_test.dart) 与 `DAO`/`ViewportCulling`/`Style`/`AutoLayout` 测试；验证：`dart format` 321 文件 0 变更、`flutter analyze` 0 issues、`test/relation_editor/` 55/55 及全量 `flutter test` 315/315 通过，`flutter build windows --release` 39.8s 与 `flutter build apk --release` 61.5s 构建通过）
-   [x] **REL-FAMILY-SPLIT：人物关系图与家族谱系图双工作台分离（Schema v17）**：`GraphCanvases.canvasType` 升级至 Schema v17 并实现 v16→v17 安全加列迁移，新增 `/world/:worldId/family-tree` 独立入口与主壳/命令面板/顶栏互跳，关系图屏蔽亲子连线而谱系图专注父母/配偶（双线婚姻连线）/子女；落地 `FamilyPedigreeLayoutEngine`（首次进图自动分层与“一键代际整理”）、防穿卡多走廊干支线、检查器对称居中与“添加父母/添加配偶/添加子女”快捷操作及 `.ocpkg` 导入导出兼容；验证：`dart format` 323 文件 0 变更、`flutter analyze` 0 issues、`test/relation_editor/` 64/64 及全量 `flutter test` 325/325 通过，`flutter build windows --release`（38.5s）刷新至 `dist/windows/`（未重编 Android APK）
-   [x] **AUDIT-REMEDIATION（2026-12-11 全栈质量、安全与架构整改闭环）**：基于 [`docs/OC_Manager_全栈质量与安全审计报告.md`](docs/OC_Manager_%E5%85%A8%E6%A0%88%E8%B4%A8%E9%87%8F%E4%B8%8E%E5%AE%89%E5%85%A8%E5%AE%A1%E8%AE%A1%E6%8A%A5%E5%91%8A.md) 完成全部 3 批整改：
    -   **安全与数据保真**：全链路写 Provider / `.ocpkg` / 回收站 / 草稿箱 / 看板接入 `WorldLockGuard`；`ImageStorageService` 严格收口沙盒并拦截外部绝对/UNC 路径与同毫秒碰撞；`.ocpkg` 与备份改为流式防 Zip 炸弹/符号链接校验；`ProjectBackupService` 实现真只读 SQLite 预览、SHA-256 与版本校验、WAL-checkpoint + Staging 原子双回滚及 `databaseProvider` 重建；修复回收站 `canvasType`/`canvasId`、`TrashDao` 多画布键、`GroupDao` 外键清理、HTML `ch.status` XSS、MD ZIP `.`/`..` 段名与 YAML/SVG 转义；
    -   **交互与 Android 窄屏体验**：修复 Drawer 三连 `Navigator.pop`、置顶草稿重复、`CharacterFieldRow` 漏 `await`、`WorldCard.onDelete` 误接、看板保组与触屏移组菜单、10+ 页面/弹窗 `360px` 窄屏零溢出、`SettingsPage` `2.2.0` 版本对齐、暗色 `onSecondary` WCAG AA 对比度、移除死文件 `app_constants.dart` 并加固 `.gitignore`；
    -   **Relation Studio 架构拆解与性能**：拆解 6 个 1,600~3,100 行巨型文件为内聚子模块；修复 `renameCanvas` 保留 `canvasType`、`watchExternalChanges` 按 `worldId` 过滤、反转端点不静默覆写、原子复合撤销（含 `aliasPositions`）、`PainterTextCache` O(1) LRU 与 `dispose`、`SelectiveRenderBuilder` 消除 60fps 面板重建与 `PedigreeAnalysisCache` 缓存；
    -   **验证**：`dart format --output=none --set-exit-if-changed lib test`（359 文件 0 变更）、`flutter analyze` 0 issues、全量 `flutter test --reporter compact` **404 / 404 全部通过**。
-   [x] **AUDIT-REMEDIATION-2（2026-12-24 Helium 全量审查 Batch A–D 整改闭环 · Schema 保持 v17）**：
    -   **Batch A–D 全链路交付**：修复世界观专属模板外键回收崩溃与 30 天回收站启动自动清理、备份恢复 `TrashActions` DB 重建与流式/回滚加固、Android `allowBackup="false"`、命令面板执行时序与知识网络死循环/重绘、4 处下拉框断言崩溃；补齐全链路锁守卫/跨世界归属/`LoreRelations` 去重/`.ocpkg` 去重与 `filterConfig` 重映射/剧本世界隔离/版本历史原子恢复/一致性与分析公式；修复 Relation Studio 切换画布外部同步断链、`saveViewport` 自重载、单步拖拽撤销、交叉联姻拓扑与 11 处弹窗控制器销毁；补齐 WCAG AA 对比度、大字号/360px 适配、原生资源释放、v6/v12→v17 迁移测试、Windows 元数据与 CI 门禁（Android 正式包名与 Release 签名按用户确认延期至发版前处理）。
    -   **验证**：`dart format --output=none --set-exit-if-changed lib test tool`（368 文件 0 变更）、`flutter analyze` 0 issues、全量 `flutter test --reporter compact` **495 / 495 全部通过**。

-   [x] **DEP-UPGRADE（工具链与依赖全量升级）**：详见 [`docs/工具链与依赖全量升级实施计划.md`](docs/工具链与依赖全量升级实施计划.md)。Stage 0~6 已全部完成（Flutter 3.50.4 基线、Gradle 9.5.0/AGP 9.3.1/Kotlin 2.4.20、`material_ui` + `go_router` 18、`file_picker` 13 并修复 Android 导出、小版本依赖与 ZIP 完整性校验、Riverpod 3.5、CI actions 升级与 Inno Setup 7 打包）。

## Completed（2026-12-06 巡检加固已全部闭环）

-   [x] REL-001：清理源码仓库中的 `.apk` / `.exe` 二进制产物并规范 Release 发布（已完成，`.git` pack 从 `71.85 MiB` 降至 `1.10 MiB`）
-   [x] DATA-001：补全世界观回收站的百科层级与关联快照（已完成）
-   [x] DATA-002：升级 `.ocpkg` 分享包与设定集导出覆盖 Schema v10–v15 实体（已完成）
-   [x] DOC-003：全仓库版本号对齐、`project-docs` 同步与文档去重（已完成）
-   [x] PERF-002：数据库二级索引、唯一约束与 Schema v16 迁移（已完成）
-   [x] SEARCH-001：深度搜索可扩展性与边界加固（已完成）
-   [x] QA-003：强化 CI 质量门禁与跨平台构建验证（已完成）
-   [x] DEP-001：EOL 依赖迁移评估与世界观锁定能力闭环（已完成）
-   [x] UX-005：大数据量性能压测与优化（已完成）
-   [x] UX-007：无障碍与可读性改造（已完成）
-   [x] DOC-001：同步项目文档状态（基础对齐已完成，剩余漂移与去重并入 DOC-003）
-   [x] QA-001：确认质量门禁与构建流程（基础门禁已建立，CI 扩展并入 QA-003）
-   [x] UX-001：全局命令面板（已完成，Ctrl+K 深度全库检索与跨端触控支持）
-   [x] GRAPH-001：关系图多画布（已完成，Schema v12 多画布隔离与全生命周期管理）
-   [x] GRAPH-002：关系图撤销/重做（已完成，命令模式历史栈、全动作覆盖、快捷键与双端交互）

## Following：创作辅助
-   [x] CONSIST-001：规则引擎（已完成）
-   [x] CONSIST-002：时间与年龄检查（已完成）
-   [x] CONSIST-003：关系与引用检查（已完成）
-   [x] CONSIST-004：设定完整度检查（已完成）
-   [x] CONSIST-005：检查结果工作台（已完成）
-   [x] CONSIST-006：可配置规则（规则开关与严重级别配置持久化，已完成）

## Next Major：世界观百科
-   [x] LORE-001：通用条目模型评审（已完成，Schema v13）
-   [x] LORE-002：地点管理（已完成）
-   [x] LORE-003：组织与势力管理（已完成，Schema v14）
-   [x] LORE-004：物品与装备（已完成）
-   [x] LORE-005：种族与生物设定（已完成）
-   [x] LORE-006：能力与规则体系（已完成）
-   [x] LORE-007：知识网络视图（已完成）

## Later：长期创作
-   [x] HISTORY-001：版本快照（已完成）
-   [x] HISTORY-002：版本对比（已完成）
-   [x] HISTORY-003：安全恢复（已完成）
-   [x] HISTORY-004：其他实体历史（已完成，词条与事件版本控制）
-   [x] STORY-001：作品与故事线（已完成，Schema v15）
-   [x] STORY-002：章节与场景（已完成）
-   [x] STORY-003：人物出场记录（已完成）
-   [x] STORY-004：故事线时间检查（已完成）
-   [x] STORY-005 / EXPORT-002：创作成品化与剧本分镜大纲导出（已完成）

## Research only：先调研，不承诺开发

-   [ ] SYNC-001：跨设备同步
-   [ ] SEC-001：本地加密
-   [ ] AI-001：只读 AI 问答
-   [ ] ECOSYS-001：扩展接口

------------------------------------------------------------------------

# 10. Definition of Done

任务只有同时满足以下条件才可标记 `[x]`：

1.  确认需求边界，没有重复实现。
2.  代码遵循现有架构和产品原则。
3.  涉及数据库时，有迁移、旧数据兼容和失败处理。
4.  涉及关联数据时，验证世界观隔离、删除、恢复、导入导出。
5.  核心逻辑有自动化测试。
6.  `flutter analyze` 通过。
7.  相关测试通过；必要时运行全量测试。
8.  Windows / Android 的相关行为经过检查。
9.  README、进度文档和必要开发说明已更新。
10. TODO 状态、实现位置和验证结果已同步。

新增任务模板：

``` markdown
- [ ] **TASK-ID：任务名称**
  - 目的：
  - 当前状态：
  - 依赖：
  - 实施范围：
  - 不包含：
  - 验收标准：
  - 测试：
```

**重要约束：** 不要一次性启动多个大型功能；不为完成 TODO
牺牲稳定性；不静默修改用户数据；远期设想不是当前版本的硬性需求。同步、加密、AI
写入和通用实体模型必须先做设计评审。
