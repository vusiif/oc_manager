# UI 重构 R4 全面走查结果

> 走查分支：`try/ui-r4`（基线 `48c6f98`），对照 `feat/ui-handoff:docs/UI重构实施计划.md` 与 `feat/ui-handoff:prototype/ui-3.0.html`、`prototype/shots/`。

## 1. 旧入口去向核对（实施计划第 7 节）

全部 27 行均已核对可用：

| 原来 | 现在 | 结果 | 核实依据 |
| --- | --- | --- | --- |
| 左侧世界观与分组树 | 首页世界观卡片；人物页顶部分组筛选 | 通过 | `lib/features/shell/workspace_hub_view.dart:117`、`lib/features/world/world_detail_page.dart:382`；`test/ui_shots/home_b_test.dart`、`test/ui_shots/people_c_test.dart` |
| 分组新建、改名、删除、排序 | 人物页顶部“管理分组” | 通过 | `lib/features/world/world_detail_page.dart:317`、`lib/features/sidebar/group_dialog.dart:154`；`test/ui_shots/people_c_test.dart` |
| 把人物拖到别的分组 | 人物“更多”→“所在分组…”；看板“按分组”里仍可拖动 | 通过 | `lib/features/world/world_people_state.dart:334`、`lib/features/world/views/world_kanban_view.dart:529`；`test/kanban_and_table_test.dart` |
| 关系图谱 | “关系” | 通过 | `lib/features/main_shell.dart:1172`、`lib/features/world/world_relation_tab_view.dart:31`；`test/graph_viewport_test.dart`、`test/ui_shots/rel_lore_e1_test.dart` |
| 家族谱系图 | “关系”→“家谱” | 通过 | `lib/features/world/world_relation_tab_view.dart:293`、`lib/app.dart:96`；`test/shell_navigation_test.dart`、`test/ui_shots/rel_lore_e1_test.dart` |
| 画布新建、改名、复制、删除 | “关系”里的画布菜单 | 通过 | `lib/features/world/world_relation_tab_view.dart:192-235`；`test/ui_shots/rel_lore_e1_test.dart` |
| 关系路径分析 | “关系”的“更多”→“找两个人之间的关系” | 通过 | `lib/features/world/world_relation_tab_view.dart:239,270`；`test/ui_shots/rel_lore_e1_test.dart` |
| 世界百科 | “百科” | 通过 | `lib/features/main_shell.dart:1184`、`lib/features/world/lore_encyclopedia_page.dart:396`；`test/ui_shots/rel_lore_e1_test.dart` |
| 知识网络、节点筛选、排布方式 | “百科”→“看网络图”→“显示哪些”、排布菜单 | 通过 | `lib/features/world/lore_encyclopedia_page.dart:160,175,451,671`；`test/knowledge_network_test.dart`、`test/graph_viewport_test.dart` |
| 世界编年史 | “时间线” | 通过 | `lib/features/main_shell.dart:1194`、`lib/features/world/chronicle_page.dart:19`；`test/timeline_test.dart`、`test/ui_shots/timeline_story_e2_test.dart` |
| 故事创作与场景分镜 | “故事” | 通过 | `lib/features/main_shell.dart:1202`、`lib/features/story/story_workbench_page.dart:29`；`test/story_workbench_test.dart`、`test/ui_shots/timeline_story_e2_test.dart` |
| 卡片、泳道看板、多维表格 | 人物页“显示” | 通过 | `lib/features/world/world_detail_page.dart:145-177`；`test/ui_shots/people_c_test.dart`、`test/kanban_and_table_test.dart` |
| 筛选、排序 | 人物页“显示”→“只看一部分…”“怎么排” | 通过 | `lib/features/world/world_detail_page.dart:153-167,180`；`test/ui_shots/people_c_test.dart` |
| 全景数据大盘 | 世界观“更多”→“统计” | 通过 | `lib/features/main_shell.dart:610`；`test/world_analytics_test.dart`、`test/ui_shots/world_tools_e3_test.dart` |
| 设定一致性检查器、规则设置 | 世界观“更多”→“检查设定矛盾”；底部“检查哪些内容” | 通过 | `lib/features/main_shell.dart:619`、`lib/features/world/consistency_checker_dialog.dart:226`；`test/consistency_completeness_test.dart`、`test/ui_shots/world_tools_e3_test.dart` |
| 锁定、解锁 | 世界观“更多”；锁定后顶部提示条也能解除 | 通过 | `lib/features/main_shell.dart:657,999`；`test/ui_shots/shell_a_test.dart`、`test/world_lock_guard_test.dart` |
| 设定集、分享包导出 | 世界观“更多”→“导出设定集”“分享这个世界观” | 通过 | `lib/features/main_shell.dart:628-641`；`test/ui_shots/world_tools_e3_test.dart` |
| 分享包导入 | 首页“更多”和世界观“更多”→“导入分享包” | 通过 | `lib/features/main_shell.dart:584,642`；`test/ui_shots/world_tools_e3_test.dart` |
| 世界观改名、删除 | 世界观“更多”→“世界观资料”“删除世界观” | 通过 | `lib/features/main_shell.dart:647-668`；`test/world_list_page_test.dart`、`test/ui_shots/shell_a_test.dart` |
| 版本历史（人物、词条、事件） | 各自“更多”或详情里的“修改记录” | 通过 | `lib/features/character/character_detail_page.dart:495`、`lib/features/world/lore_entry_page.dart:445`、`lib/features/world/chronicle_event_edit_dialog.dart:133`；`test/revision_dialogs_test.dart` |
| 长图海报 | 人物“更多”→“生成长图” | 通过 | `lib/features/character/character_detail_page.dart:484`；`test/character_poster_test.dart`、`test/ui_shots/person_d2_test.dart` |
| 收藏、置顶 | 人物“更多”（卡片及人物详情页） | 通过 | `lib/features/world/world_people_state.dart:319-332`、`lib/features/character/character_detail_page.dart:506-517`；`test/ui_shots/people_c_test.dart` |
| 标签、模板、草稿箱、回收站 | 首页“更多” | 通过 | `lib/features/main_shell.dart:567-579`、`lib/app.dart:145-160`；`test/ui_shots/global_pages_e4_test.dart` |
| 设置、快捷键 | 首页“更多”；手机（`< 760`）不显示快捷键 | 通过 | `lib/features/main_shell.dart:588-598`、`lib/features/settings/settings_page.dart:152`；`test/shortcuts_help_test.dart`、`test/ui_shots/shell_a_test.dart` |
| 备份、恢复 | 首页“更多”→“备份与恢复”；设置→“备份与恢复” | 通过 | `lib/features/main_shell.dart:580`、`lib/features/settings/settings_page.dart:123`；`test/r4_keyboard_flow_test.dart`、`test/backup_restore_ui_test.dart` |
| 命令面板、全局搜索 | 右上角搜索图标 / `Ctrl+K` / `Ctrl+F` / `/search` | 通过 | `lib/features/main_shell.dart:989`、`lib/app.dart:306`、`lib/app.dart:137`；`test/search_page_test.dart`、`test/shell_navigation_test.dart` |
| 检查更新 | 设置→更新 | 通过 | `lib/features/settings/settings_page.dart:146`、`lib/features/update/update_settings_section.dart`；`test/update_ui_test.dart` |

## 2. 旧界面能力对照（R4 第 2 项）

逐项对照旧代码（`a2081e8`）与当前新界面：

| 能力 | 新界面现状 | 说明 |
| --- | --- | --- |
| 旧场景弹窗的气氛快捷选项 | **没有** | 旧弹窗 `story_scene_dialog.dart` 有“紧张压抑/史诗壮烈/轻松日常”等快捷选项；新场景编辑（`story_workbench_page.dart:1437`）只有纯文本输入框。 |
| 旧百科弹窗里各分类的预设资料 | 走查时记为没有，实际已有每类 2～4 项，**已补全**（见第 6 节） | 旧弹窗 `lore_custom_fields_section.dart` 有“填入组织/装备/种族/能力预设”按钮；新词条页（`lore_entry_page.dart`）仅支持手动添加资料项。 |
| 旧网络图按“连线类型”逐项筛选 | **已有** | `lore_encyclopedia_page.dart:214` 的“显示哪些”弹窗里已有“连线”分组逐项开关。 |
| 旧命令面板按名字搜世界观并打开 | **已有** | `unified_search_dialog.dart:324` 在“全部”里搜出世界观并排在最前，勾选“只搜这个世界观”时隐藏，已由 `test/shell_navigation_test.dart` 验证。 |
| 旧命令面板认拼音和英文关键词 | 走查时没有，**已补**（见第 6 节） | 旧 `command_palette_service.dart` 为操作附带英文与拼音关键词；新统一搜索（`unified_search_dialog.dart:371`）仅按中文名称匹配。 |
| 旧场景弹窗选视角自动算作出场，且视角人物已删除时给提示 | 走查时没有，**已补**（见第 6 节） | 新场景编辑（`story_workbench_page.dart:1389-1435`）选“谁的视角”不会自动勾选出场人物；原视角人物已删除时静默显示“不指定”，没有提示。 |
| 旧网络图的连线有箭头 | **没有** | 旧 `knowledge_network_painter.dart` 为单向边绘制箭头；新网络图复用 `GraphViewport`（`lore_encyclopedia_page.dart:765`），只画直线/虚线，不画箭头。 |

以上 5 项缺失未擅自增删，列入第 6 节交维护者决定。

## 3. 走查发现并已修复的问题

1. **纯键盘主流程与首页 `Ctrl+N`（R4-3）**
   - 发现：首页按 `Ctrl+N` 打开“新建世界观”并保存后停留在首页，未像点击“新建世界观”按钮那样自动进入新世界观。
   - 修复：`lib/app.dart` 中 `Ctrl+N` 在首页创建成功后自动进入新世界观的“人物”页。
   - 测试：`test/r4_keyboard_flow_test.dart`（仅用键盘事件与焦点输入走完：新建世界观 → 新建人物×2 → 下拉菜单选关系并添加 → 写词条 → 建作品/章节并写场景 → `Ctrl+K` 搜索打开词条 → 返回首页开“更多”进入备份与恢复弹窗）。
2. **用户可见旧用词残留（R4-5）**
   - 发现：全库检索（排除 `lib/features/relation_editor/`）发现 6 处用户可见旧用词（“百科实体”“沙盒”“不存在的实体”“实体分类”“可视化关系图谱”“数据库快照”）。
   - 修复：清理 `completeness_rule.dart`、`media_file_integrity_rule.dart`、`wiki_link_integrity_rule.dart`、`lore_revision_diff.dart`、`sample_world_service.dart`、`project_backup_service.dart` 的文案；复查 `lib/`（除 `relation_editor/`）用户可见旧用词为 0。库中旧自动归档标题“回滚前自动归档”“快照 · …”由既有兼容测试校验，界面已由 `revisionDisplayTitle` 显示为“恢复前自动记下”“自动记下”。
   - 测试：`test/r4_wording_test.dart`（同步更新 `test/consistency_relation_reference_test.dart` 中一条旧文案断言 `'检查被链接实体名称拼写'` → `'检查被链接人物或词条名称拼写'`）。
3. **小传链接大小写与失效链接样式（R4-6）**
   - 发现：`CharacterWikiRichText` 仅做区分大小写的精确匹配（与“谁提到 TA”不一致）；指向不存在人物/词条的 `[[名称]]` 仍用蓝色实下划线，与正常链接外观无差别。
   - 修复：`lib/features/character/character_profile_widgets.dart` 改为精确匹配优先（人物与词条均先精确匹配）、未命中时再忽略大小写匹配；不存在目标照原型 `ui-3.0.html:489` 改为正文色虚线下划线（`TextDecorationStyle.dotted`）且不可点击。
   - 测试：`test/wiki_link_test.dart`（新增大小写匹配、精确匹配优先、断链虚线样式用例）。
4. **人物卡片读屏漏报“已置顶”（R4-7）**
   - 发现：`WorldPortraitCard` 的 `Semantics.label` 只包含名字、身份、草稿/归档，置顶时未播报“已置顶”。
   - 修复：`lib/features/world/world_people_state.dart` 在 `character.isPinned` 为真时于 `Semantics.label` 末尾追加“已置顶”。
   - 测试：`test/accessibility_test.dart`（同时断言置顶卡片播报、未置顶卡片不播报）。
5. **时间线 300 事件与故事 100 场景一次性构建卡顿（R4-8）**
   - 发现：`ChroniclePage` 与 `StoryWorkbenchPage` 大纲均使用 `SingleChildScrollView` + `Column`，打开时把 300 条事件 / 100 个场景一次性全部构建。
   - 修复：`lib/features/world/chronicle_page.dart` 改为 `CustomScrollView` + `SliverList.builder` 并逐行自绘竖线；`lib/features/story/story_workbench_page.dart` 大纲改为扁平化的 `ListView.builder`，视觉外观保持与原型一致。同时将 `test/ui_shots/timeline_story_e2_test.dart` 中依赖提前挂载的 `ensureVisible` 改为 `scrollUntilVisible`。
   - 测试：`test/r4_large_content_and_360_test.dart`。

6. **验收时补修（2026-12-31）**
   - 第 5 条把章节卡片和时间线竖线拆成逐行绘制后，Windows 常用的 125%、150%、175% 缩放下行间会露出淡淡的细缝；每行向上多盖 1 像素。测试：`test/row_seams_test.dart`（去掉修复会失败）。
   - 从搜索里选“新建世界观”，建好后也不会进入新世界观；已与首页按钮一致。测试：`test/shell_navigation_test.dart`。
   - `test/project_backup_test.dart` 的 DATA-01 在 Windows 上清空临时文件夹偶尔失败，改为失败后重试；断言未动。

## 4. 截图对照与 360 宽抽查（R4-4）

使用 `flutter test --update-goldens test/ui_shots test/revision_dialogs_test.dart` 生成全部 192 项截图至 `build/ui_shots/`，并与 `feat/ui-handoff:prototype/shots/` 逐类比对：

- **电脑浅色/深色、手机浅色/深色**（抽检 `a-01`、`a-06`、`c-01`、`d-01`、`e1-01`、`e1-05`、`e1-06`、`e1-09`、`e2-01`、`e2-04`、`e4-09`、`e4-12`）：布局、间距、配色、字号、图标与原型一致。
- **有意差异**（前序阶段已定）：草稿人物虚线框（`c-01`）、搜索框内“只搜这个世界观”（`a-06`）、设置页“回收站保留多久”及当前版本号 `2.3.0`（`e4-09`）、无图人物灰色占位人像、`e1-06` 网络图因使用完整 22 节点示例数据自动显示缩放按钮且非人物节点为圆形。
- **观察到的小瑕疵**：`e1-06` 完整 22 节点默认“看全部”缩放下，部分连线短标签与相邻节点名有轻微贴近/遮挡（放大后清晰，如 `dense-network-near.png`）。
- **1.3 倍大字与 360 宽抽查**：查看 `desktop-light-big/` 与 `phone-light-big/` 截图无截断重叠；新增 `test/r4_large_content_and_360_test.dart` 在 `360×740` 下分别以 `1.0x` 与 `1.3x` 字号实跑首页、五标签页、人物详情/编辑、词条详情、设置与备份恢复弹窗，均 0 溢出异常。

## 5. 大量内容性能实测（R4-8）

测试环境：本机调试模式 widget 测试（`1280×800`，内存 SQLite，不含显卡真实绘制；滚动耗时为连续 5 次拖动 + settle 合计）：

| 场景 | 优化前打开 | 优化前滚动×5 | 优化前构建组件数 | 优化后打开 | 优化后滚动×5 | 优化后构建组件数 |
| --- | --- | --- | --- | --- | --- | --- |
| 1000 个人物（卡片列表） | 129 ms | 430 ms | 18 张卡片（已虚拟化） | 88 ms | 182 ms | 18 张卡片 |
| 300 条事件（时间线） | 1061 ms | 283 ms | 300 条全部构建 | 56 ms | 99 ms | 9 条 |
| 100 个场景（故事大纲） | 477 ms | 121 ms | 102 个（含正文区 2 处） | 105 ms | 84 ms | 12 个 |

## 6. 维护者决定与落实情况

已由维护者拍板并落实：

1. **场景编辑页（视角自动勾选出场与失效提示）**：已实现（`lib/features/story/story_workbench_page.dart`）。选“谁的视角”自动勾选“谁出场了”，后续允许取消勾选，打开已有场景与切换视角不改动其余勾选；原视角人物已删或原百科地点已删且未写地名时，数据加载完毕后在对应栏下方提示，改选或填写后消失。测试：`test/r4_decisions_ui_test.dart`。
2. **百科词条分类预设资料**：已实现（`lib/features/world/lore_entry_page.dart`）。组织、物品、种族、能力四类提供“填入常用资料”（沿用旧 `LoreFieldTemplates`，地点按原型给出气候、归属，“其他”不显示）；不覆盖不重复不改顺序，留空不污染阅读页，计入未保存修改。测试：`test/r4_decisions_ui_test.dart`。
3. **统一搜索拼音与英文检索**：已实现（`tool/generate_pinyin_table.py`、`lib/core/util/pinyin_table.dart`、`lib/core/util/pinyin_search.dart`、`lib/core/services/global_search_service.dart`、`lib/features/search/unified_search_dialog.dart`）。全部操作补齐英文与拼音关键词；世界观、人物、词条、事件、作品与场景标题支持离线拼音搜索（U+4E00–U+9FA5、多音字、繁体、`ü` 兼容 `v`/`u`、全拼/首字母/混拼/任意字起），排在字面命中之后。测试：`test/pinyin_search_test.dart`。
4. **表格、看板与草稿箱的键盘焦点**：已实现（`lib/features/world/views/world_table_view.dart`、`lib/features/world/views/world_kanban_view.dart`、`lib/features/trash/drafts_page.dart`）。支持 `Tab` 聚焦、统一 `UiFocusRing` 及 `Enter`/`Space` 打开或弹出状态菜单，保留原有鼠标/触控/拖拽/长按。测试：`test/r4_decisions_ui_test.dart`。

维护者决定**不加**：

- 场景编辑页的“气氛”快捷选项；
- 网络图连线箭头；
- 无效小传链接的鼠标悬停提示。

## 7. 未检查项

- 未启动 Windows 编译产物或 `flutter run`（按约定禁止触碰真实用户数据）。
- 未做 Android 真机/模拟器触控、长按菜单、系统大字、返回手势与真机帧率实测（留待 R5）。
- 未触发 GitHub CI 双端编译，未执行 `git commit` / 推送。
- 未检查 `lib/features/relation_editor/` 内部旧用词与样式（按约定 3.0.0 不改）。
