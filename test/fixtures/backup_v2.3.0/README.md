# v2.3.0 完整项目包迁移样本（MIGRATE-002）

本目录保存由 **v2.3.0**（提交 `c1e7ab9`，Schema v17）真实备份代码导出的完整项目包样本及原始 SQL 基准，用于验证新版恢复 v2.3.0 备份时全量数据与媒体文件的完整性。

> 样本提交后不再改动；若后续测试失败，应优先排查新版恢复逻辑而非重新生成样本。

## 文件清单与 SHA-256

| 文件 | 大小 | SHA-256 |
| --- | --- | --- |
| `project.zip` | 16,680 bytes | `a70a4676747734dda153f0a54f777f7285873b81de9a7eb2965e2bde7f86d3c5` |
| `expected.json` | 57,373 bytes | `070e6678691acc5c7722a77d134bdc430bef379eed8b2ddaada3afc18604842d` |
| `generate_fixture.dart.txt` | — | 样本生成器源码（`.txt` 后缀避免被分析和格式化） |

## 样本覆盖内容

- 全部 **26 张应用数据表**，每张表至少 1 行，主键不连续且外键检查（`PRAGMA foreign_key_check`）无异常。
- **世界观（3 个活跃 + 1 个回收站）**：完整世界观、已锁定世界观、空世界观；另软删除 1 个含子数据的世界观进回收站。
- **人物（5 个活跃 + 1 个回收站）**：覆盖全部 4 种创作状态（`0`/`1`/`2`/`3`）、收藏、置顶、无头像、自定义性别、空字符串小传及 10,000+ 字长小传（含中/英/日文、表情符号、换行、单双引号、`[[链接]]`）；另软删除 1 个人物进回收站。
- **资料与能力**：覆盖全部 5 种字段类型（`text`、`number`、`long_text`、`select`、`multi_select`），含空字符串与 `null` 值；能力满值覆盖 `20` 与 `100`。
- **图片（9 张）**：涵盖头像、画廊、百科封面、故事封面，包含 `.png`、`.jpg`、`.webp` 三种格式，每张内容与 SHA-256 均互不相同，数据库内均为全小写相对路径。
- **关系与关系图**：包含单向、双向、带备注、`null` 备注及 `relationGroupId`；同时包含普通画布（`relation`）与家谱画布（`family`），含负数与小数坐标、非默认视口与筛选配置。
- **百科、时间线、故事、修改记录、设置**：覆盖 6 种百科分类、两层上下级、词条间关系与人物关联；世界大事与人物经历；作品、章节与多人物场景；人物/词条/事件修改记录各 1 条；深色主题、最近访问、默认资料项及矛盾检查规则设置。
- 已确认导出数据库内不含本机绝对路径及 `com.example.oc_manager`。

## 重新生成方式（仅作记录）

1. 在仓库外检出只读 `v2.3.0`（`c1e7ab9`）工作目录：
   ```powershell
   git worktree add --detach ../oc_manager_v230 v2.3.0
   ```
2. 进入该目录拉取依赖：
   ```powershell
   cd ../oc_manager_v230
   flutter pub get --enforce-lockfile
   ```
3. 将本目录的 `generate_fixture.dart.txt` 复制为 `../oc_manager_v230/test/generate_fixture_test.dart` 并执行：
   ```powershell
   flutter test test/generate_fixture_test.dart
   ```
4. 完成后移除旧版工作目录：
   ```powershell
   git worktree remove --force ../oc_manager_v230
   ```
