# OC Manager — Claude Code 项目约定与真实状态

> 详细协作规则以 [AGENTS.md](AGENTS.md) 为准，实时待办以 [TODO.md](TODO.md) 为准，最新会话进度以 [STATUS.md](STATUS.md) 为准。若本文档与源码冲突，一律以真实代码和测试为准。

## 当前基准
- **版本**：`v2.3.0+7`（已发布，3.0.0 开发中；`pubspec.yaml` / `installer.iss` / `README.md` 已对齐）
- **技术栈**：Flutter 3.50+ / Dart 3.14+、Riverpod 3.5+、Drift + `sqlite3` 3.x（**Schema v17**，26 张表 / 13 个 DAO / 31 个二级索引）、go_router 18.2+、`material_ui`（替代 `package:flutter/material.dart`）
- **目标平台**：Windows + Android（本地优先、私有沙盒存储）
- **代码仓库**：`https://github.com/vusiif/oc_manager`

## 核心模块速览
- **核心架构**：`lib/core/`（数据分析 `analytics/`、头像生成 `avatar/`、备份与恢复 `backup/`、一致性规则引擎 `consistency/`、常量与版本号 `constants/`、设计系统 `design/`（3.0 组件从 `design/ui/ui.dart` 引入）、出版设定集与 `.ocpkg` v2.0 导出 `export/`、版本快照与 Diff `history/`、业务服务 `services/`、图片沙盒 `storage/`、主题 `theme/`、检查更新 `update/`、通用工具 `util/`）
- **数据层**：`lib/data/database/`（`app_database.dart`、`tables/`、`daos/`）
- **状态层**：`lib/providers/`（Riverpod Providers 与事务动作，含 `trash/` 级联回收站处理器）
- **业务页面**：`lib/features/`（外壳 `main_shell.dart`、首页与页面跳转 `shell/`、人物 `character/`、世界观内的人物列表/关系/百科/时间线与各工具 `world/`、关系图编辑器 `relation_editor/`、故事 `story/`、统一搜索 `search/`、分组弹窗 `sidebar/`、`template/`、`tag/`、草稿与回收站 `trash/`、`settings/`、`update/`）

## 关键工程约定
1. **单文件瘦身**：保持高内聚低耦合，避免重新堆砌巨型单体 Widget/Service。
2. **数据安全**：写操作走事务；删除与恢复必须同步维护外键拓扑与关联表；禁止向 Git 提交 `Output/`、`.apk`、`.exe` 或本地 `.db`。
3. **跨平台体验**：桌面端右键/悬停/快捷键在窄屏（`< 760px`，关系图编辑器为 `< 720px`）必须具备长按或菜单替代入口。
4. **验证基线**：修改代码后执行 `dart format`、`flutter analyze`（要求 0 issues）和 `flutter test`；修改表结构后执行 `dart run build_runner build` 并补齐迁移测试。
