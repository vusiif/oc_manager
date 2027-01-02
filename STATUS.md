# OC Manager 会话进度与系统状态同步简报 (STATUS.md)

> **[信源提示]** 本文档为不同 AI 会话与人类开发者之间的**跨会话进度与系统状态同步真实信源**。  
> **核心原则**：每次会话完成代码改动或功能推进时，**必须同步在此更新最新进度与验证结果**。

---

## 📌 1. 项目基准状态 (Current Benchmark)

| 维度 | 当前指标 / 状态 | 说明 |
| :--- | :--- | :--- |
| **应用版本** | `v2.3.0+7`（已发布，3.0.0 开发中） | 已统一对齐 `pubspec.yaml`、`installer.iss`、`README.md`、`PROGRESS.md`、`ROADMAP.md` 与 `CLAUDE.md` |
| **底层数据库** | Drift SQLite **Schema v17** | 26 张表、13 个 DAO、31 个高频外键索引、`graph_canvases.canvas_type`（关系/家谱画布隔离）与 `graph_layouts` 画布级唯一约束，覆盖世界观、人物/属性/画廊、关系/双模式多画布、编年史、百科层级与双关系表、版本历史及故事工坊 |
| **测试套件状态** | **841 项通过、0 失败**（另有 127 项截图测试默认跳过） | 2027-01-02 实测；带截图运行 `test/ui_shots`、头像、补头像与资料表测试均通过。3.0 界面重构中，旧界面的测试已改为检查新界面的同一行为 |
| **代码静态分析** | **0 Issues Found** | `dart format --output=none --set-exit-if-changed lib test tool`（412 文件 0 变更）与 `flutter analyze` 零错误、零警告 |
| **系统架构** | Flutter 3.50+ / Dart 3.14+ + Riverpod 3.5 + Drift + sqlite3 3.x | 本地优先（Local-First）、沙盒隔离、无 EOL 依赖 |

---

## 🔄 2. 最近会话变更记录 (Session Changelog)

### [2027-01-02] 关系图连线上的文字能看全（分支 `fix/graph-edge-labels`，Schema 保持 v17）
- **问题**（真机发现）：“关系”页的图上，连线文字只有一行、宽度固定，长一点就变成“…”，放大也看不到。
- **显示**：平时最多两行，断行匀称，不超出画布，并沿连线避开人物和其他文字；放大到 1.3 倍以上显示全文。点一下文字打开详情，可直接编辑（世界观锁定时只能看）。百科的网络图共用同一套显示，但不能点开。代码在 [`graph_viewport.dart`](lib/features/world/widgets/graph_viewport.dart)。
- **填写**：“说明”下面提示 12 个字以内最清楚，写长了只提醒，不限制。人物页的关系说明不再省略。
- **验证**：[`graph_viewport_test.dart`](test/graph_viewport_test.dart) 新增长文字、点开编辑、互不重叠等测试；安卓 15 模拟器与 vivo V2243A（安卓 13）真机上看过。关系图编辑器没有改，换新界面留到 3.1（`TODO.md` UI-002）。

### [2027-01-02] 手机表格的翻页按钮不再被挡（同一分支）
- **问题**（vivo V2243A、安卓 13 真机发现）：人物超过 50 个时，“新建人物”压住“上一页/下一页”。
- **修改**：手机上翻页栏放到名单末尾，随名单滚动；桌面仍固定在底部。代码在 [`world_table_view.dart`](lib/features/world/views/world_table_view.dart)，测试在 [`table_paging_test.dart`](test/table_paging_test.dart)（含 2 倍字号）；真机上来回翻页正常。

### [2027-01-02] 人物头像加载更快（同一分支）
- **问题**：人物卡片按原图大小解码，每张约 4.6 MB，100 MB 的图片缓存只装得下约 22 张，来回滑动要反复重新加载。
- **修改**：[`CoverFileImage`](lib/core/design/components/cover_file_image.dart) 按显示大小解码；人物卡片提前加载上下各两屏；已在内存里的头像第一帧就显示；512 KB 以内的图片快速滑动时也不等待。海报导出仍用原图。
- **验证**：[`portrait_image_test.dart`](test/portrait_image_test.dart)；真机上 64 个人物滑到底再滑回，重新解码从 24 张降到 0 张，显存占用差不多。自己上传的大照片未在真机测。

### [2027-01-02] 3.0.0 的用户文档（DOCS-001 阶段 C，分支 `fix/toast-and-graph-view`）
- **更新说明**：重写 [`v3.0.0.md`](docs/releases/v3.0.0.md)，新增应用内显示的 [`v3.0.0.txt`](docs/releases/v3.0.0.txt)；校验值由发版工具附上。
- **README**：五种语言都改成 3.0 的功能、按钮名称、备份与更新步骤，并说明检查更新会联网。[`功能详解`](docs/功能详解.md)按现有代码重写。
- **截图**：安卓模拟器设为宽屏拍摄，内容就是自带的示例世界观。数据大盘的图换成捏头像。
- **示例世界观**：四个人物补了资料表和头像。头像在打开后由“补头像”的保存流程画好，失败时示例仍可使用；不加标签，因为标签由所有世界观共用，删掉示例后会留下。全套测试 824 项通过。
- **发版时还要做**：改版本号；去掉[搬家说明](docs/安卓搬家说明.md)开头的“草稿”一行。README 已按 3.0.0 写，合入 `main` 的时间宜靠近正式发布。

### [2027-01-02] 试跑发版构建，修好提示条和关系图打开时的视角（分支 `fix/toast-and-graph-view`）
- **试跑**：在 `main`（`8d19ff2`）上手动启动发版流程，只构建、不签名，两个平台都成功；Windows 安装包带齐了运行库。安卓正式构建（临时签名）在模拟器里能启动，从 v2.3.0 恢复的 86 行和 10 张图片一致，补头像与导出正常。
- **提示条**：去掉外面多出的一圈空框；窄屏的底部导航和“新建”按钮改由 `Scaffold` 摆放，提示条浮在它们上方，不再盖住。
- **关系图编辑器**：打开一张画布时，若存下的视角里没有任何人物（常见于在电脑上存、到手机上看），就自动对准全部人物；有人在画面里则照旧。只改这次显示，不改写存下的视角。
- **未查明**：补头像后卡片空白过一次，又做 5 次未再出现。正式签名包与真机仍待验证。

### [2027-01-02] 在安卓模拟器上演练从 v2.3.0 搬家（MIGRATE-002）
- **做法**：安卓 15 模拟器装 `Output/` 里的 v2.3.0 原包，恢复 `test/fixtures/backup_v2.3.0/` 的样本，再新建一个人物并配一张 5.5 MB 的照片，用 v2.3.0 导出完整项目包，在新版（调试版，`90c8479`）里恢复。
- **结果**：26 张表共 86 行与旧版逐项相同，10 张图片逐字节相同，外键与完整性检查通过；深色主题当场生效；人物、关系图、百科、时间线、故事、回收站都能打开。编辑并保存旧人物后资料不丢；卸载旧版后新版数据仍在。
- **发现并修好三处小问题**（PR #23 已合入 `main`）：首页“从备份恢复”直接打开“备份与恢复”；安卓系统栏跟着应用主题，而不是跟着手机；时间线、百科与场景摘要、搜索结果和知识网络里的 `[[链接]]` 只显示名字。
- **模拟器自身的问题**：`Pixel_9_Pro` 镜像的三个导航按钮深浅只跟系统主题走，系统自带相机也一样；应用交给系统的状态已核对正确，真机上请再看一眼。
- **已改**：[搬家说明](docs/安卓搬家说明.md)第 3、4 步按新版界面重写。
- **仍未验证**：正式签名包、真机，以及大量图片的搬家。

### [2027-01-02] 手机键盘不再挡住资料的常见选项（PR #22 已合入 `main`）
- **问题**（真机发现）：点发色、瞳色等格子时，选项伸到了键盘底下。菜单按没有键盘的屏幕高度排，页面也只把输入框滚到刚好露头。
- **改法**：菜单只排在键盘以上；点格子时页面往上滚，给选项留出地方。屏幕太矮时选项自己可以滚动。点别处、点“收起”或收起键盘都会关掉选项，不必选一个；上下滑动不会关。代码在 [`character_info_widgets.dart`](lib/features/character/character_info_widgets.dart)。
- **验证**：[`info_table_test.dart`](test/info_table_test.dart) 新增三种手机尺寸带键盘的测试，旧代码下都失败。另在安卓 15 模拟器上用真键盘点过各种关法。

### [2027-01-02] Windows 版带上 VC++ 运行库（PR #22 已合入 `main`）
- **问题**：程序要用 `MSVCP140.dll`、`VCRUNTIME140.dll` 和 `VCRUNTIME140_1.dll`，以前的编译产物和安装包都没带，没装过运行库的电脑可能打不开。
- **改法**：[`windows/CMakeLists.txt`](windows/CMakeLists.txt) 把编译器自带的运行库放在程序旁边，不需要管理员权限；[`installer.iss`](installer.iss) 发现缺少就拒绝打包，CI 发版同样受这道检查约束。
- **验证**：本机编译出的目录和安装包里都有运行库；故意拿掉一个文件时打包失败。没有启动程序，也没在干净的电脑上试过。

### [2027-01-01] 一键补头像（AVATAR-001，PR #22 已合入 `main`，Schema 保持 v17）
- **入口**：世界观的“…”菜单里“给没有图片的人配头像”；世界锁定时不可用，都有图片时只提示一句。隐藏了草稿人物时不包括草稿。
- **先过目**：每人先配一张，照人设里的种族、身份、性别和颜色来；没写明角色的人用选定的风格（默认日常）。可以去掉某个人、给某个人换一张或整批再换。
- **保存**：要么全部保存，要么都不保存，中途可取消；期间已经有了图片的人不会被覆盖。保存后可整批撤销，也只撤销这一批。不改“最近修改”时间，免得列表顺序全乱。撤销后图片文件仍留在本机，与单人撤销相同。
- **代码与验证**：[`avatar_batch_provider.dart`](lib/providers/avatar_batch_provider.dart)、[`avatar_batch_dialog.dart`](lib/features/character/avatar_batch_dialog.dart)、[`avatar_batch_test.dart`](test/avatar_batch_test.dart)；测试数见上表。真机未测。

### [2027-01-01] 人物资料表（PROFILE-001，PR #22 已合入 `main`，Schema 保持 v17）
- **阅读页**：头像与资料合成一张卡片，按小标题分组，没写的不显示；发色、瞳色、肤色带小色块。身份和分组从名字下面移进表里。
- **编辑页**：表头里的项目直接列成格子，空格子不保存；性别、种族、发色、瞳色、肤色可点常见选项。“给这个人加一项”可选择是否给全世界都加。
- **调整表头**：每个世界一套，可增删、改名、加小标题、拖动或用方向键排序，保存后可撤销。改名时写过的内容跟着走；去掉的表头，写过的内容留在各人的“其他”里。性别和身份可去掉，但不能改名。
- **默认表头**：设置里原来的“新人物默认有哪些资料项”存了却从未生效，现改为“人物资料的表头”，没有单独调整过的世界都用它；用户以前加过的项目自动带入。
- **和头像相连**：捏完头像，发色、瞳色还空着时会问要不要填进去。
- **存放**：布局以 JSON 存在 `Settings` 键值表（`info_table_<世界 id>`、`info_table_default`），随数据库备份；`.ocpkg` 不带表头，导入后用默认表头，内容不受影响。代码在 [`info_table.dart`](lib/core/profile/info_table.dart) 与 [`info_table_provider.dart`](lib/providers/info_table_provider.dart)，原型见 [`character-info.html`](prototype/character-info.html)。
- **验证**：[`info_table_test.dart`](test/info_table_test.dart)；测试数见上表。真机未测。

### [2027-01-01] 头像的常见角色模板（AVATAR-001，PR #22 已合入 `main`，Schema 保持 v17）
- **常见角色**：第一屏先列出 22 种带名字的角色（猫娘、吸血鬼、骑士、女仆等），“换一批”和“随机换”只变发型、表情与配色，角色特征不变；数据在 [`avatar_templates.dart`](lib/core/avatar/avatar_templates.dart)。
- **按人设排序**：种族、身份、标签里提到的角色排在最前，其次是简介；“吸血鬼猎人”“讨厌吸血鬼”这类说法不算。只在本机比对。
- **发型和衣服跟着性别**：人物写了男或女，模板与随机搭配就先给相应的发型和衣服，名字也跟着变（猫耳少年、王子、执事等）；没写性别时看种族、身份和标签，仍看不出就不限。只影响推荐，“改一改”里部件照旧全有。规则在 [`avatar_gender.dart`](lib/core/avatar/avatar_gender.dart)。
- **从人设读颜色**：资料里写的发色、挑染、瞳色（含两眼异色）和肤色直接用上，“换一批”和“随机换”也保持；专门的字段（发色、瞳色等）优先于标签、身份与简介。规则在 [`avatar_coloring.dart`](lib/core/avatar/avatar_coloring.dart)，人设的读取统一在 [`avatar_profile.dart`](lib/core/avatar/avatar_profile.dart)。
- **新部件**：高领披风、女仆装、光环、女仆头饰，共 115 个。
- **验证**：[`avatar_maker_test.dart`](test/avatar_maker_test.dart)；测试数见上表。真机未测。

### [2027-01-01] 头像生成器重做（AVATAR-001，PR #21 已合入 `main`，原分支 `feat/avatar-maker-2`，Schema 保持 v17）
- **两步操作**：先从搭配好的头像里挑一张，可按六种风格换一批；想改再进“改一改”，按七页换部件和颜色，可锁住、随机换、退回上一步。交互原型：[`avatar-maker.html`](prototype/avatar-maker.html)。
- **部件是数据**：111 个扁平风部件在 [`avatar_parts.dart`](lib/core/avatar/avatar_parts.dart)，添一款普通部件只加一条，窗口不用改；前后头发分开，小装饰可同时戴几样。
- **旧头像**：上一版捏的头像打开后换成最接近的部件，可接着改；不认识的部件保留原值。
- **验证**：[`avatar_maker_test.dart`](test/avatar_maker_test.dart)；测试数见上表。真机未测。

### [2027-01-01] 头像生成器第一版（AVATAR-001，PR #20 已合入 `main`，原分支 `feat/avatar-maker`，Schema 保持 v17）
- **捏一个头像**：发型、表情、特征、配饰与六类颜色，可随机、可自己调色；画法在 [`avatar_painter.dart`](lib/core/avatar/avatar_painter.dart)，图形取自原型，不联网。
- **入口**：没有图片的人物页（立即保存，可撤销）与编辑人物时“选择图片”下方（随“保存”生效）。世界观锁定时不显示。
- **保存**：按普通 PNG 存入 `avatars/`；选过的样子写在文件的文本块里，再次打开可接着改。
- **验证**：[`avatar_maker_test.dart`](test/avatar_maker_test.dart)；测试数见上表。真机未测。

### [2026-12-30 ~ 2026-12-31] 3.0 界面重构（UI-001，PR #18 已合入 `main`，Schema 保持 v17）
- **资料不再丢失**：保存人物时保留同名资料、“职业”与超出满值的能力数值；画廊换封面后再保存不会改回旧封面；编辑关系保留原方向与自定义类型；分组只删除明确移除的；离开页面后“撤销”仍有效。验证：[`ui_data_safety_test.dart`](test/ui_data_safety_test.dart)。
- **恢复备份前真正另存一份**：[`project_backup_service.dart`](lib/core/backup/project_backup_service.dart) 把当前内容导出到 `<文档>/oc_manager_before_restore/`，保留最新 3 份，可从备份窗口换回；另存失败则不开始恢复。备份格式未变。
- **搜索与旧地址**：新增 [`shell_navigation.dart`](lib/features/shell/shell_navigation.dart)；搜索结果打开具体的人物、词条、事件或场景；旧地址指向 3.0 的对应位置；编辑中离开会先询问。家谱编辑器改用 `/family-tree/edit`，为此 `relation_editor_page.dart` 改了一行路由。验证：[`shell_navigation_test.dart`](test/shell_navigation_test.dart)。
- **外观**：无图人物统一为灰色人像，插入链接可选词条；删除 18 个无引用的旧界面文件。
- **草稿与回收站**：草稿人物加虚线框，可选择隐藏；回收站保留天数可更改（1～3650 天或不自动清除），缩短期限前会提示将被清除的数量。两项都存在现有设置表中。验证：[`drafts_and_retention_test.dart`](test/drafts_and_retention_test.dart)。
- **收尾计划**：新增 [`docs/UI重构收尾计划.md`](docs/UI重构收尾计划.md)。R1～R4 已完成；R5 的文档、CI 与合并已完成，剩维护者真机试用。
- **R4 完成（2026-12-31）**：27 条旧入口逐条核对都在；主要流程可只用键盘走完并有自动测试；300 条事件的时间线打开由约 1.1 秒降到约 0.06 秒；小传链接不分大小写，失效链接改为虚线；清掉残留旧用词。详见 [`docs/UI重构R4走查结果.md`](docs/UI重构R4走查结果.md)。`flutter test` 736 通过、116 跳过。真机未测。
- **R4 待定事项已落实（2026-12-31）**：统一搜索认拼音（全拼、首字母、混合）和英文操作名；选视角人物自动算出场，视角人物或地点已不在时有提示；词条常用资料补全；表格、看板、草稿箱可用键盘。`flutter test` 747 通过、116 跳过。
- **R3 完成（2026-12-31）**：旧测试改为检查新界面，删除 41 个走不到的旧文件（约 1.13 万行）；修好场景地点关联与出场人物在保存时丢失、搜索结果过多时同名词条被挤掉、事件修改记录漏显示类型和重要程度；统一搜索可按名字找到并打开世界观。`flutter test` 723 通过、116 跳过。真机未测。
- **R2 完成（2026-12-31）**：“记下这一版”、词条与事件的恢复弹窗换成新样式；`/search` 改为打开统一搜索，可只搜当前世界观；修好点进输入框后要再点一次才能打字的问题。`flutter test` 719 通过、116 跳过。真机未测。
- **R1 完成（2026-12-31）**：关系图、家谱、网络图可缩放、拖动、看全部，60 人以上头像不重叠；网络图加“找一个”；打开人物或词条再返回，原标签页的缩放、筛选与滚动位置不变。`flutter test` 710 通过、114 跳过。真机未测。
- **合并与 CI（2026-12-31）**：PR #18 合入 `main`（`e3299d1`），合并后的测试、安卓编译与 Windows 编译均通过。
- **剩余**：真机未测（触控、返回手势、选图片、备份与恢复、大字号、深色模式、搜索与滚动速度）。下文更早记录里提到的 `command_palette/`、`lore_details/`、`knowledge_network_page.dart` 等旧界面文件已随 R3 移除。

### [2026-12-29] 真实 v2.3.0 备份搬家演练、缺图恢复提示与开发文档同步（PR #15 / PR #16，Schema 保持 v17）
- **真实 v2.3.0 备份搬家演练（MIGRATE-002，PR #15）**：由 `v2.3.0`（`c1e7ab9`）真实代码生成覆盖全部 26 张表、9 张 `.png`/`.jpg`/`.webp` 图片与回收站快照的样本（`test/fixtures/backup_v2.3.0/`，`.gitattributes` 固定 `expected.json` 为 LF），新增 [`backup_migration_v230_test.dart`](test/backup_migration_v230_test.dart)（M1～M9，含 M6 回收站还原全量关联数据核对）。验证：Windows 本机与 Linux CI（`ubuntu-latest`，含 M4 大小写敏感路径）均通过。剩余：正式签名发版后由维护者完成实机搬家与 Windows 覆盖升级演练。
- **恢复备份缺少图片提示（PR #15）**：[`project_backup_service.dart`](lib/core/backup/project_backup_service.dart) 实际统计压缩包内合法媒体文件数并在 `BackupInspectionResult` / `RestoreResult` 返回缺少张数；[`settings_page.dart`](lib/features/settings/settings_page.dart) 在恢复确认与完成弹窗中明确告知缺少张数，允许用户取消或继续恢复。验证：[`backup_restore_ui_test.dart`](test/backup_restore_ui_test.dart) 3 项端到端界面测试通过。
- **开发文档与 3.0.0 草稿同步（DOCS-001 阶段 A、B，PR #16）**：更新 `STATUS.md`、`PROGRESS.md`、`ROADMAP.md`、`REQUIREMENTS.md`、`CLAUDE.md`、`docs/开发指南.md`，新建草稿 [`docs/releases/v3.0.0.md`](docs/releases/v3.0.0.md) 并修正 [`docs/安卓搬家说明.md`](docs/安卓搬家说明.md)。剩余：阶段 C（五语 README、`docs/功能详解.md` 与截图）待 UI-001 完成后随 3.0.0 公开。
- **验证基线（2026-12-29）**：`dart format --output=none --set-exit-if-changed lib test tool`（400 文件 0 变更）、`flutter analyze` 0 问题、`flutter test` 605 / 605 通过。

### [2026-12-27 ~ 2026-12-29] 3.0.0 前期能力、审查修复与界面原型（Schema 保持 v17）
- **完整项目包上限放宽（MIGRATE-001，PR #8）**：[`project_backup_service.dart`](lib/core/backup/project_backup_service.dart) 导出与恢复共用 `ProjectBackupLimits`（50000 文件、单文件 500 MB、总量 4000 MB），超限时导出前拒绝。验证：`test/project_backup_limits_test.dart` 通过。
- **检查更新（UPDATE-001，PR #9 / PR #14）**：新增 `lib/core/update/`、`lib/features/update/` 与 `tool/update_info.dart`，支持 Ed25519 双公钥验签、官方源 `https://icelolly.org/ocmanager/v1/latest.json` 与 GitHub `update-info` 备用源、首次启动提示与每日一次检查。验证：`test/update_check_test.dart`、`test/update_ui_test.dart`、`test/update_info_tool_test.dart` 通过。剩余：建立 `update-info` 分支、部署签好的 `latest.json` 并双端实测。
- **Android 正式包名与签名配置（RELEASE-002，PR #9）**：包名改为 `io.github.vusiif.ocmanager`，缺少正式签名时 release 构建失败；证书指纹记录于 `android/release-certificate.sha256`，Windows `AppId` 固定为 `OC Manager`，补充 [`docs/安卓搬家说明.md`](docs/安卓搬家说明.md)。验证：`test/release_identity_test.dart` 通过。剩余：换新应用图标、从 v2.3.0 实机演练搬家与 Windows 覆盖升级。
- **CI 发布流程（RELEASE-001，PR #9）**：新增 [`.github/workflows/release.yml`](.github/workflows/release.yml)、`tool/release.dart` 与 `tool/sign_apk.sh`，由版本标签触发双端构建、人工批准签名与草稿 Release。验证：`test/release_tool_test.dart` 通过。剩余：维护者在 GitHub 建立 `release` 环境并试跑构建与正式标签发版。
- **审查问题修复（PR #10～#13）**：修复恢复备份/版本历史/缓存清理导致的数据丢失、持久化状态竞态、一致性规则误报、关系图撤销与触屏长按拖动、压缩包安全校验与窄屏导航等。验证：`test/data_loss_regression_test.dart`、`test/persisted_state_race_test.dart`、`test/touch_and_error_feedback_test.dart`、`test/zip_stream_guard_test.dart` 等全部通过。
- **3.0 界面原型与后续规划（PR #14）**：新增交互原型 [`prototype/ui-3.0.html`](prototype/ui-3.0.html)，并在 [`TODO.md`](TODO.md) 登记 3.0 界面重构（UI-001）、3.1 头像生成器（AVATAR-001）与 4.0 AI 剧情推演（AI-004）。剩余：执行 UI-001 重构及随 3.0.0 同步更新用户文档与截图。
- **当前验证基线（2026-12-29）**：`dart format --output=none --set-exit-if-changed lib test tool`（398 文件 0 变更）、`flutter analyze` 0 问题、`flutter test` 593 / 593 通过。

### [2026-12-26] 阶段 BK：README 重写与多语言版本
- **README**：改为面向普通用户的中文介绍，附界面截图；新增繁中、英、日、韩四个版本（`docs/readme/`）。
- **技术内容**：原 README 的技术栈、结构、构建与测试移至 [`docs/开发指南.md`](docs/开发指南.md)，功能明细移至 [`docs/功能详解.md`](docs/功能详解.md)。
- **截图**：取自 v2.3.0 Android 模拟器宽屏模式下的示例世界观，界面改动后需重拍。

### [2026-12-26] 阶段 BJ：v2.3.0 发版准备（Schema 保持 v17）
- **版本**：`2.2.0+6` → `2.3.0+7`。公开的 v2.2.0（2026-12-06，Schema v16）与此后重新打包的 2.2.0 内容不同，故升版本号区分。
- **版本号收口**：代码中 5 处写死的版本号改用 [`app_version.dart`](lib/core/constants/app_version.dart) 的 `kAppVersion`；[`app_version_test.dart`](test/app_version_test.dart) 检查其与 `pubspec.yaml`、`installer.iss` 一致。
- **更新说明**：[`docs/releases/v2.3.0.md`](docs/releases/v2.3.0.md)，含升级须知与安装包校验值。
- **验证**：`dart format` 374 文件 0 变更、`flutter analyze` **0 issues**、`flutter test` **509 / 509**；双端 release 与安装包构建成功。模拟器从公开版 v2.2.0 覆盖升级：世界观、人物、关系图布局保留，旧版删除的人物可还原，完整项目包导出成功。Windows 安装包未安装运行，未测真机，未发布。
- **修复系统栏遮挡**：Android 三键导航栏会盖住关系图与家族谱系图底部的缩放栏和小地图、知识网络的详情卡片；关系图全屏时的顶部工具条和知识网络页的顶栏也未避开状态栏。现按系统栏高度留白，缩放栏、小地图与知识网络顶栏有测试覆盖。
### [2026-12-26] 阶段 BI：修复“最近访问”残留已删除条目（Schema 保持 v17）
- **问题**：人物或世界观删除后，仍留在“最近访问”与“固定收藏”中，点开后指向不存在的内容。
- **修复**：[`recent_items_service.dart`](lib/core/services/recent_items_service.dart) 新增 `visibleRecentItemsProvider`，只展示数据库中仍存在的条目。记录本身保留，从回收站还原后条目与固定状态一并恢复；此前残留的条目也会自动隐藏。
- **验证**：`flutter analyze` **0 issues**、`flutter test` **507 / 507**（新增 2 项）；Windows 与 Android release 构建成功；release APK 在模拟器实测人物删除后消失、还原后恢复。

### [2026-12-26] 阶段 BH：依赖升级 Stage 6（CI、Inno Setup 7 与最终验收，Schema 保持 v17）
- **CI**：`actions/checkout` v7、`actions/setup-java` v6、`actions/upload-artifact` v7，替换基于旧版 Node 的 v4。后两者只在推送 `main` 或手动触发时运行，需合并后确认。
- **打包**：文档改用 Inno Setup 7（7.1.1 实测编译 0 警告）；`installer.iss` 无需修改，仍为 32 位安装程序，安装目录与 6 版一致。
- **验证**：`dart format` 372 文件 0 变更、`flutter analyze` **0 issues**、`flutter test` **505 / 505**；Windows 与 Android release 构建成功。安装包只编译、未安装运行；`Output/` 与 `dist/` 中的旧包未替换。

### [2026-12-26] 阶段 BG：依赖升级 Stage 5（Riverpod 3.5，Schema 保持 v17）
- **迁移**：`flutter_riverpod` `2.6.1` → `3.5.0`；世界观选择、最近访问、一致性规则/问题状态改为原生 `Notifier`，未使用 `legacy.dart`。删除三个多余提供者：`trashRefreshProvider`（改为直接 `invalidate(trashListProvider)`）、无人使用的 `activeCanvasIdProvider`、仅测试使用的 `WorldEnabledRulesNotifier`。
- **命令面板**：`WidgetRef` 在 3.x 不能自行实现，删除 `_ContextWidgetRef`，动作改为接收 `ProviderContainer`。
- **自动重试**：在 `ProviderScope` 关闭。数据都在本地，重试只会推迟错误提示。
- **修复恢复备份卡住（升级引入，模拟器实测发现）**：3.x 会暂停被其他页面盖住的页面的数据流，而 drift 的 `close()` 会一直等暂停的监听者，导致在设置页恢复备份时停在关闭数据库这一步，退回主页才继续。[`app_database.dart`](lib/data/database/app_database.dart) 的 `close()` 不再等待监听者。
- **修复恢复途中离开设置页**：此前离开后 `ref` 失效，数据库不会重新打开；现改用 `ProviderContainer`（无自动化测试）。
- **测试约定**：没有监听者的 `StreamProvider` 会被暂停，测试里不能直接 `await container.read(xxx.future)`，改用 [`listenAndAwait`](test/provider_test_utils.dart)。
- **验证**：`dart format` 372 文件 0 变更、`flutter analyze` **0 issues**、`flutter test` **505 / 505**（新增 [`provider_lifecycle_test.dart`](test/provider_lifecycle_test.dart) 3 项）；Windows 与 Android release 构建成功；release APK 在模拟器实测：恢复备份、人物删除与还原后列表即时刷新。未运行 Windows 版、未测真机；未重新打包 `Output/` 与 `dist/`。

### [2026-12-26] 阶段 BF：依赖升级 Stage 4（小版本依赖 + 备份包完整性校验，Schema 保持 v17）
- **依赖**：`drift` / `drift_dev` `2.36.0`、`sqlite3` `3.9.4`（SQLite 3.55.0）、`archive` `4.8.0`、`build_runner` `2.17.2`、`image_picker` `1.2.4`、`path_provider` `2.1.7`、`crypto` `3.0.8`；移除 `cupertino_icons` 与已注释的 `local_auth`。`image_picker_android` 的 Kotlin 插件警告已消失。
- **修复备份/数据包损坏漏检**：此前图片损坏但长度不变的 `.zip` / `.ocpkg` 能通过预检并被恢复（数据库有 SHA-256，图片没有；`archive` 4.5.2 即使传 `verify` 也不校验）。[`zip_stream_guard.dart`](lib/core/export/package/zip_stream_guard.dart) 现对每个条目校验大小与 CRC32，损坏或截断时提示“已损坏或不完整”，不触碰现有数据。
- **代码生成**：重新生成 `app_database.g.dart`，仅查询辅助层写法变化，表结构定义一致；`build_runner` 已移除 `--delete-conflicting-outputs`，说明文档同步去除。
- **验证**：`dart format` 370 文件 0 变更、`flutter analyze` **0 issues**、`flutter test` **502 / 502**；Windows 与 Android release 构建成功；release APK 在模拟器实测：旧版导出的备份恢复成功且重启后数据仍在、截断包被拦截、重新导出正常。未实测 Windows 原生保存框、真机；未重新打包 `Output/` 与 `dist/`。

### [2026-12-25] 阶段 BE：Flutter 3.50.4 适配与依赖升级 Stage 0~3（Schema 保持 v17）
- **Android 构建链**：Flutter 3.50.4 拒绝构建旧配置（Gradle 8.14 低于下限 9.3.1），升至 Gradle `9.5.0` / AGP `9.3.1` / Kotlin `2.4.20`；AGP 自带 lint 检测器在 JDK 17 上崩溃，仅禁用其 `EasterEgg` / `StopShip` 两条规则。
- **`material_ui` + `go_router` 18**：210 个文件切换 import，清零弃用提示；两者互相依赖同一套 `MaterialApp`，须同批升级。
- **`file_picker` 13 与 Android 导出修复**：新增 [`export_file_saver.dart`](lib/core/services/export_file_saver.dart) 统一 9 处导出（先写临时文件再保存，Android 流式写入）。旧代码未传 `bytes`，手机端导出/备份此前必定报错，现已修复。
- **验证**：`dart format` 370 文件 0 变更、`flutter analyze` **0 issues**、`flutter test` **500 / 500**；Windows 与 Android release 构建成功；release APK 在模拟器实测完整项目包导出与备份预检通过。未实测 Windows 原生保存框；未重新打包 `Output/` 与 `dist/`；CI 已在 `main` 上通过（含双端构建）。

### [2026-12-24] 阶段 BD：Helium 全量审查与 Batch A–D 系统性整改闭环（零 Schema 变更 · 保持 v17）
- **Batch A（紧急热修与 30 天回收站自动清理）**：修复世界观专属 `Templates` 外键级联快照清理（`WorldTrashHandler`）、备份恢复后 `trashActionsProvider` 重建 `AppDatabase` 引用并重置导航栈、`App` 启动幂等调度 `cleanExpiredTrash`（30 天）与 `TrashPage` 安全 JSON 解析；修复 `ProjectBackupService` `dbSwapped` 回滚顺序、核心表/SHA-256 强制校验与流式 ZIP/原子替换；Android 清单启用 `allowBackup="false"` 与备份排除规则（包名/签名改名按确认延期）；修复命令面板先 `pop` 丢执行、知识网络空筛选死循环与拖拽重绘失效，以及人物关系/故事分镜/编年史 4 处下拉框非法值断言崩溃。
- **Batch B（数据安全隔离与核心引擎加固）**：`LoreDao.addCharacterRelation` 事务查重消重复行；`RelationActions.update` 保留 `relationGroupId` 并补齐跨界/自环校验；全链路补齐 `TemplateActions`/`TagActions.update`/`CharacterActions.update`/`Lore`/`Story`/`Timeline`/`Group`/`DriftGraphRepository` 锁守卫与跨世界归属校验及 `createdAt` 保护；升级 `.ocpkg` `skip`/`overwrite` 去重与 `filterConfig` ID 重映射、剧本导出世界观隔离与空章节排序崩溃修复；修复版本历史去重/实体类型/单事务恢复/百科逗号标签与角色 Diff 字段补全；修正一致性日期解析与规则误报、分析引擎图紧密度/入度中心性、`WikiLinkParser` 别名与 `PaletteExtractor` 原生 `Codec`/`Image` 释放。
- **Batch C（Relation Studio 2.0 内核与 UI 稳定）**：修复 `switchCanvas` 重新订阅外部同步、`saveViewport` 屏蔽自触发重载、拖拽节点与冻结分身单步复合撤销、交叉联姻代际不坍塌与谱系分析拓扑缓存；修复 `SceneHitTester` 家族标签优先级与 1:1 去重、统一 `EdgeGeometry.displayLabel` 与 SVG `escapeXml` 控制字符过滤；修复 Flutter 3.x 文本焦点空格吞噬、失焦重置修饰键、触屏空白长按、头像等比解码、Android 顶栏 100px 防溢出及 5 个弹窗文件 `TextEditingController` 生命周期。
- **Batch D（全应用 UI、无障碍、CI 与测试对齐）**：角色详情/故事工坊/标签/表格/百科接入锁定只读提示与异常反馈、海报 `ui.Image` 与 `RadarChart` `TextPainter` 释放、侧栏/看板拖放隔离、`SearchPage` 清空竞态修复；升级 `lightTextMuted`/`darkTextMuted`/暗色主按钮及百科/Diff 对比度达 WCAG AA >= 4.5:1，固定行高/网格接入 `textScalerOf` 并补齐 360px 窄屏适配；修正 v6/v12→v17 迁移测试、消除 4 处 `Future.delayed(50ms)` 延时测试、补齐 `TrashPage`/`TagManagementPage`/`BookletExportDialog`/XSS/路径安全测试、更新 Windows 元数据/`SetupIconFile`/CI Windows 测试与产物上传并移出 `.claude/settings.local.json` 跟踪。
- **验证**：`dart format --output=none --set-exit-if-changed lib test tool`（368 文件 0 变更），`flutter analyze` **0 issues**，全量 `flutter test --reporter compact` **495 / 495** 全部通过（本次未重编 Windows/Android Release 安装包，分发前建议从最新 `HEAD` 重编）。

### [2026-12-12] 阶段 BC：全链路性能优化闭环（OPT-01 ~ OPT-06 · 零 Schema 变更）
- **OPT-01 (P0 · Relation Studio 2.0 渲染管线)**：[`scene_render_cache.dart`](lib/features/relation_editor/rendering/scene_render_cache.dart) 新增 O(1) LRU 徽章 `TextPainter` 缓存；[`relation_style_helper.dart`](lib/features/relation_editor/rendering/relation_style_helper.dart) 移除非选中态逐项高斯模糊并新增解析式单 `Path` 虚线；[`pedigree_edge_painter.dart`](lib/features/relation_editor/rendering/pedigree_edge_painter.dart) 落地单遍前景分桶与子元素视口裁剪。`1000N/3000E` Full LOD 单帧 `210.95ms → 13.07ms` (**-93.8%**, 稳入 60fps 预算)。
- **OPT-02 (P0 · 知识网络力导向与绘制)**：[`knowledge_network_layout_engine.dart`](lib/features/world/knowledge_network/knowledge_network_layout_engine.dart) 改用 `Float64List`/`Int32List` 与零分配空间哈希网格；[`knowledge_network_painter.dart`](lib/features/world/knowledge_network/knowledge_network_painter.dart) / [`knowledge_network_page.dart`](lib/features/world/knowledge_network/knowledge_network_page.dart) 新增 `KnowledgeNetworkTextCache`、概览 LOD 简化与单 `Path` 裁剪虚线。`1000N` 力导向 `865.48ms → 11.59ms` (**-98.7%**)，1.0x/0.2x 绘制 `175.15ms/397.00ms → 0.71ms/2.03ms` (**-99.5%+**)。
- **OPT-03 (P0 · 大列表 UI 虚拟化与缓存)**：[`world_table_view.dart`](lib/features/world/views/world_table_view.dart) 缓存过滤/排序并改用固定列宽虚拟化 `ListView.builder` + 轻量状态 `PopupMenuButton`（千人首屏 `1,321ms → 547ms`，翻页 `767ms → 305ms`）；[`tree_sidebar.dart`](lib/features/sidebar/tree_sidebar.dart) / [`world_tree_node.dart`](lib/features/sidebar/widgets/world_tree_node.dart) / [`group_tree_node.dart`](lib/features/sidebar/widgets/group_tree_node.dart) 切换为 `CustomScrollView` + `SliverFixedExtentList.builder`（千人展开 `1,135ms → 77ms`，**-93.2%**）。
- **OPT-04 ~ OPT-06 (P1/P2 · 导出/导入/SQLite/体检/双链/家谱算法)**：导出查询按 `worldId`/分块 `isIn(450)` 下推、`BookletHtmlBuilder` 线性归组、`.ocpkg` 事务批插（导入 `245.46ms → 85.76ms`，**-65.1%**）；[`app_database.dart`](lib/data/database/app_database.dart) 磁盘连接配置 `WAL`/`synchronous=NORMAL`/`temp_store=MEMORY`/`cache_size=-16384`/`busy_timeout=5000`；`ConsistencyCheckerEngine.checkCharacter` 按需并发查询（`97.38ms → 4.56ms`，**-95.3%**）与 `Backlinks` 快速剪枝（`2.17ms → 0.70ms`）；[`pedigree_analyzer.dart`](lib/features/relation_editor/analysis/pedigree_analyzer.dart) + [`family_pedigree_layout.dart`](lib/features/relation_editor/analysis/family_pedigree_layout.dart) 增量代际对齐与局部减交叉（500N 家谱排布 `169.01ms → 21.46ms`，**-87.3%**）。
- **验证**：`dart format --output=none --set-exit-if-changed lib test tool`（362 文件 0 变更），`flutter analyze` **0 issues**，全量 `flutter test --reporter compact` **426 / 426** 通过（26s），基准套件 `flutter test tool/perf_benchmark.dart --reporter expanded` **6 / 6** 通过（12s）；完整数据记入 [`docs/OC_Manager_性能基准测试报告.md`](docs/OC_Manager_%E6%80%A7%E8%83%BD%E5%9F%BA%E5%87%86%E6%B5%8B%E8%AF%95%E6%8A%A5%E5%91%8A.md)（本次未重编 Windows/Android Release 发布包）。

### [2026-12-10] 阶段 BB：现代精工创作工作台 UI 升级（阶段二：世界观详情 / 人物档案 / Relation Studio 工作台精修）
- **世界观详情页 ([`world_detail_page.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/world/world_detail_page.dart))**：顶栏新增角色计数微章，精修 `SegmentedButton<WorldViewMode>` 桌面样式并将宽屏 4 项世界工具收纳进发丝边框分段条；改造只读防误改锁定条（`AppColors.warning` 语义微底+底边框）、节头发丝延伸线与方圆角扩展悬浮按钮。
- **人物档案页 ([`character_detail_page.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/character/character_detail_page.dart))**：顶栏展示角色名与状态标签微章；顶部主卡重构为 **Studio Dossier 档案卡**（`3.5px` 性别语义左侧强调条、`84px` 带环描边立绘与高对比相机角标、`_DossierMetaPill` 替代厚重 M3 Chip）。
- **Relation Studio 2.0 工作台壳层与浮层 ([`editor_top_bar.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/widgets/editor_top_bar.dart) / [`character_library_panel.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/widgets/character_library_panel.dart) / [`floating_mode_toolbar.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/widgets/floating_mode_toolbar.dart) / [`zoom_control_bar.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/widgets/zoom_control_bar.dart) / [`editor_minimap.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/relation_editor/presentation/widgets/editor_minimap.dart))**：52px `EditorTopBar` 统一分组 Undo/Redo 与面板开关高光；左侧资源库改用精工圆角筛选 Tab 与内缩带左指示条角色行；顶部工具条、左下角等宽数字缩放栏与导览小地图统一 `surfaceElevated` + `borderStrong` 描边与 `8px` 精工圆角。
- **验证与构建**：扩充 [`test/design_system_theme_test.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/test/design_system_theme_test.dart) 覆盖 `WorldDetailPage` 与 `CharacterDetailPage` 亮/暗双模式；`dart format --output=none --set-exit-if-changed lib test`（330 文件 0 变更），`flutter analyze` **0 issues**，全量 `flutter test` **360 / 360** 通过；clean-asset `flutter build windows --release`（42.1s）构建成功并同步至 `dist/windows/`（本次未重编 Android APK）。

### [2026-12-10] 阶段 BA：现代精工创作工作台 UI 升级（阶段一：Tokens / 控件底座 / 主壳与工作台首页）
- **基线提交**：已提交此前阶段 AZ 改动至 `main`（`d828418 feat(relation-editor): separate family pedigree workspace, add biological shapes/aliases, and redesign humanized pedigree UX`，未推送远端）。
- **Design Tokens & Theme 底座重构 ([`design_tokens.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/design/design_tokens.dart) / [`app_theme.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/theme/app_theme.dart))**：确立 Studio Cobalt 品牌蓝与 Warm Paper 浅色 / Obsidian Graphite 无紫偏暗色板，新增 `AppColors.bg/surface/surfaceHover/surfaceElevated/sidebar/border/borderStrong/accent/accentTint`；弃用 `ColorScheme.fromSeed` 改用手写 `ColorScheme`，全局置 `surfaceTint: Colors.transparent`，并为按钮（6~8px 桌面紧凑圆角）、输入框、Chip、Dialog、PopupMenu、Tooltip、Floating SnackBar、ExpansionTile、TabBar、Switch/Checkbox、Scrollbar 补齐统一桌面精工规范。
- **核心卡片与空状态组件焕新 ([`world_card.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/design/components/world_card.dart) / [`oc_card.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/design/components/oc_card.dart) / [`empty_state.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/core/design/components/empty_state.dart))**：消除暗色卡片整块变亮框的粗糙悬停反馈，改用 `surfaceHover` + `borderStrong` 发丝边框，保持完整 `Semantics` 与 `1.8x` / `2.0x` 大字号无溢出兼容。
- **主壳顶栏、工作区树侧栏与首页重构 ([`main_shell.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/main_shell.dart) / [`tree_sidebar.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/sidebar/tree_sidebar.dart) / [`world_tree_node.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/sidebar/widgets/world_tree_node.dart) / [`group_tree_node.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/sidebar/widgets/group_tree_node.dart) / [`workspace_hub_view.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/shell/workspace_hub_view.dart) / [`workspace_recent_section.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/lib/features/shell/workspace_recent_section.dart))**：52px 壳层顶栏新增圆角胶囊面包屑、世界观工具条分段容器与 `命令 · Ctrl+K` 快捷触发器；侧栏采用 48px `工作区` 页头、左侧 `2.5px` 选中指示条及圆角微章人物节点；首页移除渐变横幅，改为精致左侧强调条工作台欢迎卡与高对比最近/收藏卡片。
- **验证与构建**：新增 [`test/design_system_theme_test.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/test/design_system_theme_test.dart)；`dart format --output=none --set-exit-if-changed lib test`（330 文件 0 变更），`flutter analyze` **0 issues**，全量 `flutter test` **358 / 358** 通过；clean-asset `flutter build windows --release`（39.2s）构建成功并同步至 `dist/windows/`（本次未重编 Android APK）。

### [2026-12-10] 阶段 AZ：家族谱系人性化设置流重构 & 一键智能谱系整理 (`Schema` 保持 v17 不变)
- **自然语言关系语义层 (`PedigreeGenderRules`)**：新增 `PedigreeRelationOption`、`buildNaturalRelationOptions(...)` 与 `describeNaturalEdge(...)`，将“父母→子女 / 双向开关 / 反转方向”翻译为直白选项（如 `甲 是 乙 的父亲`、`丙 是 甲 的母亲`、`甲 与 乙 是配偶`、`甲 与 丙 是同一人（性转）`、`甲 是自己的父亲（自回环）`），同时按两端点性别严格隐藏不合法预设（如男-男不出现 `母女` / `性转`）。
- **极简家族检查器 (`ContextInspectorPanel`)**：严格保持 `GraphWorkspaceMode.relation` 面板 UI 与行为 100% 不变，仅针对 `GraphWorkspaceMode.family` 重构：**概览**主推 `一键整理谱系`、保留精简三按钮及未分长幼提醒，将 `显示与图例` / `高级排布与诊断` / `筛选视图` 收进可折叠栏；**单节点**以 `父母` / `配偶 / 伴侣` / `子女` 三张 `_FamilyRoleCard` 呈现已有成员芯片与 `+ 添加` 入口，将双性别提示、`生成性转形态`、`添加自回环`、`拆出分身` 归入折叠 `特殊设定与高级`；**关系边**展示自然语言头部总结与一键切换选项卡。
- **零门槛建角与建链弹窗 (`relation_editor_dialogs.dart` / `RelationEditorController` / `RelationEditorPage`)**：`showQuickCreateRelationDialog` 在家谱模式下改为卡片直选 + 折叠自定义称谓；新增 `showQuickAddRelativeDialog` 与 `createCharacterAndPlace`，支持“选择已有角色”或“原地新建角色并直接连入家族”（默认智能性别、可选共同另一半与自动配对配偶、自回环开关与实时谱系标签预览）。
- **一键整理谱系与共线路由增强 (`FamilyPedigreeLayoutEngine` / `SceneGeometryBuilder`)**：新增 `computeFullLayout` 同步输出主节点坐标与分身初始坐标，增加相邻交换减交叉阶段（`_reduceCrossingsByAdjacentSwap`）并移除单主节点时跳过分身槽位的限制；`applyFamilyPedigreeLayout` 自动纳管画布外已关联亲属并持久化分身坐标；`SceneGeometryBuilder` 修复同一对人物并存 `配偶` + `性转` 时 `=` 婚姻线被弯成多线的问题，保持水平合流主干而让 `⚥ 性转` 上拱 44px 避让。
- **验证与构建**：扩充 [`pedigree_gender_rules_test.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/test/relation_editor/pedigree_gender_rules_test.dart)、[`family_pedigree_layout_test.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/test/relation_editor/family_pedigree_layout_test.dart)、[`scene_geometry_test.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/test/relation_editor/scene_geometry_test.dart) 与 [`phase3_ui_layout_test.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/test/relation_editor/phase3_ui_layout_test.dart)；`dart format --output=none --set-exit-if-changed lib test`（329 文件 0 变更），`flutter analyze` **0 issues**，全量 `flutter test` **355 / 355** 通过；clean-asset `flutter build windows --release`（38.9s）构建成功并同步至 `dist/windows/`（本次未重编 Android APK）。

### [2026-12-10] 阶段 AY：家族谱系设置逻辑重构（性别约束 / 同源性转多节点 / 性转自交 / 自回环全链路支持）
- **性别语义规则与同名消歧 (`PedigreeGenderRules` / `relation_constants.dart` / `graph_document.dart`)**：将含 `男/女`、`双性`、`性转` 等双性别描述归为中性 `◇`，严格按两端点性别过滤家谱预设（例如 `男-男` 禁用 `母女/母子/父女`，`男-女` 支持 `母子/父女/性转` 并在选择 `母子`/`父女` 时自动校准父母→子女方向）；新增 `genderbendRelationTypes`（`性转`、`性转形态`、`同源`）纳入家谱与关系图共管；多处面板/弹窗/资源库自动以 `奶龙 (♂ 男)` 区分同名不同性别节点。
- **同源性转多节点与自回环分析排版 (`PedigreeAnalyzer` / `PedigreeAliasPlanner` / `FamilyPedigreeLayoutEngine` / `SceneGeometryBuilder`)**：识别 `性转` 同源连线并自动让同源角色横向比邻排布；识别 `A(男)+A(女)→子代` 为 **`性转自交`**；显式识别直接自环 `selfLoopEdgeIds` 并修复 `PedigreeAliasPlanner` Rule C 使 `A → A` 保持主节点为父端、`below` 分身（`自环`）为子端；关闭分身模式时绘制右侧圆角正交自环弧；Canvas、SVG 与检查器诊断同步补齐 `⚥ 性转` 与 `↻ 自环`。
- **仓储 `allowSelfLoop` 门控与一键性转交互重构 (`GraphRepository` / `GraphCommand` / `RelationEditorController` / Dialogs / Inspector)**：Schema 保持 v17 不变；保留默认自环防御校验，新增显式 `allowSelfLoop: true` 参数支持自繁衍 `A → A` 及因果闭环家谱组原子创建与 Undo/Redo；新增 `createGenderbendForm` 一键生成同源不同性别节点并自动落位连线；重塑家谱单元创建向导（搜索、允许自回环开关、两位亲代自动配对配偶勾选、实时 `同代近亲 / 跨代结合 / 性转自交 / 因果闭环` 预览标签）并在检查器与右键菜单提供“生成性转形态”和“添加自回环”入口。
- **分身节点自由拖拽与反粘连冻结 (`InteractionController` / `EditorSessionState` / `SceneGeometryBuilder`)**：解除分身节点 `_pressedIsAlias` 拖拽拦截，支持任意自由拖拽并将自定义坐标编码保存至 `GraphCanvases.filterConfig`（无需升库 Schema，一键代际整理时自动重置）；拖动主节点时自动冻结关联未固定分身坐标，彻底消除“拖不动的分身”和“拖主节点时分身跟着跑”现象；导出器同步读取自定义分身坐标。
- **验证与构建**：新增 [`test/relation_editor/pedigree_gender_rules_test.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/test/relation_editor/pedigree_gender_rules_test.dart) 并扩充 `pedigree_analyzer_test.dart`、`pedigree_alias_planner_test.dart`、`scene_geometry_test.dart`、`interaction_controller_test.dart`、`relation_commands_test.dart`、`phase3_ui_layout_test.dart`；`dart format --output=none --set-exit-if-changed lib test`（329 文件 0 变更），`flutter analyze` 0 issues，全量 `flutter test` **351 / 351** 通过；clean-asset `flutter build windows --release`（38.7s）构建成功并同步至 `dist/windows/`（本次未重编 Android APK）。

### [2026-12-09] 阶段 AX：家族谱系生物学性别形状边框 & 关键人物多节点分身简图 (`PedigreeAliasPlanner`)
- **生物学性别形状边框 (`EditorNodeViewMode.pedigree` 68×68)**：家族谱系模式默认启用以节点为中心的 68×68 生物学性别框（`□` 男、`○` 女、`◇` 其他），内嵌裁剪头像并在图形下方展示高对比角色名胶囊；Canvas 渲染（`RelationCanvasPainter`）与 SVG 导出（`SceneExporter`）样式一致。
- **关键人物自动分身规划与布局槽位预留 (`PedigreeAliasPlanner` / `FamilyPedigreeLayoutEngine`)**：新增纯 Dart 规划器 `PedigreeAliasPlanner`（Schema 保持 v17 不变），自动在**跨代结合（同排重用代际锚点并合并子代树干）**、**多配偶/Secondary 近亲/高扇出 Hub**、**血缘回环**三类易乱连线场景生成关键人物分身节点；`FamilyPedigreeLayoutEngine` 为分身生成虚拟槽位避免与主图卡片叠压。
- **分身视觉辨识度与交互控制 (`EditorSessionState` / `ContextInspectorPanel` / `InteractionController`)**：被拆分的主节点渲染双层实线外框 + 实心编号徽章 `①`，分身节点渲染虚线外框 + 浅色内底 + 空心编号徽章 `①`，选中或悬停任一实体时绘制临时虚线身份回响弧线指向其余分身；支持点击选中/连线联动、拒绝拖拽分身误移远端主节点，并在检查器提供“**关键人物分身简图**”开关、单节点“拆出分身简化连线 / 取消强制分身”以及 `□ / ○ / ◇ / ◌①` 图例。
- **验证与构建**：新增 [`test/relation_editor/pedigree_alias_planner_test.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/test/relation_editor/pedigree_alias_planner_test.dart) 并扩充 `family_pedigree_layout_test.dart`、`scene_geometry_test.dart`、`phase4_export_test.dart`、`phase3_ui_layout_test.dart`；`dart format --output=none --set-exit-if-changed lib test`（327 文件 0 变更），`flutter analyze` 0 issues，全量 `flutter test` **339 / 339** 通过；clean-asset `flutter build windows --release`（42.1s）构建成功并同步至 `dist/windows/`（本次未重编 Android APK）。

### [2026-12-09] 阶段 AW：关系图选线高亮可读性修复 & 家族谱系复杂血缘（近亲/跨代/多配偶/回环）全链路升级
- **选线与家族组高亮可读性重构 (`RelationStyleHelper` / `RelationCanvasPainter`)**：取消选中态整条压扁为 `AppColors.brand` 紫色的做法，保留关系本身语义色并按明暗主题做高对比提亮/压暗；`drawGlow` 升级“外柔光 + 内白描边”，选中徽章改为语义实底与高对比文字/边框；画布绘制拆分为非选中底层与选中顶层两遍绘制，交叉处清晰可读。
- **拓扑与近亲/跨代分析引擎 (`PedigreeAnalyzer`)**：新增纯 Dart 确定性分析器——Kahn 拓扑 + 环路打断、精确祖先集合交集计算、`baseGen` 期预先分离直系与跨代配偶避免代际坍塌或发散；准确区分标准结合、同代近亲（兄妹/表堂亲并定位最近共同祖先）、跨代结合（父女/叔侄/祖孙）、血缘回环与未定向亲子边。
- **教科书级常规谱系 + 低交叉复杂谱系布局与走线**：升级 `FamilyPedigreeLayoutEngine`（连通分量横向隔离、多配偶 Hub 居中排列、4 轮双向重心扫描、同代/跨代加权及 PAV 无重叠单调解算）；升级 `SceneGeometryBuilder` / `RelationCanvasPainter` / `SceneExporter`（相邻配偶中点直落子代树干并隐藏冗余 `'配偶'` 徽章；同代近亲渲染双横线 `=` + 双层菱形汇合点 + `'近亲'` 标；跨代父母/配偶经无遮挡垂直侧走廊旁路虚线连接，零穿卡；非相邻同代配偶自动桥接越过中间卡片；血缘回环孤立标注）；检查器新增“谱系结构诊断”与四色图例并支持一键跳转修复问题边。
- **验证与构建**：新增 [`test/relation_editor/pedigree_analyzer_test.dart`](file:///C:/Users/IceLolly/Music/idea/oc_manager/test/relation_editor/pedigree_analyzer_test.dart) 并扩充 `relation_style_helper_test.dart`、`family_pedigree_layout_test.dart`、`scene_geometry_test.dart`；`dart format --output=none --set-exit-if-changed lib test` 325 文件 0 变更，`flutter analyze` 0 issues，全量 `flutter test` **333 / 333** 通过；clean-asset `flutter build windows --release`（39.6s）构建成功并同步至 `dist/windows/`（本次未重编 Android APK）。

### [2026-12-09] 阶段 AV：人物关系图与家族谱系图彻底分离 (`Schema v17` · 双模式工作台 & 代际排布引擎)
- **Schema v17 与 `.ocpkg` 双类画布支持**：`GraphCanvases` 新增 `canvasType`（`'relation'` | `'family'`），`AppDatabase` 升至 v17 并实现 v16→v17 安全加列迁移；`CanvasDao`、`GraphDocumentLoader`、`GraphRepository` 与 `.ocpkg` 导入导出均支持按类型隔离默认画布、复制与删除校验。
- **双模式隔离与独立入口 (`/world/:worldId/graph` vs `/world/:worldId/family-tree`)**：新增 `GraphWorkspaceMode`（关系图屏蔽亲子连线专注羁绊网，家族谱系图聚焦父母/配偶/子女，底层共享 `Relations` 表）；主壳顶栏、紧凑菜单、命令面板与编辑器顶栏/检查器均接入“家族谱系图”直达入口与一键互跳。
- **代际谱系排布、防穿卡干支线与快捷家族操作**：新建 `FamilyPedigreeLayoutEngine` 实现首次打开自动代际分层、一键代际整理及防碰撞相对定位；`SceneGeometryBuilder` 为家谱模式自动聚合未分组单向亲子边，提供多走廊防穿卡评分与徽章避让；Canvas/SVG 同步升级配偶双线婚姻条、父母锚环、菱形汇合点与方向徽章；检查器接入对称居中排版及“添加父母 / 添加配偶 / 添加子女”快捷操作；清理旧资源缓存重新生成 `MaterialIcons-Regular.otf`（43,248 B）并刷新至 `dist/windows/`。
- **验证与构建**：`dart format --output=none --set-exit-if-changed lib test` 323 文件 0 变更，`flutter analyze` 0 issues，`flutter test test/relation_editor` 64/64 通过，全量 `flutter test` **325 / 325** 通过；`flutter build windows --release`（38.5s）构建成功并覆盖 `dist/windows/`（本次未重编 Android APK）。

### [2026-12-06] 阶段 AU：Relation Studio 2.0 纯 Canvas 重构、正式入口切换与旧模块清理 (`RS-001 ~ RS-054`)
- **隔离内核与命令引擎 (`lib/features/relation_editor/`)**：构建 `GraphDocument` / `EditorSessionState` / `InteractionTransientState` 状态所有权、`ViewportController` 负坐标与锚点缩放、统一 `InteractionController` 指针状态机与事务型 `CommandEngine`（失败保护历史栈与 `WorldLockGuard` 只读守卫）。
- **统一场景几何与纯 Canvas 渲染**：实现 `SceneGeometryBuilder` / `SceneHitTester`（多边 lane、标签防碰撞、家谱正交干支线路由与真实曲线命中）、`RelationCanvasPainter`（纯自绘零重建、`standard`/`compact`/`pedigree` 三模式、`AvatarImageCache` LRU 头像缓存）与 `_RectSpatialGrid` + `updateMovedNodes` 增量拖拽优化（1000 节点 / 3000 边实测全量构图 `13–26ms`、增量拖拽 `4–10ms`、概览 LOD 绘制 `4–12ms`）。
- **UI 交互、导出与旧模块清理**：落地三栏桌面与移动端 Drawer/BottomSheet 布局、人物资源库、上下文检查器、可折叠小地图、多画布管理与筛选持久化、自动布局预览+单步撤销、最短路径高亮及 `SceneExporter` 统一 PNG/SVG 导出；将正式入口 `/world/:worldId/graph` 切换至 `RelationEditorPage`（`/graph-v2` 重定向兼容），迁出公共样式与分析模块后清理旧版 `lib/features/relation/`、`legacy_graph_readonly_page.dart`、`/graph-legacy` 与 9 份废弃旧 UI 测试。
- **验证与构建**：`dart format` 321 文件 0 变更，`flutter analyze` 0 issues，`flutter test test/relation_editor` 55/55 通过，全量 `flutter test` **315 / 315** 通过，`flutter build windows --release`（39.8s）与 `flutter build apk --release`（61.5s，67.8MB）双端构建均成功。

### [2026-12-06] 阶段 AT：全量架构加固与 TODO Next 阶段全面闭环 (REL-001, DATA-001~002, DOC-003, PERF-002, SEARCH-001, QA-003, DEP-001, UX-005, UX-007)
- **REL-001**：重写 Git 历史移除 `Output/` 下 5 个历史 `.apk`/`.exe` 二进制产物，`.git` pack 体积由 `71.85 MiB` 缩减至 `1.10 MiB`；`.gitignore` 新增构建产物拦截规则。
- **DATA-001**：新增 `lib/providers/trash/world_lore_trash_helper.dart`，修复世界观与单人物回收站恢复时丢失 `LoreEntities.parentId` 层级、`LoreRelations` 与 `LoreEntityRelations` 的隐患。
- **DATA-002**：升级 `.ocpkg` 至 manifest v2.0（新增 `oc_package_v2_importer.dart`），完整支持百科实体与层级/关系、多命名画布与布局、故事工坊作品/章节/分镜导出导入与 ID 重映射；设定集 HTML/Markdown 导出新增可选“世界观百科图鉴”章节。
- **DOC-003**：从 `vusiif/project-docs` 同步新版 `PROGRESS.md` 与 `ROADMAP.md`，统一全仓库版本号至 `v2.2.0+6`，清理 `README.md` 重复章节与过期数字，刷新 `STATUS.md` 与 `CLAUDE.md`。
- **PERF-002**：数据库升至 Schema v16，补充 31 个高频外键二级索引及 `graph_layouts` 画布级部分唯一约束，v15→v16 自动去重并通过 `EXPLAIN QUERY PLAN` 验证。
- **SEARCH-001**：重构 `CharacterDao.searchCharactersDeep` 为索引化 SQL `JOIN` 消除全表拉取与参数上限，`LIKE` 通配符严格转义，新增 `GlobalSearchService` 接入 `SearchPage` 统一检索人物/百科/编年史/故事场景。
- **QA-003**：`.github/workflows/ci.yml` 新增 `dart format` 门禁及 Windows/Android 发布构建 job，迁移测试消除宿主 `USERPROFILE` 依赖改为确定性 v1→v16 夹具测试。
- **DEP-001**：移除已 EOL 的 `sqlite3_flutter_libs` 直连 `sqlite3: ^3.0.0`；新增 `WorldLockGuard` 与 `WorldDetailPage` 只读锁定提示条及一键解锁闭环。
- **UX-005 & UX-007**：`WorldDetailPage` 卡片流虚拟化、`WorldTableView` 50 条分页、千级数据压测基准（`test/large_dataset_performance_test.dart`）；核心组件与搜索页补充 `Semantics`、焦点轮廓与 2.0x 大字号防溢出（`test/accessibility_test.dart`）。

### [2026-11-20] 阶段 AS：全库巨型单体源文件瘦身与高内聚组件化重构 (Codebase Slimming & Modularization)
- **重构原则与架构安全**：
  - 遵循“纯提取无损重构（Extract-Only Refactoring）”，不破坏任何已有逻辑、SQL 事务或界面行为；
  - 运用 Barrel Export 与向后兼容别名，保持对外调用 100% 透明无感；
- **核心文件瘦身数据与成果**：
  1. **`consistency_rules.dart` (1,335 行 -> 12 行，瘦身 99%)**：抽离至 `lib/core/consistency/rules/`（6 个规则独立拆分：完整性、图文关联、人物关系、生卒年死后矛盾、故事出场矛盾、百科双链等）；
  2. **`revision_history_dialog.dart` (2,429 行 -> 475 行，瘦身 80%)**：抽离至 `lib/features/world/revision/`（提取 5 个独立组件：人物预览工作区、词条预览工作区、事件预览工作区、选择性恢复弹窗、差异对比徽章）；
  3. **`lore_entity_detail_dialog.dart` (1,865 行 -> 378 行，瘦身 80%)**：抽离至 `lib/features/world/lore_details/`（提取 6 个独立卡片组件：专有属性、下级空间、人物流、实体外交关系网、顶栏徽章与添加关系弹窗）；
  4. **`character_detail_page.dart` (1,888 行 -> 563 行，瘦身 70%)**：抽离至 `lib/features/character/`（提取 3 个独立业务卡片：属性雷达图 `CharacterStatsSection`、百科归属 `CharacterLoreSection`、人物关系与分组选择器 `CharacterRelationSection` / `CharacterGroupSelector`）；
  5. **`booklet_export_service.dart` (1,202 行 -> 145 行，瘦身 88%)**：抽离至 `lib/core/export/booklet/`（提取 CSS 模板、SVG 雷达图生成器、通用文件辅助函数、HTML 导出生成器、Markdown ZIP 打包器）；
  6. **`story_workbench_page.dart` (1,174 行 -> 341 行，瘦身 71%)**：抽离出 `story_chapter_outline_panel.dart`（章节分卷大纲树与操作）与 `story_scene_flow_panel.dart`（分镜场景流时间线卡片）；
  7. **`relation_graph_page.dart` (3,641 行 -> 2,591 行，瘦身 29%)**：抽离出 `relation_graph_painters.dart`（`RelationPainter` 关系连线、`GridPainter`、`ConnectingLinePainter`、`calculateRelationLabelCenters`）与 `relation_graph_node.dart`（`DraggableNode`、`RelationSidebarItem`、`buildGenderShape`）；
- **全量回归验证**：
  - `flutter analyze` 保持 **0 issues found**；
  - `flutter test` **210 / 210 项 100% 全部通过 (Pass)**。

### [2026-11-20] 阶段 AR：HISTORY-004 其他实体历史（百科词条与编年史大事件）全字段快照与选择性恢复闭环
- **实体快照模型扩展与历史表架构复用**：
  - 复用已有的 `EntityRevisions` 历史表与 `RevisionDao`，保持 **Schema v15**，无需升级数据库 Schema，100% 向前兼容；
  - **`LoreSnapshot` 百科实体快照模型 (`lib/core/history/models/lore_snapshot.dart`)**：
    - 支持地点、组织势力、物品装备、种族生物、能力体系等全部百科分类；
    - 完整捕获实体名称、类别、简要梗概、长篇正文设定、封面图片、上级父节点、自定义专有扩展属性字典（如装备品阶/代价、种族寿命、能力反噬等）、标签体系、快照时间戳与重要里程碑星级标记 ⭐；
    - 支持 JSON 序列化、反序列化，并完全兼容早期仅存正文文本的历史遗留记录；
  - **`EventSnapshot` 编年史大事件快照模型 (`lib/core/history/models/event_snapshot.dart`)**：
    - 完整捕获纪元年份、大事件标题、详细描述正文、事件分类、重要度星级与关联角色等信息；
- **差异比对与选择性安全恢复引擎**：
  - **`LoreRevisionDiffEngine` 与 `LoreDiffResult` (`lib/core/history/diff/lore_revision_diff.dart`)**：
    - 支持基本信息（名称、分类、封面、上级节点）新旧值比对；
    - 梗概与专有扩展属性键值增删改标注；
    - 标签体系增删 Chips 标注；
    - 百科正文调用 `TextDiffUtil.computeLineDiff` 进行长文本 LCS 逐行差异分析与红绿高亮；
    - 提供 `countAffectedFields()` 供创作者直观预知影响范围；
  - **`LoreSelectiveRestoreOptions` 与选择性安全恢复 (`RevisionActions.restoreLoreSelective`)**：
    - 创作者可自由勾选恢复正文、梗概、基本信息、专有属性、标签体系中的任意部分；
    - 恢复前**强制自动创建 `restore_backup` 归档快照**，绝不丢失当前未保存状态；
    - 严格保持世界观隔离与外键关联安全；
  - **`EventRevisionDiffEngine` 与大事件安全恢复 (`RevisionActions.restoreEvent`)**：
    - 比较年份、标题、分类、星级及长篇描述差异，恢复前同样自动创建归档快照；
- **通用版本历史工作台升级 (`RevisionHistoryDialog`)**：
  - 扩展支持 `lore: LoreEntity` 与 `event: TimelineEvent` 参数；
  - 当传入词条时，右侧工作区分栏渲染“词条差异 (Diff)”与“快照内容”专属选项卡，点击恢复弹出选择性恢复多选弹窗；
  - 当传入大事件时，右侧渲染“事件差异 (Diff)”专属选项卡，点击恢复触发二次确认与快速回滚；
- **UI 交互与历史记录点接入**：
  - **百科条目详情与编辑 (`LoreEntityDetailDialog` & `LoreEntityDialog`)**：
    - 详情对话框顶栏提供“版本历史与快照恢复”入口；
    - 编辑条目保存时，自动比对内容变动并异步调用 `recordLoreSnapshot` 保存版本；
  - **编年史大事件与人物生平 (`ChroniclePage` & `CharacterTimelineSection`)**：
    - 事件卡片提供版本历史入口；
    - 编辑保存事件时，自动调用 `recordEventSnapshot` 留痕；
- **全自动化测试套件扩充**：
  - 新增全量测试套件 [`test/other_entities_revision_history_test.dart`](file:///c:/Users/IceLolly/Music/idea/oc_manager/test/other_entities_revision_history_test.dart)（覆盖 LoreSnapshot 序列化与旧版兼容、多维 Diff 计算、快照记录与里程碑防修剪淘汰、选择性恢复与恢复前安全归档、EventSnapshot 差异与回滚、UI 弹窗集成等 6 项测试全部通过）；
  - 全工程测试总数达 **210 / 210 项全部通过**，`flutter analyze` 保持 **0 issues found**。

### [2026-11-20] 阶段 AQ：STORY-004 故事线时间检查 全面闭环
- **故事分镜与编年时序一致性规则 (`StoryTimelineConsistencyRule`)**：
  - 稳定规则 ID 为 `RULE_STORY_TIMELINE`，归类于 `IssueCategory.story`（故事分镜时序，配备 `Icons.movie_creation_outlined`），默认级别 `IssueSeverity.warning`；
  - **1. 场景叙事时序与故事内时间倒错检查**：
    - 同一作品内场景按“分卷章节排序 -> 场景分镜序号”编排大纲顺序；
    - 若排在后面的分镜标注时间早于前序场景，报告 `IssueSeverity.warning`（分镜场景时序发生倒错）；
    - **合法倒叙/插叙智能豁免**：若场景标题、摘要、内容或章节名称包含“回忆、倒叙、插叙、昔日、当年、往昔、前尘、闪回、追忆、序曲、flashback、prelude、prologue”等关键词，自动放行不予报警；
  - **2. 角色死后与出生前年代出场矛盾诊断**：
    - 结合编年史中角色的确凿出生与逝世纪元年份；
    - 若场景标注时间晚于角色逝世年份，且出场名单（或 POV 视点人物）包含该角色，报告 `IssueSeverity.error`（角色于逝世后年代在场景中登场）；
    - **合法亡魂/托梦/英灵智能豁免**：若场景氛围或要点包含“亡魂、英灵、幽灵、托梦、幻象、幻影、残魂、追忆、回忆、重塑、复活、重生、死后、冥界”，自动放行不予报警；
    - 若场景标注时间早于角色出生年份，且出场名单包含该角色，报告 `IssueSeverity.error`（角色于出生前年代在场景中登场，支持“前世/前尘/起源/预言”豁免）；
    - 针对单角色定向检查模式（`checkCharacter`），自动定向过滤只针对该角色进行生卒年诊断；
  - **3. 场景提及世界编年史事件的时间锚点比对**：
    - 当分镜场景标题或内容引用世界编年史大事件（如 `[[苍穹裂隙战役]]` 或同名大事件）；
    - 自动比对分镜发生时间与该大事件记录年份，若存在冲突，报告 `IssueSeverity.warning`；
  - **4. 定稿章节中的空白分镜完整性排查**：
    - 当章节处于“已定稿”或“撰写中”状态，若场景未填写时间、地点、视点人物且无内容/摘要，报告 `IssueSeverity.info` 提示创作者补充设定；草稿章节不予打扰。
- **一致性架构集成与交互打通**：
  - `ConsistencyContext` 扩展只读强类型属性 `works`, `chapters`, `scenes`（默认空列表，100% 保持向前兼容）；
  - `ConsistencyCheckerEngine`：
    - `createDefaultRegistry()` 内置规则扩充至 6 条（新增 `StoryTimelineConsistencyRule`）；
    - `_buildContext` 自动异步加载世界观下的故事作品、章节与场景分镜；
  - `ConsistencyCheckerDialog`：
    - `_handleNavigate` 支持分类 `case 'story'`，点击一键跳转进入 `/world/:worldId/story` 故事工作台即时定位与修改。
- **DAO 批量检索能力扩充 (`StoryDao`)**：
  - 新增 `getChaptersByWorks(List<int> workIds)` 与 `getScenesByChapters(List<int> chapterIds)`，支持批量一次性加载。
- **全自动化测试套件扩充**：
  - 新增全量专项测试套件 [`test/story_timeline_consistency_test.dart`](file:///c:/Users/IceLolly/Music/idea/oc_manager/test/story_timeline_consistency_test.dart)（涵盖规则元数据、时序倒错诊断与回忆豁免、死后出场矛盾与亡魂豁免、出生前出场矛盾、编年史大事件冲突、定稿章节空白分镜排查、单角色模式定向过滤、引擎数据库集成测试等 9 项测试）；
  - 更新 `test/consistency_rule_engine_test.dart` 规则数量与注册过滤断言；
  - 全工程自动化测试总数达到 **204 / 204 项全部 100% 绿色通过**，`flutter analyze` 保持 **0 issues found**。

### [2026-11-20] 阶段 AP：STORY-003 人物出场记录与演职榜单 全面闭环
- **底层出场时序聚合引擎 (`StoryDao`)**：
  - **角色完整出场汇总 (`getCharacterAppearanceSummary`)**：
    - 针对指定角色动态检索其在世界观所有作品、分卷、章节与分镜场景中的出场轨迹；
    - 严格遵循多维叙事顺序（作品排序/创建时序 -> 分卷章节序号 -> 场景分镜序号）对场景严格排序，确保时序严密；
    - 汇总计算：出场总场景数（`totalScenes`）、覆盖章节数（`totalChapters`）、POV 视点场次（`totalPovScenes`）、分作品场景数映射字典；
    - 准确提取：**首次出场 (`firstAppearance`)** 与 **最近登场 (`lastAppearance`)** 的作品名称、章节标题、分镜标题、POV 标记与发生时间；
  - **作品演职角色榜单 (`getWorkCharacterCastStats`)**：
    - 统计指定作品下全部登场角色，按出场场景数倒序、POV 视点场次倒序、覆盖章节数倒序智能排行；
    - 提取每位演职成员的首次登场章节与分镜信息。
- **状态管理层集成 (`lib/providers/story_provider.dart`)**：
  - 导出 `characterAppearanceSummaryProvider` 与 `workCastStatsProvider`；
  - 在 `StoryActions` 执行场景创建、更新或删除时，自动化精确失效与重算相关缓存。
- **角色详情页故事线出场卡片 (`CharacterStoryAppearanceSection`)**：
  - 在 `CharacterDetailPage` 底部集成“故事线出场记录 (Story Appearances)”专属卡片；
  - **总览指标 Bar**：出场 X 场景、覆盖 Y 章节、POV 视点 Z 场；
  - **首末登场双卡片**：“首次登场”与“最近登场”独立卡片呈现，标明作品、分卷章节、场景名、POV 标识与时间节点；
  - **按作品分层轨迹**：Expandable 折叠面板展示该角色在各个作品下的场景清单与 POV/时间徽章；
  - **优雅空状态与跳转**：角色尚无出场时引导用户前往故事创作工作台，提供直达快捷按钮。
- **作品登场角色总览弹窗 (`StoryCastDialog`)**：
  - 在 `StoryWorkbenchPage` 顶部作品控制栏新增“作品登场角色表 (Cast Index)”入口；
  - 呈现作品登场角色的金银铜与序号排名徽章（#1 领衔主演等）；
  - 展示出场场次、覆盖章节数、POV 场次、首次登场定位；
  - 内置即时搜索框过滤角色名称，提供“查看角色档案”直达跳转。
- **验证结论**：新增全量专项测试套件 [`test/story_character_appearances_test.dart`](file:///c:/Users/IceLolly/Music/idea/oc_manager/test/story_character_appearances_test.dart)（5 项专项全流程测试 100% 通过），全工程自动化测试总数扩充至 **195 / 195 项全部 100% 绿灯通过**，`flutter analyze` 保持 **0 issues found**。

### [2026-11-20] 阶段 AO：STORY-001 作品与故事线 & STORY-002 章节与场景分镜 全面闭环
- **创作数据模型与底层架构 (STORY-001 & STORY-002 · `Schema v15`)**：
  - **作品与项目管理 (`StoryWorks`)**：`id`, `worldId`, `title`, `type`（小说/漫画/剧本/游戏企划/跑团模组/设定短篇）, `summary`, `status`（策划中/连载中/已完结/暂搁置）, `coverImagePath`, `sortOrder`, `createdAt`, `updatedAt`；
  - **分卷故事线与章节 (`StoryChapters`)**：`id`, `workId`, `arcName`（所属故事阶段/分卷名称，如“第一卷：风暴初临”、“支线番外”）, `title`, `summary`, `status`（大纲/撰写中/已定稿/待重构）, `sortOrder`, `wordCount`（预估/实际字数）, `createdAt`, `updatedAt`；
  - **场景分镜表 (`StoryScenes`)**：`id`, `chapterId`, `title`, `summary`, `content`（分镜要点/台词草稿）, `povCharacterId`（外键关联 `Characters.id`，标定视点人物）, `locationId`（外键关联 `LoreEntities.id`，关联世界百科地点）, `locationName`（发生地点名称）, `timelineTime`（发生时间节点）, `mood`（场景氛围基调/情感色彩）, `characterIds`（JSON 数组，出场角色群多选，天然支持 STORY-003 出场统计）, `sortOrder`, `createdAt`, `updatedAt`；
  - **数据安全与级联删除事务保护 (`StoryDao`)**：应用层删除作品级联清理所属所有章节与场景分镜，删除章节级联清理所有场景分镜，严格防止孤儿数据与外键约束报错；角色与百科地点实体受到绝对安全隔离保护。
- **全景故事创作工作台 (`StoryWorkbenchPage`)**：
  - **顶部作品切换栏**：实时切换当前世界观下的不同作品，动态呈现体裁 Badge、状态 Badge、以及包含章节数、场景数与总字数的高效聚合统计，提供“新建作品”、“编辑作品”、“删除作品”入口；
  - **左侧大纲与分卷故事线面板**：自动按 `arcName` 分卷折叠分组呈现，展示序号、章节标题、状态色块 Badge（大纲/撰写中/已定稿/待重构）、字数统计，支持一键“添加章节”与快捷编辑/删除；
  - **右侧场景分镜流与卡片排布**：
    - 章节信息条：分卷名称、章节序号、标题、大纲摘要倾斜引用框、以及“添加分镜场景”按钮；
    - 场景卡片流：展示场景序号、标题、氛围 Badge（如紧张压抑、史诗壮烈）、POV 视点人物头像与 POV 专属高亮、发生地点（绿标）、发生时间（时钟标）、场景概要提炼、分镜剧情推进要点；
    - **出场角色群栏 (Cast)**：展示出场角色头像群 Chips（标注 POV 标签），为后续角色出场频率与时序分析提供无损底层。
- **对话框组件与路由打通**：
  - `StoryWorkDialog`：支持封面图上传裁切（复用 `ImageStorageService` 本地沙盒）、作品标题、体裁下拉、创作状态、简介；
  - `StoryChapterDialog`：支持章节标题、分卷名称（带自动归组提示）、状态、预估字数、大纲摘要；
  - `StorySceneDialog`：支持标题、POV 人物下拉（同世界观角色动态拉取）、百科地点关联/自由文本地点、时间节点、氛围基调推荐 Chips、出场人物 FilterChips 多选、分镜剧情要点；
  - `lib/app.dart`：注册全局路由 `/world/:worldId/story`；
  - `WorldDetailPage`：顶栏动作区正式添加“故事创作与场景分镜”快捷图标入口（`Icons.movie_creation_outlined`）。
- **验证结论**：新增全量专项测试套件 [`test/story_workbench_test.dart`](file:///c:/Users/IceLolly/Music/idea/oc_manager/test/story_workbench_test.dart)（涵盖作品 CRUD 与世界观隔离、分卷分组与章节字数排序、场景 POV/地点/氛围/出场角色聚合解析、作品全量字数场景统计、级联删除安全保护、工作台 Widget 渲染、作品/章节/场景三弹窗表单交互 10 项全流程测试），全工程自动化测试总数扩充至 **190 / 190 项全部 100% 绿灯通过**，`flutter analyze` 保持 **0 issues found**。

### [2026-11-20] 阶段 AN：HISTORY-001 ~ HISTORY-003 人物设定版本历史与差异恢复 全面闭环
- **全量结构化人设快照模型与保留策略 (HISTORY-001 · `CharacterSnapshot` & `RevisionDao`)**：
  - 突破单一小传限制，构建包含基本信息（姓名、性别、年龄、立绘路径）、人设小传长文本、自定义扩展属性键值对（`customFields`）与标签体系（`tags`）的全套结构化快照模型；
  - 存储于 `EntityRevisions.content`（采用 `_snapshot_type: character_v1` JSON 序列化，零 Schema 破坏性迁移，旧版纯小传无缝向上兼容）；
  - 支持手动快照（`manual`）、自动保存（`auto`）与回滚备份（`restore_backup`）三维来源标记；
  - **重要里程碑标记 (⭐) 与保留策略**：支持一键将关键节点快照标记为里程碑；在触发 `maxRetain` 自动修剪时，里程碑快照受永久保护跳过淘汰，优先修剪普通记录。
- **全维度字段与长文本逐行差异对比引擎 (HISTORY-002 · `CharacterRevisionDiffEngine` & `TextDiffUtil`)**：
  - 基本信息比对：姓名、性别、年龄、立绘变更对照（原值 -> 新值）；
  - 扩展属性比对：键值对新增（绿色 `+新`）、删除（红色 `-删`）、修改（橙色 `改`）；
  - 标签体系比对：新增标签与移除标签 Chips 差异着色；
  - 小传长文本行级 Diff：基于 LCS 算法轻量化逐行对比，输出直观的绿色新增行、红色删除行与带行号未变行代码风格视图。
- **选择性安全恢复与回滚前自动归档 (HISTORY-003 · `SelectiveRestoreOptions` & `RevisionHistoryDialog`)**：
  - **选择性维度恢复**：创作者在恢复弹窗中可自由选择恢复小传正文、基本信息、自定义字段或标签体系，精确控制还原范围；
  - **回滚前自动归档备份**：在执行任何恢复前，系统强制自动为当前全量设定打下 `restore_backup` 安全快照，零数据丢失隐患；
  - **明确恢复边界**：人物现有的家庭/社交/组织关联与相册媒体绝对不被触碰破坏，事务性写入确保失败原子回滚；
  - **多端入口打通**：在 `CharacterDetailPage` 顶部更多菜单（`PopupMenuButton`）与 `CharacterDescriptionSection` 中均可直接呼出设定版本历史工作台。
- **验证结论**：新增全量测试套件 [`test/character_revision_history_test.dart`](file:///c:/Users/IceLolly/Music/idea/oc_manager/test/character_revision_history_test.dart)（涵盖结构化快照、里程碑修剪保护、全字段差异对比、选择性恢复与回滚前自动归档、UI 选项卡与恢复弹窗交互），连同原有 `test/revision_history_test.dart` 全部通过，全工程自动化测试达到 **180 / 180 项全部 100% 绿灯通过**，`flutter analyze` 保持 **0 issues found**。

### [2026-11-20] 阶段 AM：LORE-005 种族与生物设定 & LORE-006 能力与规则体系 全面闭环
- **底层关系网络全面映射 (`LoreEntities` + `LoreRelations` + `LoreEntityRelations`)**：
  - 充分复用 Schema v14 通用关系模型，无需任何数据库破坏性重构与数据迁移风险：
    - `LoreEntities.parentId` 天然承载种族的“母种族 / 衍生亚种分支”与能力的“基础体系 / 进阶法系禁咒”技能树层级；
    - `LoreRelations` 强类型关联承载角色的种族血脉归属（纯血统、混血后裔、先祖始祖等）与能力掌握境界（创造宗师、大成巅峰、核心修习、血脉传承等）；
    - `LoreEntityRelations` 承载种族的发源故土/栖息地关联（如高等精灵起源于奎尔萨拉斯）、种族宿敌同盟关系、以及能力与法宝装备的载体附魔、属性相生相克（如寒冰禁咒附魔于极冰法杖、冰火属性相克）。
- **专属结构化模板与属性编辑器 (`LoreEntityDialog`)**：
  - 种族词条专属模板：种族类别、平均寿命、生理外貌特征、生活习性、社会文化、信仰崇拜，图片上传提示自适应“种族特征/图鉴”；
  - 能力词条专属模板：能力分类、威能阶位、生效方式、前置修行条件、反噬代价限制，图片上传提示自适应“符文法阵/技能图鉴”；
  - 上级关联提示语自适应“所属起源母种族 / 祖族分支”与“所属前置基础体系 / 进阶法系”。
- **详情页专属卡片、特色徽章与始祖/宗师置顶 (`LoreEntityDetailDialog`)**：
  - **种族特色徽章与卡片**：琥珀色形态分类 Badge、寿命 Badge（`寿命: 2000-3000年`）、青绿色生理与外貌特征卡片、琥珀色生活习性与信仰崇拜卡片；
  - **能力特色徽章与卡片**：紫色威能阶位 Badge（如天灾禁咒）、派系体系 Badge、紫色生效方式与威能表现卡片、深红色修习前置与反噬代价限制卡片；
  - **始祖与宗师置顶排序**：`_isLeaderOrOwnerRole` 智能识别“始祖/先祖/纯血/宗师/大成/巅峰”，置顶排序并配备专属徽章；添加成员与添加实体关系弹窗自适应提供专属快捷职务与关系类型；
  - **下级与成员文案自适应**：下属分支自适应为“衍生亚种 / 枝族分支”与“进阶法系 / 衍生体系”，成员文案自适应为“族系角色与血脉成员”与“创造宗师与修习掌握者”。
- **角色详情页与知识网络多维联动 (`CharacterDetailPage` & `knowledge_network_provider.dart`)**：
  - `CharacterDetailPage` 中设定归属卡片全面涵盖“所属势力与地点归属 / 随身装备 / 种族与能力”，支持一键为角色配置种族血脉与修得能力；
  - `knowledge_network_provider.dart` 中将角色与种族映射为从属关系（membership）、与能力映射为持有关系（ownership），百科实体相互关系中种族映射为栖息地缘（residence）、能力映射为附魔载体（ownership），层级连线自适应为“衍生亚种”与“进阶体系”。
- **验证结论**：新增全量专项测试套件 [`test/lore_race_and_ability_test.dart`](file:///c:/Users/IceLolly/Music/idea/oc_manager/test/lore_race_and_ability_test.dart)（6 项全流程测试 100% 绿灯通过），全工程自动化测试总数扩充至 **176 / 176 项全部 100% 绿灯通过**，`flutter analyze` 保持 **0 issues found**。

### [2026-11-20] 阶段 AL：LORE-007 知识网络视图 (Knowledge Network View) 全景闭环
- **全域知识网络统一拓扑模型 (`knowledge_network_models.dart` & `knowledge_network_provider.dart`)**：
  - 整合八类实体节点（人物、地点、组织、物品、种族、能力、事件、其他）与七类多维关联边（社交关系、组织职务/从属、地理常驻/出身、装备持有/锻造、势力外交、空间层级、大事记参与）；
  - 采用统一 ID 前缀命名空间隔离策略（`c_` 角色、`l_` 百科、`e_` 历史事件），彻底杜绝跨数据表整型主键冲突；
  - 自动汇聚计算各实体度数（Degree），建立完备的邻接索引与多维过滤能力（按实体类型、关联类型、关键字搜索与聚焦网络 Ego-network）。
- **向心力导向与星系排布算法引擎 (`knowledge_network_layout_engine.dart`)**：
  - `galaxy`（星系向心同心圆排布）：内核心环排布势力组织与顶级地点，中环环绕关键人物，外层轨道分布武器法宝、种族特征与编年史大事件；
  - `force`（力导向物理弹簧模拟）：基于库仑斥力 + 胡克引力 + 向心力 + 温度退火冷却算法，实现图谱自然聚类防重叠；
  - `radial`（环形度数排布）：按实体度数高低顺次排布。
- **高性能 Canvas 绘制器 (`knowledge_network_painter.dart`)**：
  - **视口裁剪保护 (Viewport Culling)**：根据当前可视矩形自动剔除视口外连线与标签，极大降低大图谱 GPU 负担；
  - **LOD (Level of Detail) 视口保护**：缩放比例小于 0.45 时智能隐藏连线文本测量排版，维持高帧率平滑缩放；
  - **视觉层次分明**：空间层级虚线指示、方向性连线箭头、关系标签药丸胶囊、星系轨道辅助线底衬与聚焦光晕外发光。
- **全景工作台 UI 与交互 (`knowledge_network_page.dart`)**：
  - `InteractiveViewer` 支持 0.15x ~ 2.5x 平滑平移与缩放，节点支持手势任意拖拽重排与双击快捷聚焦；
  - 顶部浮动工具栏：世界观徽标、实时搜索框、排布模式切换、视口一键重置居中、维度过滤配置弹窗（节点类型与边类型 Chip 启停）；
  - 右侧/底部实体检视卡片（Inspector Card）：点击节点即时展开，展示详细信息、关联脉络列表（支持点击跳转邻接节点）、一键聚焦/取消聚焦、直达详情卡片（角色详情页 / 百科实体详情弹窗）。
- **路由注册与系统入口挂载 (`app.dart`, `world_detail_page.dart`, `lore_encyclopedia_page.dart`)**：
  - GoRouter 注册 `/world/:worldId/knowledge-network`；
  - 世界观详情页顶栏增加知识网络快捷入口（`Icons.hub_outlined`）；
  - 世界百科大厅顶栏增加“知识网络”入口按钮。
- **验证结论**：新增全量测试套件 [`test/knowledge_network_test.dart`](file:///c:/Users/IceLolly/Music/idea/oc_manager/test/knowledge_network_test.dart)（涵盖图谱模型过滤、Ego-network 聚焦提取、算法排布、Painter LOD 与视口裁剪、Provider 数据聚合与 Widget 工作台交互），全工程自动化测试达到 **170 / 170 项全部 100% 绿灯通过**，`flutter analyze` 保持 **No issues found!**。

### [2026-11-05] 阶段 AK：LORE-004 物品与装备管理闭环
- **底层模型复用与高扩展设计 (`LoreEntities` + `LoreRelations` + `LoreEntityRelations`)**：
  - 充分利用现有 Schema v14 的通用关系模型，无痛实现物品与装备系统：
    - `LoreRelations`：记录角色与物品的稳定关联（如“持有者”、“制造锻造者”、“初代佩戴者”、“守护使者”等）；
    - `LoreEntityRelations`：记录物品与百科其他实体的地缘与归属（如物品【存放于/封印地】某地点、物品【归属于/宗派圣物】某组织、物品之间【共鸣套装/羁绊】或【克制对立】）；
  - 零表结构变更、零数据迁移风险，完全保证数据向后兼容。
- **物品结构化模板与专属属性 (`LoreEntityDialog`)**：
  - 在创建/编辑 `item` 词条时提供“填入装备预设”快捷按钮（一键预设：物品类别、品阶稀有度、持有状态、来源出处、特殊效果、使用代价）；
  - 图片上传提示语自适应切换为“装备立绘/图鉴”。
- **详情页专属卡片展示与职务排序 (`LoreEntityDetailDialog`)**：
  - **品阶与状态徽章**：顶部标题旁自动渲染宝石粉品阶 Badge（如“传说 (Legendary)”、“神话 (Mythic)”）与当前状态指示；
  - **特效与代价高亮卡片**：在正文前提供“装备特效与威能”专属粉色卡片以及“使用代价与限制”专属警告卡片；
  - **持有者高亮置顶**：通过 `_isLeaderOrOwnerRole` 将当前持有者/佩戴者/契约者自动置顶并赋予钻石高亮标识；添加角色时自适应推荐常用职务（当前持有者、制造锻造者、守护使者等）；
  - **地缘存放与归属组织**：关系区块自适应展示存放地点、归属派系或套装共鸣，支持一键快捷建立或解除关联。
- **角色详情页反向归属多维度展示 (`CharacterDetailPage`)**：
  - `_CharacterLoreSection` 升级为“所属势力与地点归属 / 随身装备”区块，直观展示角色身处的势力、常驻的地点以及所持有的武器/法宝；
  - 点击物品条目可直接呼出物品百科详情弹窗；支持在角色详情页直接为角色添加佩戴装备。
- **验证结论**：新增专项测试 [`test/lore_item_equipment_test.dart`](file:///c:/Users/IceLolly/Music/idea/oc_manager/test/lore_item_equipment_test.dart)（涵盖物品结构化属性、持有者/工匠关联、存放地/圣物归属/对立克制关系、详情弹窗渲染及角色详情页随身装备展示），全工程自动化测试达到 **163 / 163 项全部 100% 绿灯通过**，`flutter analyze` 保持 **No issues found!**。

### [2026-11-02] 阶段 AJ：LORE-003 组织与势力管理 MVP 闭环
- **底层 Schema v14 平滑演进与外交关系模型 (`LoreEntityRelations`)**：
  - 新建 `LoreEntityRelations` 实体间关系表（`id, worldId, fromLoreId, toLoreId, relationType, isBidirectional, note, createdAt`），天然支持组织与组织间的同盟、敌对、从属/附属、贸易伙伴、中立休战等外交关系；
  - `onUpgrade` 增量迁移 `if (from < 14) await m.createTable(loreEntityRelations);`，杜绝旧数据丢失；
  - 外键与级联安全保障：在 `LoreDao.deleteEntity` 与 `deleteEntitiesByWorld` 中同步级联清理所有相关实体间关系，彻底杜绝悬空引用与外键约束报错。
- **组织架构与成员职务体系 (`LoreDao` & `LoreProvider`)**：
  - **领袖识别与置顶排序**：在组织成员展示中内置 `_isLeaderRole`，将“领袖/会长/团长/首领/宗主/掌门/元首”等关键领导层置顶并配备尊荣徽章（主色高亮与王冠星标标识）；
  - **常用职务预设**：添加成员时提供快捷职务芯片（领袖、副会长、元老、军团长、核心骨干、正式成员、见习生、情报特工等），一键填入；
  - **双向归属打通**：在 `CharacterDetailPage` 中无缝集成 `_CharacterLoreSection`（所属势力与常驻地点展示区块），支持点击跳转对应百科详情及快捷关联/解除关联。
- **组织专属特征与外交关系交互 (`LoreEntityDialog` & `LoreEntityDetailDialog`)**：
  - **组织专属预设模板**：在编辑 `faction` 词条时提供“填入组织预设”快捷按钮（组织类别、核心宗旨、势力现状、组织规模），徽章上传提示自适应为“组织徽记/纹章”；
  - **顶部组织现状 Badge**：若组织配置了“势力现状”（如活跃繁荣、隐秘潜伏、全面开战等），在标题旁醒目呈现彩色状态指示芯片；
  - **核心宗旨/信条卡片**：如果组织拥有核心宗旨或信条，在摘要下方自动渲染特色引言卡片；
  - **势力外交关系工作流**：支持一键弹出外交关系建立弹窗（选择同世界观其他组织、设定关系类型、配置双向生效、输入外交条约/备注），并在词条页以彩色芯片（同盟-绿、敌对-红、从属-蓝、贸易-黄）直观呈现，支持点击无缝跳转与一键解除。
- **验证结论**：新增 `test/lore_faction_relation_test.dart`（覆盖 Schema v14 迁移、外交同盟/敌对双向与单向、级联删除安全、领袖排序、详情弹窗渲染及角色详情页归属卡片），全工程自动化测试达到 **160 / 160 项全部 100% 绿灯通过**，`flutter analyze` 保持 **No issues found!**。

### [2026-11-02] 阶段 AI：LORE-001 通用条目模型演进与 LORE-002 地点管理 MVP 闭环
- **底层 Schema v13 平滑升级与关联模型 (`LoreEntities` & `LoreRelations`)**：
  - `LoreEntities` 扩展可空自引用外键 `parentId`，天然支持国家 -> 地区 -> 城市 -> 建筑/遗迹等树形父子层级空间；
  - 新建 `LoreRelations` 稳定 ID 关联表（`worldId, loreId, characterId, role, createdAt`），将地点/组织与人物的弱文本关联升级为强类型外键索引；
  - `onUpgrade` 无损增量迁移，旧数据 `parentId` 保持 null 零破坏。
- **层级空间管理与环路安全防护 (`LoreDao`)**：
  - **子级空间查询与监听**：`getChildEntities` / `watchChildEntities` 支持下钻查询下辖地理空间；
  - **层级面包屑向上追溯**：`getAncestors` 沿 `parentId` 向上回溯至顶级根节点，内置 `visited` 集合彻底阻断循环嵌套死链；
  - **候选父级环路拦截算法 (`getAvailableParents`)**：编辑时自动计算并排除当前节点及其所有子孙后代节点，确保树状 DAG 拓扑无环性；
  - **删除脱钩与外键级联保护**：删除父节点时自动将下属子节点的 `parentId` 置空脱钩，删除角色/世界观时优先清理 `LoreRelations`，彻底杜绝 SQLite 787 外键冲突。
- **UI 与交互全链路打通 (`LoreEntityDialog` & `LoreEntityDetailDialog`)**：
  - **编辑弹窗上级空间选择**：创建或编辑地点/组织时，支持下拉选择其所属上级地理空间（如“所属国家/大区”），下拉选项动态过滤自身与后代；
  - **详情弹窗层级面包屑**：顶部呈现优雅可点击的面包屑导航（如 `洛丹伦王国 > 提瑞斯法林地 > 洛丹伦王城`），支持一键跨层级跳转；
  - **下属空间卡片流**：直观展示下辖子地点/分支机构（如王城下的“王宫大殿”），点击直达子实体详情；
  - **稳定关联人物与职务卡片**：展示常驻/统治/出生人物列表，包含头像 (`OcAvatar`)、姓名与职务胶囊（如“国王”、“成员”），支持一键呼出弹窗添加关联与移除关联。
- **验证结论**：新增 `test/lore_hierarchy_relation_test.dart`（5 项单测与 Widget 交互测试），全工程自动化测试达到 **156 / 156 项全部 100% 绿灯通过**，`flutter analyze` 保持 **No issues found!**。

### [2026-11-02] 阶段 AH：CONSIST-004 设定完整度检查与 CONSIST-005 检查结果工作台闭环
- **设定完整度与智能留白识别 (`CompletenessRule`)**：
  - **智能识别创作者有意留白 (`isIntentionalBlank`)**：自动识别带 `[留白]`、`【草稿】`、`(待定)`、`TBD`、`TODO`、`WIP`、`暂缺` 等显式标记的角色与百科条目，安全免检放行，严守 AGENTS.md 7.1“缺少信息不自动等同于矛盾”；
  - **空白孤岛角色诊断**：精准识别既无小传描述、也无任何社会关系纽带的孤岛角色（`completeness_isolated_empty`，`info` 级别）；
  - **角色人设小传空白**：已有社会关系网纽带但生平描述完全空白的角色，提醒丰富人物背景；
  - **意向立绘与头像追踪**：针对明确表达了立绘/约稿/插画意图但尚未配置头像与画廊切片的人物，精准生成视觉资产补充建议，杜绝对纯文字创作者造成视觉绑架；
  - **百科词条未明确分类与空内容**：自动诊断处于未分类（`uncategorized`/`default`）或正文摘要全空的图鉴条目。
- **只读工作台交互与规则启停 (`ConsistencyCheckerDialog` & `consistency_provider.dart`)**：
  - **忽略 (Ignore) 与标记已解决 (Resolve) 状态流转**：支持创作者一键将已知或暂不处理的条目放入已处理区，零源数据污染；
  - **自洽健康指数动态重算**：被忽略或标记解决的事项不再扣减自洽健康分，还原真实创作状态；
  - **待办与已处理分段切换 (`SegmentedButton`)**：支持随时在待办事项与已处理/已忽略事项之间切换与一键撤销恢复；
  - **规则配置抽屉 (`_showRuleConfigDialog` · CONSIST-006 雏形)**：支持实时勾选/停用 5 大内置诊断规则，响应式动态重新扫描。
- **验证结论**：新增 `test/consistency_completeness_test.dart`（6 项细分单测与 Widget 测试），全工程自动化测试达到 **151 / 151 项全部 100% 绿灯通过**，`flutter analyze` 保持 **No issues found!**。

### [2026-11-02] 阶段 AG：CONSIST-003 关系与引用一致性检查闭环
- **关系网结构完整性诊断 (`RelationIntegrityRule`)**：
  - **自环自关联排查**：检测 `fromCharacterId == toCharacterId` 的错误自环关系（`warning`）；
  - **失效幽灵关系排查**：检测端点角色在当前世界观已不复存在的孤儿关系（`error`）；
  - **成对重复冗余关系**：检测在同一方向或无向/双向意义上完全重复的 redundant 关系（`warning`）；
  - **孤立残留家谱分组**：当关系被标记为家谱/家族关系（`groupName` 包含家谱/家族/宗族/血亲），但角色在整个世界观中仅有单向孤立记录且无任何父母/子女/配偶双向印证时，触发温和提示（`info`）。
- **百科与 Wiki 双链跨界引用排查 (`WikiLinkIntegrityRule`)**：
  - **断裂双链诊断**：正文中出现的 `[[实体]]` 在当前世界观所有角色与词条中均无匹配时触发 `error`；
  - **跨世界观越界引用诊断**：当 `[[实体]]` 在当前世界观未命中，但在作者名下的其他世界观中存在同名实体时，智能识别并触发跨世界观越界警告（`warning`），提示可能存在世界观混淆或导入漏带。
- **验证结论**：新增 `test/consistency_relation_reference_test.dart`（5 项集成单测），全工程自动化测试达到 **145 / 145 项全部 100% 绿灯通过**，`flutter analyze` 保持 **No issues found!**。

### [2026-11-02] 阶段 AF：CONSIST-002 时间与年龄一致性检查闭环
- **纪元时间解析与模糊安全判定 (`TimelineDateParser`)**：
  - 提取独立工具 `TimelineDateParser`，精准识别正负纪元年份、公元前/BCE、星历年号等异构格式；
  - 自动识别“未知/不详/太古/远古/神话时代/???”等不可比较的留白词汇，安全返回 `isAmbiguous: true`，严格杜绝向创作者虚构报错。
- **生卒年与活动时序全维度交叉验证 (`TimelineLifespanRule`)**：
  - **生卒年逆序颠倒**：出生晚于逝世触发 `error`，列出生卒年切片并提供明确修改建议；
  - **逝世后生平事件**：触发 `warning`，智能放行追思、追封、冥诞、纪念与遗产类事件；
  - **出生前生平事件**：触发 `warning`，智能放行前尘、前世、先祖、起源与开天类前置背景事件；
  - **存活状态与死亡事件矛盾**：角色人设标记为正常存活，但在编年史中有确凿逝世事件时触发 `warning`；
  - **凡人超常寿命/跨度提示**：寿命或活动跨度 > 200 年且小传中缺少仙神/长生/不朽/吸血鬼/机械等超凡关键词时触发 `info` 友好提示。
- **验证结论**：新增 `test/consistency_timeline_age_test.dart`（9 项细分单测），全工程自动化测试达到 **140 / 140 项全部 100% 绿灯通过**，`flutter analyze` 保持 **No issues found!**。

### [2026-11-02] 阶段 AE：CONSIST-001 设定一致性检查规则引擎基础闭环
- **抽象规则契约与注册中心 (`ConsistencyRule` & `ConsistencyRuleRegistry`)**：
  - 定义标准高内聚抽象类 `ConsistencyRule`（规则稳定 ID、名称、说明、所属分类 `IssueCategory`、默认严重级 `IssueSeverity`、以及只读评估方法 `evaluate(context)`）；
  - `ConsistencyRuleRegistry` 负责内置规则集中管理与外部规则动态扩展，支持根据 `enabledRuleIds` 启停过滤；
  - 默认加载 5 大确定性规则：时间轴与生卒年时序 (`TimelineLifespanRule`)、关系网矛盾与自环 (`RelationIntegrityRule`)、维基双链断裂 (`WikiLinkIntegrityRule`)、多媒体资源丢失 (`MediaFileIntegrityRule`)、设定孤岛与空词条 (`CompletenessRule`)。
- **依据数据与修复建议全面升级 (`evidence` & `suggestion`)**：
  - 严格落实 AGENTS.md 7.1 原则：每条触发的 Issue 明确附带**触发依据数据切片**（如“未命中双链语法: [[xxx]]”、“出生: 2050, 逝世: 2010”）和**针对性修复建议**（如“核实生卒纪元年份”）；
  - 升级 `ConsistencyCheckerDialog`：单项卡片优雅呈现依据数据与建议，极大提升创作者纠错体感。
- **全量体检与单人物定向诊断双模调度**：
  - `ConsistencyCheckerEngine` 升级支持全世界观 `checkWorld` 与单角色极速定向检查 `checkCharacter`，自动根据作用域剪裁无关百科与外部关系网；
  - `consistency_provider.dart` 补齐 `characterConsistencyIssuesProvider` 响应流。
- **验证结论**：新增 `test/consistency_rule_engine_test.dart`（5 项单测与定向诊断测试），全工程自动化测试达到 **131 / 131 项全部 100% 绿灯通过**，`flutter analyze` 保持 **No issues found!**。

### [2026-11-02] 阶段 AD：GRAPH-005 关系图大画布导览与矢量导出 (Mini-map & SVG Export) 闭环
- **纯 Dart 实现 W3C 标准 SVG 矢量图谱导出器 (`GraphSvgExporter`)**：
  - 基于数学几何与标准 XML 字符串生成规范标准的矢量文件，零原生平台依赖；
  - 精确计算画布所有节点的外包矩形（Bounding Box），预留安全内边距（Padding）；
  - 完整呈现关系连线：单关系直接生成直线 `L` 路径，同节点对多重关系自适应计算垂直法向偏移，生成二次贝塞尔 `Q` 路径；
  - 关系箭头 Marker、双向关系线与胶囊药丸文本气泡；
  - 支持节点性别形状呈现（方形男、圆形女、菱形未知/其他），已故角色灰色渲染；
  - 严格 XML 特殊字符防注入转义（`&`, `<`, `>`, `"`, `'`），支持深色与浅色双背景主题。
- **悬浮全局导览小地图组件 (`GraphMinimap`)**：
  - 世界坐标到小地图等比投影算法，实时绘制所有角色节点与关系微缩拓扑；
  - 动态计算主画布逆矩阵（`Matrix4.inverted`），在小地图上精确绘制视口可见范围指示框（Viewport Box）；
  - 支持点击或拖动交互：反向计算目标世界坐标并触发 `onNavigate`，主画布视口瞬间居中对齐目标位置；
  - 响应式折叠/展开：支持一键将小地图收折为精致圆角浮动按钮，兼顾小屏与移动端可用性。
- **界面集成与双格式导出**：
  - `RelationGraphPage` 挂载 `GraphMinimap` 于右下角浮动层，与缩放视口双向联动；
  - AppBar 导出按钮升级为 `PopupMenuButton`，支持“导出为高清图片 (PNG)”与“导出为矢量图谱 (SVG)”。
- **验证结论**：新增 `test/graph_navigation_export_test.dart`（7 项单测与 Widget 测试），全工程自动化测试达到 **126 / 126 项全部 100% 绿灯通过**，`flutter analyze` 保持 **No issues found!**。

### [2026-11-02] 阶段 AC：GRAPH-002 关系图命令模式撤销与重做 (Undo & Redo) 闭环
- **命令模式全链路架构 (`GraphHistoryManager`)**：
  - 设计高内聚、零 Flutter Widget 耦合的命令模式架构，支持单节点移动 (`MoveNodeCommand`)、全量智能排版恢复 (`BatchMoveCommand`)、画布增删节点 (`AddNodeCommand` / `RemoveNodeCommand`)、关系创建/编辑/删除 (`CreateRelationCommand` / `BatchCreateRelationsCommand` / `UpdateRelationCommand` / `DeleteRelationCommand`)；
  - 关系回滚原生保留原始自增主键 `Relation.id`（`RelationActions.restore`），确保关联链路完整且不产生脏数据；
  - 严格隔离与安全边界：切换世界观（`didUpdateWidget`）或切换命名画布（`_switchToCanvas`）时，自动触发 `_historyManager.clear()`，彻底杜绝跨画布或跨世界观历史回滚污染。
- **双端无缝交互与桌面端全键盘支持**：
  - 顶部导航栏新增响应式 Undo / Redo 图标按钮，直观展示实时动作描述 Tooltip（如“撤销: 移动角色【V】(Ctrl+Z)”）与置灰禁用态；
  - `CallbackShortcuts` 全局绑定 `Ctrl+Z` / `Cmd+Z`（撤销）与 `Ctrl+Y` / `Ctrl+Shift+Z` / `Cmd+Shift+Z`（重做），智能感知文本编辑框焦点，杜绝输入法与小传编辑冲突。
- **验证结论**：新增 `test/graph_history_test.dart`（6 项命令回滚、栈容量与 Widget 界面测试），全工程自动化测试达到 **119 / 119 项全部 100% 绿灯通过**，`flutter analyze` 保持 **No issues found!**。

### [2026-11-02] 阶段 AB：GRAPH-001 关系图多命名画布管理 (Multiple Named Canvases) 闭环
- **底层 Schema v12 平滑升级与 DAO 封装 (`CanvasDao`)**：
  - 新建 `GraphCanvases` 表（`id, worldId, name, description, isDefault, viewportX, viewportY, zoomScale, filterConfig, createdAt, updatedAt`）；
  - `GraphLayouts` 表拓展 `canvasId` 可空外键关联；`onUpgrade` 针对现有数据库无损迁移，并在启动时自动为历史布局数据补全默认“主画布”；
  - `CanvasDao` 实现完整生命周期：`ensureDefaultCanvas`、`createCanvas`、`updateCanvas`、`setDefaultCanvas`、`duplicateCanvas`（完整克隆坐标与视口）、`deleteCanvas`（级联删除所属坐标并动态推举新默认画布）、`updateViewport`、`updateFilterConfig`。
- **全生命周期数据保护与回收站级联**：
  - `TrashProvider` 世界观软删除/还原完整纳入 `GraphCanvases` 与 `canvasId`；清空回收站时遵循拓扑依赖优先清 `graphLayouts` 与 `graphCanvases`，严守 SQLite 外键安全；
  - 画布删除严格限制在仅清理当前画布内排版坐标，角色与关系全局共享实体绝对完好不损。
- **UI 与交互全生命周期响应 (`RelationGraphPage`)**：
  - 顶部导航栏新增沉浸式画布胶囊选择器：直观显示当前画布名称及“默认”角标，下拉支持切换画布、新建画布、克隆当前画布、重命名、设为默认、删除画布；
  - 切换画布与拖拽/缩放结束（`onInteractionEnd`）时自动持久化平移/缩放视口与高级过滤配置，切换至新画布时平滑恢复专属视口与过滤器；
  - 避免 `dispose()` 生命周期触碰 unmounted Riverpod `ref`，实现视口/过滤配置常态化静默持久化。
- **验证结论**：新增 `test/graph_canvas_test.dart`（7 项 DAO 业务与 Widget 交互测试），全工程自动化测试达到 **113 / 113 项全部 100% 绿灯通过**，`flutter analyze` 保持 **No issues found!**。

### [2026-11-02] 阶段 AA：UX-001 全局命令面板 (Command Palette · Ctrl+K) 闭环
- **全局快捷键与跨端触控支持**：
  - Windows / macOS `Ctrl+K` / `Cmd+K` 全局无冲突呼出浮动面板；
  - `MainShell` 的 AppBar 新增触控图标按钮 `Icons.terminal_rounded`（提示“全局命令面板 (Ctrl+K)”），Android 端无物理键盘亦可一键触达。
- **全库实体模糊检索与加权排布 (`CommandPaletteService`)**：
  - 聚合 17 项系统命令（新建世界观/角色、编年史、关系图、百科、全景大盘、一致性检查、设定集导出、.ocpkg 导入导出、主题切换等）；
  - 动态深度检索：支持检索全库世界观、深度检索人物角色（姓名/描述/标签/自定义字段）、百科条目；
  - 空输入智能引导：空查询下默认呈现常用动作、现存世界观以及最近编辑的角色。
- **全键盘流畅交互 (`CommandPaletteDialog`)**：
  - 支持键盘上下键 (`↑↓`) 循环选择、回车 (`↵`) 执行、`Esc` 退出、输入防抖（150ms）、分类 Filter Chips（全部 / 命令 / 世界观 / 角色 / 词条）快速筛选。
- **全局状态联动 (`activeWorldIdProvider`)**：
  - 全局管理当前活跃世界观，命令面板执行命令时自动推导或引导选择世界观，选择世界观后自动联动主界面。
- **验证结论**：新增 `test/command_palette_test.dart`（5 项单测与 Widget 测试），全工程测试达到 **106 / 106 项全部 100% 绿灯通过**，`flutter analyze` 保持 **No issues found!**。

### [2026-11-02] 阶段 Z：全工程深度严苛代码审查与外键拓扑加固 (Second Deep Audit)
- **底层外键强校验与级联清理拓扑序 (ARC-02 & COR-02)**：
  - 在 `AppDatabase.migration.beforeOpen` 中显式执行 `PRAGMA foreign_keys = ON;`，确保底层 SQLite 外键检查百分之百强制生效；
  - 调整 `TrashProvider.deleteWorld` 中的清理顺序：将存在外键引用 `characters.id` 的 `TimelineEvents`、`GraphLayouts`、`LoreEntities`、`EntityRevisions` 提前至 `Characters` 之前清理，彻底根除物理/软删除时的 SQLite 787 外键冲突隐患。
- **沙盒扩展名白名单与恶意文件阻断 (SEC-02 & SEC-03)**：
  - 加固 `ImageStorageService`：`saveAvatarImage` 与 `saveGalleryImage` 增加扩展名白名单过滤（仅放行 `.png, .jpg, .jpeg, .webp, .gif, .bmp`），非图片后缀自动安全清洗为 `.jpg`；在 `resolveImageFile` 与 `tryResolveSync` 相对路径中补齐扩展名强校验；
  - 加固 `OcPackageService`：解压数据包媒体文件时强校验扩展名白名单，过滤掉非图片扩展名文件；将包清单中的 `appVersion: '1.5.0'` 同步为当前语义版本 `'1.8.0'`。
- **UI 导航上下文生命周期加固 (ROB-02)**：
  - 优化 `LoreEntityDetailDialog` 编辑词条回调：在 `navigator.pop()` 前锁定上层活跃路由上下文 `navigator.context`，杜绝使用已解挂 context 造成的组件树警告与时序异常。
- **验证结论**：新增测试用例，全工程自动化测试达到 **101 / 101 项全部 100% 绿灯通过**，`flutter analyze` 保持 **No issues found!**。

### [2026-11-02] 阶段 Y：P2-04 关系图高级分析与智能布局闭环 (Advanced Graph Analytics & Layouts)
- **最短关系路径求解器 (`RelationPathFinder`)**：基于 BFS 构建图拓扑，区分有向/双向边，实现任意角色间最短路径推演与 `RelationPathDialog` 联动；
- **智能排版引擎 (`GraphAutoLayoutEngine`)**：支持环形聚类 (Circular)、分层树形 (Hierarchical)、紧凑网格 (Grid) 三套自动排布算法；
- **排版坐标快照与一键撤销**：执行排版前内存快照保护，支持 SnackBar 一键撤销恢复；
- **画布视觉高亮与光晕联动**：最短路径连线加粗（3.5px）品牌色发光渲染，关联角色外圈光晕凸显，非关联节点与边自动淡化；右上角悬浮胶囊状态条一键清除。

### [2026-11-02] 阶段 X：全工程代码审查问题 6 项加固全部闭环
- **安全与架构加固 (SEC-01 & ARC-01)**：`ProjectBackupService` 增加路径穿越与 Zip 炸弹防护，动态读取 Schema v11；
- **数据完整性 (COR-01)**：`TrashProvider` 纳入百科与历史快照级联归档与还原；
- **查询下推优化 (PERF-01)**：`ConsistencyCheckerEngine` 消除画廊跨世界全表扫描；
- **异步安全与生命周期 (ROB-01 & RES-01)**：补齐 `await` 与 `mounted` 保护，显式释放 Controllers。

---

## 📋 3. 核心功能矩阵状态 (Feature Status)

- [x] **多世界观与人物视图 (World Hub & Views)**：首页显示最近内容与我的世界观；人物可用卡片、看板、表格查看
- [x] **六维属性与人设长图海报 (Radar & Posters)**：动态 3~8 维雷达图、4 套视觉海报无损导出
- [x] **专属画廊与色卡提取 (Gallery & Palette)**：差分立绘管理、Top 5 主题色 Hex 聚类提取
- [x] **关系图谱与外框几何算法 (Obsidian Canvas & Geometry)**：精确多边形相交切点、多重关系弧线、无损 PNG 导出
- [x] **关系图高级分析与智能布局 (Advanced Graph Analytics & Layouts)**：BFS 最短路径寻径、环形/分层/网格排版、一键撤销、画布高亮光晕
- [x] **纪元编年史与生平轴 (Chronicle & Timeline)**：6 大事件分类、生卒年关照、角色专属轨迹穿梭
- [x] **维基双链与反向引用 (Wiki Links & Backlinks)**：`[[角色]]` 与 `[[词条]]` 胶囊解析、反向引用上下文切片
- [x] **出版级单文件 HTML 设定集 (Booklet Export)**：脱机 Base64 内嵌、纯 SVG 雷达图、A4 打印优化、Markdown ZIP
- [x] **独立便携数据包 (`.ocpkg`)**：原子级沙盒暂存解压、三维冲突解决（renameCopy/overwrite/skip）、防 Zip 炸弹
- [x] **双轨备份与灾备恢复 (Dual-Track Backup)**：SQLite 原生 `VACUUM INTO` 快照、完整 ZIP 项目包、`.rollback_bak` 自动防灾还原点、路径穿越加固
- [x] **世界观全景百科库 (Lore Encyclopedia)**：地点/组织/种族/物品/能力/概念实体管理与 JSON 动态属性
- [x] **设定一致性检查规则引擎 (Consistency Rule Engine · CONSIST-001 & CONSIST-002)**：模块化确定性规则契约、规则注册与启停、时间与年龄全维度时序交叉检查、模糊纪元安全避让、依据数据切片与修复建议、全量与单人物定向诊断双模调度、五维逻辑诊断与健康指数大盘
- [x] **设定版本历史与快照恢复 (Revision History)**：幂等内容去重、时序滚动修剪、字数差值对比与安全回滚
- [x] **统一搜索 (Ctrl+K)**：一处搜索世界观、人物、词条、事件、故事与操作；名字认拼音，操作认拼音和英文；可只搜当前世界观
- [x] **关系图多命名画布管理 (Multiple Named Canvases · GRAPH-001)**：同一世界观多画布隔离、独立坐标/视口/过滤持久化、画布克隆、防灾级联删除保护与动态默认推举
- [x] **关系图命令模式撤销与重做 (Undo & Redo · GRAPH-002)**：移动/排版/增删节点/关系增删改全命令覆盖、主键保真原子回滚、切画布/切世界观历史隔离、快捷键与双端交互
- [x] **关系图全局导览小地图与 SVG 矢量导出 (Mini-map & SVG Export · GRAPH-005)**：（位于关系图编辑器）悬浮小地图微缩拓扑、视口范围指示框与点击居中导航、纯 Dart W3C 标准 SVG 矢量导出与双模式导出切换

---

## 🔍 4. 全工程代码审查问题追踪 (Review Issues Tracker)

| 编号 | 严重度 | 模块 | 问题描述 | 状态 |
| :--- | :---: | :--- | :--- | :--- | :---: |
| **SEC-01** | 🔴 高危 | `ProjectBackupService` | 项目完整备份恢复时缺失解压路径遍历（Path Traversal）与 Zip 炸弹防护 | **已修复 ✅** |
| **SEC-02** | 🟠 严重 | `ImageStorageService` | 相对路径缺少图片扩展名白名单校验，写入未对非常规后缀清洗过滤 | **已修复 ✅** |
| **SEC-03** | 🟠 严重 | `OcPackageService` | 解压数据包媒体文件时未校验扩展名白名单，存在恶意文件解压进沙盒风险 | **已修复 ✅** |
| **COR-01** | 🟠 严重 | `TrashProvider` | 世界观软删除/恢复未包含 `LoreEntities` 与 `EntityRevisions`，留有孤儿数据隐患 | **已修复 ✅** |
| **COR-02** | 🟠 严重 | `TrashProvider` | 删除世界观时删除 `Characters` 早于 `TimelineEvents`，在外键开启时导致 SQLite 787 报错 | **已修复 ✅** |
| **ARC-01** | 🟡 中度 | `ProjectBackupService` | 备份元数据 `schemaVersion: 9` 硬编码，未与当前 Schema v12 动态对齐 | **已修复 ✅** |
| **ARC-02** | 🟡 中度 | `AppDatabase` | SQLite 连接未在 `beforeOpen` 中显式设置 `PRAGMA foreign_keys = ON;` | **已修复 ✅** |
| **ARC-03** | 🔵 低度 | `OcPackageService` | 包清单导出时硬编码 `appVersion: 1.5.0`，存在版本漂移 | **已修复 ✅** |
| **PERF-01** | 🟡 中度 | `ConsistencyCheckerEngine` | 画廊立绘检查时全表扫描了全局所有世界观的画廊，未按当前世界观角色 ID 过滤 | **已修复 ✅** |
| **ROB-01** | 🔵 低度 | UI 异步回调 | `CharacterDetailPage` 与 `WorldListPage` 删除操作未加 `await`；部分弹窗异步后未检查 `mounted` | **已修复 ✅** |
| **ROB-02** | 🔵 低度 | `LoreEntityDetailDialog` | 弹窗在 `Navigator.pop(context)` 后使用已失活的 `context` 打开编辑弹窗 | **已修复 ✅** |
| **RES-01** | 🔵 低度 | `RelationGraphPage` | `_showAddRelationDialog` 局部 `TextEditingController` 弹窗关闭后未显式 `dispose()` | **已修复 ✅** |

---

## 🎯 5. 下一步行动建议 (Next Steps)

1. **真机试用 3.0 界面（UI-001）**：由维护者在手机与 Windows 上进行，先备份；发现的问题修完后再准备发版；
2. **发版准备**：建立 GitHub `release` 环境并试跑发版流程（RELEASE-001）、建立 `update-info` 分支与 `latest.json`（UPDATE-001）、从 v2.3.0 实机演练搬家与覆盖升级（MIGRATE-002、RELEASE-002）；
3. **对外文档（DOCS-001 阶段 C）**：五语 README、`docs/功能详解.md` 与截图改为 3.0 界面。

完整清单见 [`TODO.md`](TODO.md) 的「正式版（下一版本）」。
