# UI 重构收尾计划（UI-001）

> 2026-12-30 根据 `feat/ui-001-prep`（`a245d51`）实际盘点写成。设计规范、行为规则与新旧入口对照表仍以 `docs/UI重构实施计划.md` 为准（在本地分支 `feat/ui-handoff`，可用 `git show feat/ui-handoff:docs/UI重构实施计划.md` 查看）。与代码冲突时，以代码和测试为准。

## 1. 现在到哪了

已完成：外壳与导航、首页、人物列表、人物页、关系、百科、时间线、故事、世界观工具、全局页面，以及验收修复（资料丢失、恢复备份、搜索跳转、旧地址）、草稿虚线框与隐藏、回收站天数。

基线（R4 完成后）：`flutter analyze` 0 问题；`flutter test` 747 通过、116 跳过（跳过的是截图测试）；`flutter test --update-goldens test/ui_shots test/revision_dialogs_test.dart` 192 通过。

已知偶发失败：`backup_restore_ui_test.dart` 只等恢复 10 秒真实时间，机器很忙时可能超时（2026-12-31 全套与单独运行各见过一次；其余多次运行都通过）。

R1～R4 已于 2026-12-31 完成。R5 只剩维护者真机试用，其余已完成：

| 步骤 | 内容 | 为什么 |
| --- | --- | --- |
| R1（已完成） | 关系图、家谱、网络图可缩放和拖动 | 人物一多就没法看，是功能缺口 |
| R2（已完成） | 换掉仍会出现的旧弹窗和旧搜索页 | 用户还能碰到旧样式和旧用词 |
| R3（已完成） | 迁移旧测试，删除 42 个旧文件 | 约 1.15 万行无用代码，旧测试在保护已不用的界面 |
| R4（已完成） | 全部入口、键盘、大字、深浅色走查 | 确认没有丢功能 |
| R5 | 文档、CI、真机、合并 | 收尾 |

## 2. 不能碰的

- 数据库结构、备份格式、`.ocpkg` 格式、版本号；不加新依赖。
- `lib/features/relation_editor/` 内部，`knowledge_network_layout_engine.dart` 的布局计算。
- 不提前放出 3.1 头像生成器入口（原型 `later-01`）。
- 不跳过测试、不放宽断言。退役组件的测试按第 7 节第 1 项处理。
- 不启动 Windows 编译产物：它会读写真实数据，并清理回收站里过期的内容。只编译可以。
- 每次跑完 `flutter` 命令，还原 `windows/flutter/generated_plugin_registrant.cc` 与 `generated_plugins.cmake` 的换行改动。
- 提交、推送、开 PR 由维护者开口。

## 3. 分步实施

每一步单独提交，步与步之间应用都要能正常使用。

### R1：三张图可以缩放和拖动（已完成，2026-12-31）

> 实现：共用组件 `lib/features/world/widgets/graph_viewport.dart`。人少（关系图 10 人、网络图 14 个节点以内）仍排进画面；再多则按画面形状扩大画布，手动排过的位置保持原比例；家谱一代人太多时分成几行。缩放按钮只在图放不下或用户动过画面时出现。键盘：`+` `-` 缩放，方向键平移，`0` 看全部。打开人物或词条时，标签页留在后面，返回后缩放、筛选与滚动位置不变。
>
> 300 人 600 条关系：测试环境（调试模式，只算布局与绘制指令，不含显卡绘制）打开约 0.3 秒，拖动每帧约 1～3 毫秒，因此没有做“只画可见部分”。真机帧率未测，留到 R5。
>
> 测试：`test/graph_viewport_test.dart`；截图：`test/ui_shots/dense_graph_test.dart`。

**现状**（2026-12-30 用 60 个人物实测，窗口 1100×800）：

- 只读关系图：没有保存过位置时，所有人物排在一个固定大小的椭圆上，头像互相重叠，名字看不清。
- 网络图：头像基本分得开，但关系文字和名字互相遮挡。
- 两处都没有缩放和拖动。旧网络图可以缩放、复位和搜索节点，新界面没有，属于丢了功能。

**主要文件**：`lib/features/world/world_relation_tab_view.dart`（`_ReadOnlyGraphSurface`）、`lib/features/world/lore_encyclopedia_page.dart`（网络图）。建议抽出一个共用组件，例如 `lib/features/world/widgets/graph_viewport.dart`，两处共用。

**做什么**

1. 内容画在随人数变大的画布上，不再压进固定大小的框。有保存位置时按原来的比例摆放；没有时，圆的大小随人数增加，保证相邻头像不重叠。
2. 打开时自动缩放到能看见全部。人少时（10 人以内）观感须与原型 `e1-01`（关系）、`e1-02`（家谱）、`e1-06`（网络图）一致。
3. 操作：鼠标滚轮以指针为中心缩放，拖动空白处平移；手机双指缩放、单指平移。右下角放“放大”“缩小”“看全部”三个按钮，都能用键盘操作，点击区不小于 44。
4. 手机上图片区和页面滚动会抢手势：图片区占满剩余高度，外层不再滚动。
5. 缩得很小时，先隐藏关系文字，再隐藏名字；放大后恢复。阈值写成常量。
6. 网络图加“找一个”：输入名字，选中后移到画面中央并高亮。
7. 切换标签页再回来，缩放和位置不变；换画布、换排布方式时重新“看全部”。
8. 隐藏草稿、“只看它周围”、点人物打开详情，照旧可用。

**验收**

- 新测试：60 人时任意两个头像不重叠；“看全部”后所有头像都在画面内；滚轮、按钮、键盘缩放有效；找到节点后它在画面中央；手机宽度下能平移且不溢出。
- 用 300 人、600 条关系测一次帧耗时，把数字写进汇报。明显卡顿时，只画看得见的部分。
- 截图新增 60 人的关系图和网络图：电脑、手机、浅色、深色。

### R2：换掉还会出现的旧界面（已完成，2026-12-31）

> 三个恢复方法都核对过：恢复前确实会先存一版。应用自动存的记录在库里仍是旧标题，界面上显示为“恢复前自动记下”“自动记下”。“记下这一版”里写的备注以前只存不显示，现在会显示在修改记录里。
>
> `/search` 会回到首页并打开统一搜索。在世界观里搜索时可勾选“只搜这个世界观”；来自其他世界观的结果会标出世界观名。`search_page.dart`、`tag_selector.dart` 已删除，`parseTagColor` 合并到 `lib/core/util/tag_color.dart`。
>
> 顺带修了一个全局问题：`UiFocusRing` 只在有焦点时才包一层，导致输入框获得焦点的瞬间被重建，键盘连接断开，要再点一次才能打字。现在始终是同一层结构，测试在 `test/ui_focus_ring_test.dart`。
>
> 测试替换：`SearchPage` 的 1 条 → 统一搜索 2 条（`search_page_test.dart`）；`RecentQuickSwitchButton` 的检查 → 从首页“继续创作”打开世界观。新弹窗的测试与截图在 `test/revision_dialogs_test.dart`。

| 位置 | 怎么出现 | 改成 |
| --- | --- | --- |
| `revision_create_snapshot_dialog.dart` | 修改记录 →“记下现在这一版” | `UiDialog`，照原型的“记下这一版” |
| `revision_restore_dialogs.dart` 的词条恢复 | 词条修改记录 →“恢复到这一版” | 照同一文件里已改好的人物恢复弹窗；去掉 “(Content)” 等英文 |
| `revision_restore_dialogs.dart` 的事件恢复 | 事件修改记录 →“恢复到这一版” | 小确认窗，写明会先保存现在的内容（现有文字这样写，须先核对 `restoreEvent` 确实如此） |
| 同一文件的 `SnackBar` | 恢复成功或失败时 | `showUiToast` |
| `/search`（`search_page.dart`） | 只剩旧地址能打开 | 打开首页并弹出统一搜索 |
| `/world/...` 旧地址 | 已指向新位置 | 不动 |

另外两处小清理：

- `tag_selector.dart` 只有 `parseTagColor` 还在用。把它移到 `lib/core/util/`，其余删除。
- `workspace_recent_section.dart` 的 `RecentQuickSwitchButton` 只有 `test/recent_items_test.dart` 在用，应用里没有入口。把那条测试改为从首页“继续创作”打开，再删除这个按钮。

**注意**

- 弹窗只换外观，勾选项、默认值和恢复逻辑不变。恢复前自动保存一版的行为要有测试。
- 旧搜索页能按世界观和状态筛选；统一搜索输入文字后总是搜全部世界观，没有这两个筛选。按第 7 节第 3 项处理。
- 四个页面（故事、时间线、百科、人物列表）单独打开时传了空的 `onSearch`，目前都不显示搜索按钮。改成不传时自动隐藏，免得以后露出点了没反应的按钮。

**验收**：新弹窗各有“取消不生效、确认生效、锁定时不能改、360 宽和 1.3 倍字不溢出”的测试；补截图，与 `d-13`（修改记录）、`d-14`（恢复哪些内容）对照。

### R3：迁移旧测试，删除旧文件（已完成，2026-12-31）

> 结果：41 个旧文件已删除，`event_revision_diff.dart` 改为由修改记录弹窗调用；从 `lib/main.dart` 走不到的文件为 0。没人再用的 `WikiLinkParser.buildWikiSpans` 一并删除。
>
> 新旧测试对应（未写明的，仍在原测试文件里，只是改成检查新界面）：
>
> - `command_palette_test`（5 条，文件已删）与 `batch_a_cmd_knet_test` 前 2 条 → `search_page_test`：空搜索给出最近人物与操作；同名结果排最前且不被截掉；`%` 当普通字、无结果提示；方向键与 `Esc`；执行操作。
> - `knowledge_network_test` 旧画法 3 条 → 名字与关系文字只在看得清时显示；文字缩小或离开后释放；连线端点与虚线。旧页面 1 条 → 百科里的网络图。旧画法的“文字缓存上限”和“箭头”在新图里没有对应物，前者改查文字是否释放，后者改查连线。
> - `batch_a_cmd_knet_test` 其余 3 条 → 没有可显示的内容时能恢复；重新排布后连线跟着走；“全部显示”恢复全部筛选。
> - `wiki_link_test`、`lore_entity_test` 的 `buildWikiSpans` → `CharacterWikiRichText`。
>
> 对照时修好：改过名或自己写地名的场景，再保存时会丢掉与百科地点的关联；以文字存的出场人物编号保存时会丢；搜索结果超过 30 条时同名词条可能被挤掉；事件的修改记录不显示类型、重要程度和人物的变化。“在哪里”旁边补了“从百科里选”。
>
> 网络图耗时（`tool/perf_benchmark.dart`，测试环境，不含显卡绘制）：300 个节点 750 条连线，打开约 92 毫秒，放大到原始大小约 232 毫秒（一次性），拖动每帧约 13 毫秒；1000 个节点拖动每帧约 59 毫秒，会卡。

开始时有 42 个文件从 `lib/main.dart` 走不到，共 11480 行。分四批，每批先迁测试，再删文件，跑全套测试。

**批次 a：直接相关的测试很少**

| 删除 | 要先改的测试 | 改成检查 |
| --- | --- | --- |
| `core/design/components/`：`oc_card`、`world_card`、`empty_state`、`confirmation_dialog` | `accessibility_test`（3 条） | `WorldPortraitCard`、首页世界观卡片、`UiEmptyState`：读屏文字、Tab + Enter、1.8～2 倍字不溢出 |
| `world_list_page` | `world_list_page_test`（前 3 条）、`sample_world_service_test`（1 条） | 首页：空状态、锁定标记、删除前确认、示例世界观入口 |
| `donut_chart`、`analytics_metrics_row` | `world_analytics_test`（1 条）、`ui_fixes_and_responsive_test`（1 条） | `WorldAnalyticsDialog`：数值正确、360 宽不溢出 |

**批次 b：人物**

| 删除 | 要先改的测试 | 改成检查 |
| --- | --- | --- |
| `character_dialog` | `touch_and_error_feedback_test`（UI-H5） | 人物编辑页保留并列出全部状态 |
| `character_relation_section` | `batch_a_dropdown_safety_test`（1 条） | `showCharacterRelationDialog` 能打开“亲子”和自定义类型 |
| `character_description_section`、`character_backlinks_panel`、`character_insert_link_dialog` | `wiki_link_test`（1 条） | 人物页的小传链接和“提到这个人物的地方” |
| `character_story_appearance_section` | `story_character_appearances_test`（2 条） | 人物页的出场记录，含没有记录时 |
| `character_timeline_section`、`character_timeline_event_card`、`timeline_event_edit_dialog` | `timeline_test`（2 条） | 人物页的“经历” |
| `character_field_rows` | `ui_fixes_and_responsive_test`（1 条） | 编辑页保存失败时留在原页、文字不丢、有提示 |

**批次 c：百科、故事、搜索**

| 删除 | 要先改的测试 | 改成检查 |
| --- | --- | --- |
| `lore_entity_detail_dialog`、`lore_entity_dialog`、`lore_details/`（7 个文件）、`lore_cover_image_picker`、`lore_custom_fields_section` | `lore_faction_relation`、`lore_hierarchy_relation`、`lore_item_equipment` 各 1 条，`lore_race_and_ability` 2 条，`ui_fixes_and_responsive_test`（1 条） | `LoreEntryPage`：资料、上下级、相关的人、和其他词条的关系 |
| `story_scene_dialog` | `story_workbench_test`（1 条）、`batch_a_dropdown_safety_test`（1 条） | 故事页的场景编辑：新建、视角、出场人物；视角人物或地点已删除时不崩溃 |
| `command_palette/`（6 个文件） | `command_palette_test`（5 条）、`batch_a_cmd_knet_test`（2 条） | 统一搜索：结果排序、`%` 和 `_` 当普通字、方向键与 `Esc`、执行操作 |

**批次 d：网络图（R1 完成后再做）**

| 删除 | 要先改的测试 | 改成检查 |
| --- | --- | --- |
| `knowledge_network_page`、`_painter`、`_toolbar`、`_filter_dialog`、`_node_widget`、`knowledge_node_inspector` | `knowledge_network_test`（4 条与旧画法、旧页面有关）、`batch_a_cmd_knet_test`（3 条）、`ui_fixes_and_responsive_test`（1 条）、`tool/perf_benchmark.dart` | 新网络图：没有结果时不报错、筛选重置、窄屏不溢出、300 节点耗时 |

`knowledge_network_layout_engine.dart` 和 `knowledge_network_models.dart` 仍在使用，它们的测试原样保留。

`core/history/diff/event_revision_diff.dart` 单独处理：它有测试但界面没用到：`revision_history_dialog.dart` 约 627 行自己逐项比较了一遍。改为调用这个引擎，消掉重复，文件与测试都保留。

**验收**

- 重新计算从 `lib/main.dart` 能走到的文件，走不到的应为 0，或逐个写明保留原因。
- 测试总数不少于 701。每条被替换的旧测试，都要在汇报里写出对应的新测试。
- `docs/OC_Manager_性能基准测试报告.md` 等文档里的旧文件名，标明已移除。

### R4：全面走查（已完成，2026-12-31）

> 结果、修复与待维护者决定的事项见 `docs/UI重构R4走查结果.md`。

1. 按实施计划第 7 节“旧入口去了哪里”逐行点到，写出结果。
2. 核对旧界面里有、但还没确认新界面也有的能力：
   - 旧场景弹窗的气氛快捷选项；
   - 旧百科弹窗里各分类的预设资料；
   - 旧网络图按“连线类型”逐项筛选（已确认有：“显示哪些”里的“连线”）；
   - 旧命令面板能按名字搜到世界观并打开（已补，2026-12-31，维护者同意）：在“全部”里排在最前，勾选“只搜这个世界观”时不出现；
   - 旧命令面板认拼音和英文关键词，统一搜索不认；
   - 旧场景弹窗选了视角人物会自动算作出场，新页面不会；视角人物已不存在时，旧弹窗有提示，新页面直接显示“不指定”；
   - 旧网络图的连线有箭头，新网络图没有。

   缺的列出来给维护者决定，不要自行删减。
3. 只用键盘走一遍：新建世界观 → 新建人物 → 加关系 → 写词条 → 写场景 → 搜索 → 导出备份窗口。
4. 截图对照：电脑、手机、浅色、深色、1.3 倍字。另抽查 360 宽。
5. 搜一遍旧用词：“泳道”“大盘”“全景”“图谱”“一致性”“快照”“回滚”“实体”“沙盒”。关系图编辑器内部除外。
6. 小传里的链接：名字大小写不同就点不开，但“谁提到 TA”认得；指向不存在内容的链接，看起来和正常链接一样。
7. 人物卡片的读屏文字没有报“已置顶”。
8. 内容很多时：1000 个人物的列表、300 条事件的时间线、100 个场景的故事，打开和滚动不卡。

走查发现的问题当场修；大的另列，不夹带。

### R5：文档、CI、真机、合并（只剩真机试用）

> 2026-12-31：PR #18 已合入 `main`，合并后的测试与双端编译通过；开发文档已更新。维护者先合并、后试用，试用发现的问题另开分支修。

1. 更新 `TODO.md`、`STATUS.md`、`PROGRESS.md`、`docs/开发指南.md`、`CLAUDE.md` 的目录说明。README 和功能说明的截图属于 DOCS-001 阶段 C，不在这里做。
2. 维护者同意后推送并开 PR，由 CI 跑全套测试和双端编译。
3. 真机试用（维护者做，先备份）：
   - 手机触控、长按菜单、双指缩放、返回手势、键盘弹出时不挡输入框；
   - 选图片、导出备份、恢复备份、换回恢复之前的内容；
   - 系统大字号、深色模式。
4. 问题修完后合并，再进入 3.0.0 的发版准备。

## 4. 每一步的检查

```powershell
dart format --output=none --set-exit-if-changed lib test tool
```

```powershell
flutter analyze
```

```powershell
flutter test
```

```powershell
flutter test --update-goldens test/ui_shots
```

截图输出在 `build/ui_shots/`，不入库；对照图在 `feat/ui-handoff` 分支的 `prototype/shots/`。

## 5. 汇报格式

```text
步骤：R1
改了什么：……
和原型不同的地方：……
旧测试改动：旧测试 → 新测试，原因
检查结果：format / analyze / test 的实际输出摘要
没有检查的：……
需要维护者决定的：……
```

没有做过的检查写“没有检查”，不要写成通过。

## 6. 什么算做完

- 用户能走到的界面里，除关系图编辑器内部外，没有旧样式弹窗和旧用词。
- 60 人以上的关系图、家谱和网络图看得清，能缩放和拖动。
- 走不到的旧文件为 0，或有书面理由。
- 入口对照表逐行点到，R4 的核对项都有结论。
- CI 通过，维护者真机试用通过，PR 合并。

## 7. 需要维护者决定

下面都写了默认做法。没有另外说明，就按默认做。

1. **退役组件的测试**：实施计划规定不许删除旧测试，但有些测试只检查已经不用的组件。默认：每条都换成检查新界面同一行为的测试，总数不减少，并列出对应关系；找不到对应行为的，先停下来问。
2. **关系图编辑器内部**：它仍是 2.0 的样子，也没有草稿虚线框。默认：3.0.0 不改，发版后另立一项。
3. **搜索里按世界观、状态筛选**：默认在统一搜索里加一个“只搜这个世界观”的筛选（只在世界观里打开搜索时出现）；按状态筛选已有人物页的“只看一部分”，搜索里不再放。
