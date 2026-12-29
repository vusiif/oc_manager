import 'package:material_ui/material_ui.dart';
import 'package:oc_manager/core/design/ui/ui.dart';

/// Test-only "设计规范" (`spec-01`) page mirroring `specPage()` in
/// `prototype/ui-3.0.html`, used solely for Step 0 visual verification.
class SpecShowcasePage extends StatelessWidget {
  final bool animateStates;

  const SpecShowcasePage({super.key, this.animateStates = false});

  static const _colorSpecs = <(String, String, Color, Color, String)>[
    ('bg', '页面底色', Color(0xFFFFFFFF), Color(0xFF14161B), '#FFFFFF / #14161B'),
    (
      'card',
      '卡片、弹窗、菜单',
      Color(0xFFFFFFFF),
      Color(0xFF1B1E25),
      '#FFFFFF / #1B1E25',
    ),
    (
      'fill',
      '灰底：侧栏、次要按钮、分组块',
      Color(0xFFF0F2F5),
      Color(0xFF20242C),
      '#F0F2F5 / #20242C',
    ),
    ('ink', '正文', Color(0xFF111318), Color(0xFFECEEF2), '#111318 / #ECEEF2'),
    ('mute', '次要文字', Color(0xFF525866), Color(0xFFA9B0BE), '#525866 / #A9B0BE'),
    ('line', '分隔线', Color(0xFFE4E6EB), Color(0xFF2F343F), '#E4E6EB / #2F343F'),
    (
      'edge',
      '输入框边、关系图连线',
      Color(0xFF8E97AA),
      Color(0xFF6F788B),
      '#8E97AA / #6F788B',
    ),
    (
      'pri',
      '主按钮、选中标记',
      Color(0xFF3B66F5),
      Color(0xFF7E99FF),
      '#3B66F5 / #7E99FF',
    ),
    ('on', '主按钮上的字', Color(0xFFFFFFFF), Color(0xFF0B1020), '#FFFFFF / #0B1020'),
    (
      'link',
      '链接、当前导航',
      Color(0xFF2D54D8),
      Color(0xFFA6B8FF),
      '#2D54D8 / #A6B8FF',
    ),
    ('bad', '删除、出错', Color(0xFFB42318), Color(0xFFFF9A8F), '#B42318 / #FF9A8F'),
    ('warn', '提醒底色', Color(0xFFFFF3D6), Color(0xFF3A2F12), '#FFF3D6 / #3A2F12'),
    (
      'warnInk',
      '提醒文字',
      Color(0xFF5C4300),
      Color(0xFFFFE2A0),
      '#5C4300 / #FFE2A0',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final pad = context.uiPagePad;
    final isWide = context.isUiWide;

    return Scaffold(
      backgroundColor: c.bg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top header matching #head (minHeight 64, back + title + search)
          ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppUiSize.headerMinHeight,
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(pad - 12, 10, pad - 10, 10),
              child: Row(
                children: [
                  UiIconButton(
                    icon: UiIconName.back,
                    semanticLabel: '返回',
                    onPressed: () {},
                  ),
                  const SizedBox(width: AppUiSpace.s4),
                  Expanded(
                    child: Text(
                      '设计规范',
                      style: AppUiType.pageTitle(c),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  UiIconButton(
                    icon: UiIconName.search,
                    semanticLabel: '搜索',
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(pad, 8, pad, 48),
              child: Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1040),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildColorsSection(c),
                      const SizedBox(height: AppUiSpace.s32),
                      _buildTypeSection(c, isWide),
                      const SizedBox(height: AppUiSpace.s32),
                      _buildButtonsSection(c),
                      const SizedBox(height: AppUiSpace.s32),
                      _buildChipsAndTagsSection(c),
                      const SizedBox(height: AppUiSpace.s32),
                      _buildInputsSection(c),
                      const SizedBox(height: AppUiSpace.s32),
                      _buildIconsSection(c),
                      const SizedBox(height: AppUiSpace.s32),
                      _buildStatesSection(c),
                      const SizedBox(height: AppUiSpace.s32),
                      _buildWorldCoversSection(c),
                      const SizedBox(height: AppUiSpace.s32),
                      _buildRadiusAndSpacingSection(c),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildColorsSection(AppUiColors c) {
    return UiSection(
      title: '颜色',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _AutoGrid(
            minItemWidth: 192,
            crossSpacing: AppUiSpace.s14,
            mainSpacing: 18,
            children: [
              for (final (name, desc, light, dark, hex) in _colorSpecs)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 52,
                      decoration: BoxDecoration(
                        borderRadius: AppUiRadius.brButton,
                        border: Border.all(color: c.line),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: ColoredBox(
                              color: light,
                              child: const SizedBox.expand(),
                            ),
                          ),
                          Expanded(
                            child: ColoredBox(
                              color: dark,
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      name,
                      style: AppUiType.body(c, weight: FontWeight.w700),
                    ),
                    Text(desc, style: AppUiType.caption(c)),
                    Text(hex, style: AppUiType.caption(c, color: c.ink)),
                  ],
                ),
            ],
          ),
          const SizedBox(height: AppUiSpace.s14),
          Text(
            '左边浅色主题，右边深色主题。除了立绘、标签圆点和世界观封面，界面上不出现别的颜色。',
            style: AppUiType.caption(c),
          ),
        ],
      ),
    );
  }

  Widget _buildTypeSection(AppUiColors c, bool isWide) {
    final rows = <(String, TextStyle, String)>[
      ('人物、词条的大名字', AppUiType.heroName(c), '35 px，粗体 700，行高 1.15'),
      ('页面标题', AppUiType.pageTitle(c), '22 px，粗体 700，行高 1.3'),
      ('弹窗标题', AppUiType.dialogTitle(c), '19 px，粗体 700，行高 1.4'),
      ('小节标题', AppUiType.sectionTitle(c), '18 px，粗体 700，行高 1.4'),
      ('小传、正文', AppUiType.prose(c), '17 px，常规 400，行高 1.9'),
      ('一般文字、按钮', AppUiType.body(c), '15 px，常规 400，行高 1.6'),
      ('说明、标签', AppUiType.caption(c, color: c.ink), '13 px，常规 400，行高 1.6'),
    ];

    return UiSection(
      title: '文字',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (label, style, meta) in rows)
            Container(
              padding: const EdgeInsets.symmetric(vertical: AppUiSpace.s14),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.line)),
              ),
              child: isWide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(child: Text(label, style: style)),
                        const SizedBox(width: 20),
                        Text(meta, style: AppUiType.caption(c)),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: style),
                        const SizedBox(height: 2),
                        Text(meta, style: AppUiType.caption(c)),
                      ],
                    ),
            ),
        ],
      ),
    );
  }

  Widget _buildButtonsSection(AppUiColors c) {
    return UiSection(
      title: '按钮',
      child: _AutoGrid(
        minItemWidth: 176,
        crossSpacing: AppUiSpace.s14,
        mainSpacing: 20,
        children: [
          _SpecCell(
            label: '主按钮，一屏最多一个',
            child: UiButton.primary(label: '保存', onPressed: () {}),
          ),
          _SpecCell(
            label: '鼠标停在上面',
            child: UiButton.primary(
              label: '保存',
              onPressed: () {},
              forceHover: true,
            ),
          ),
          _SpecCell(
            label: '键盘选中',
            child: UiButton.primary(
              label: '保存',
              onPressed: () {},
              forceFocus: true,
            ),
          ),
          const _SpecCell(
            label: '不能点',
            child: UiButton.primary(label: '保存', onPressed: null),
          ),
          _SpecCell(
            label: '次要按钮',
            child: UiButton.quiet(label: '取消', onPressed: () {}),
          ),
          _SpecCell(
            label: '危险操作',
            child: UiButton.danger(label: '删除', onPressed: () {}),
          ),
          _SpecCell(
            label: '确认永久删除，只用在确认弹窗里',
            child: UiButton.dangerConfirm(label: '永久删除', onPressed: () {}),
          ),
          _SpecCell(
            label: '带下拉',
            child: UiButton.quiet(
              label: '显示：卡片',
              trailingIcon: UiIconName.down,
              onPressed: () {},
            ),
          ),
          _SpecCell(
            label: '图标按钮，点击区 44',
            child: UiIconButton(
              icon: UiIconName.search,
              semanticLabel: '搜索',
              onPressed: () {},
            ),
          ),
          _SpecCell(
            label: '文字链接',
            child: UiButton.link(label: '远航信标', onPressed: () {}),
          ),
          _SpecCell(
            label: '手机上的新建按钮',
            child: UiFab(label: '新建人物', onPressed: () {}),
          ),
        ],
      ),
    );
  }

  Widget _buildChipsAndTagsSection(AppUiColors c) {
    return UiSection(
      title: '筛选和标签',
      child: _AutoGrid(
        minItemWidth: 176,
        crossSpacing: AppUiSpace.s14,
        mainSpacing: 20,
        children: [
          _SpecCell(
            label: '没选中',
            child: UiFilterChip(
              label: '星盗联盟',
              selected: false,
              onPressed: () {},
            ),
          ),
          _SpecCell(
            label: '选中',
            child: UiFilterChip(label: '全部', selected: true, onPressed: () {}),
          ),
          const _SpecCell(
            label: '标签',
            child: UiTag(label: '主角', dotColor: Color(0xFF3B66F5)),
          ),
          const _SpecCell(
            label: '状态',
            child: UiTag(label: '定稿'),
          ),
        ],
      ),
    );
  }

  Widget _buildInputsSection(AppUiColors c) {
    return UiSection(
      title: '输入',
      child: _AutoGrid(
        minItemWidth: 208,
        crossSpacing: AppUiSpace.s14,
        mainSpacing: AppUiSpace.s14,
        children: [
          const _SpecCell(
            label: '平常',
            child: UiTextField(label: '身份', initialValue: '领航员'),
          ),
          const _SpecCell(
            label: '正在输入',
            child: UiTextField(
              label: '身份',
              initialValue: '领航员',
              forceFocus: true,
            ),
          ),
          const _SpecCell(
            label: '还没填',
            child: UiTextField(label: '身份', placeholder: '例如：领航员'),
          ),
          const _SpecCell(
            label: '没填对',
            child: UiTextField(label: '名字', errorText: '名字不能为空'),
          ),
          _SpecCell(
            label: '选择',
            child: UiSelect<String>(
              label: '创作状态',
              value: '设定中',
              options: const [
                UiSelectOption(value: '草稿', label: '草稿'),
                UiSelectOption(value: '设定中', label: '设定中'),
                UiSelectOption(value: '定稿', label: '定稿'),
                UiSelectOption(value: '归档', label: '归档'),
              ],
              onChanged: (_) {},
            ),
          ),
          _SpecCell(
            label: '勾选',
            child: UiCheckbox(
              label: '同时设为封面',
              subtitle: '封面会显示在人物列表和关系图里',
              value: true,
              onChanged: (_) {},
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIconsSection(AppUiColors c) {
    return UiSection(
      title: '图标',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppUiSpace.s8,
            runSpacing: AppUiSpace.s8,
            children: [
              for (final name in UiIconName.values)
                SizedBox(
                  width: 64,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppUiSpace.s8,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        UiIcon(name),
                        const SizedBox(height: AppUiSpace.s4),
                        Text(name.name, style: AppUiType.caption(c)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppUiSpace.s14),
          Text('24×24，线宽 1.8，圆头圆角，颜色跟着文字走。', style: AppUiType.caption(c)),
        ],
      ),
    );
  }

  Widget _buildStatesSection(AppUiColors c) {
    return UiSection(
      title: '没有内容、正在打开、出错',
      child: _AutoGrid(
        minItemWidth: 208,
        crossSpacing: AppUiSpace.s14,
        mainSpacing: AppUiSpace.s14,
        children: [
          _SpecCell(
            label: '没有内容',
            child: UiEmptyState(
              title: '还没有故事',
              description: '一个世界观里可以写好几部作品。',
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 20),
              actions: [UiButton.primary(label: '新建作品', onPressed: () {})],
            ),
          ),
          _SpecCell(
            label: '出错',
            child: UiErrorState(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 20),
              onRetry: () {},
            ),
          ),
          _SpecCell(
            label: '等待',
            child: UiLoadingBar(label: '正在检查文件…', animate: animateStates),
          ),
          _SpecCell(
            label: '占位，超过 300 毫秒才出现',
            child: UiSkeleton(
              height: 90,
              borderRadius: AppUiRadius.card,
              animate: animateStates,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWorldCoversSection(AppUiColors c) {
    return UiSection(
      title: '世界观封面',
      child: _AutoGrid(
        minItemWidth: 272,
        crossSpacing: AppUiSpace.s16,
        mainSpacing: AppUiSpace.s16,
        children: [
          for (final scene in UiWorldScene.all)
            UiWorldCard(
              scene: scene,
              title: scene.title,
              subtitle: '编号 ${scene.index}',
            ),
        ],
      ),
    );
  }

  Widget _buildRadiusAndSpacingSection(AppUiColors c) {
    return UiSection(
      title: '圆角和间距',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '圆角：输入框和图标按钮 10，按钮 12，卡片 14，世界观卡片 16，弹窗 18，筛选 22（全圆）。',
            style: AppUiType.body(c),
          ),
          const SizedBox(height: AppUiSpace.s14),
          Text(
            '间距只用 4、8、14、16、22、32：图标和字 8，一组里面 14，卡片之间 16，小节之间 32。',
            style: AppUiType.body(c),
          ),
          const SizedBox(height: AppUiSpace.s14),
          Text('点得到的地方，高度都不小于 44。', style: AppUiType.body(c)),
        ],
      ),
    );
  }
}

class _SpecCell extends StatelessWidget {
  final String label;
  final Widget child;

  const _SpecCell({required this.label, required this.child});

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: AppUiType.caption(c)),
        const SizedBox(height: 6),
        child,
      ],
    );
  }
}

/// Responsive auto-fill grid mirroring CSS
/// `grid-template-columns: repeat(auto-fill, minmax(min(100%, W), 1fr))`.
class _AutoGrid extends StatelessWidget {
  final double minItemWidth;
  final double crossSpacing;
  final double mainSpacing;
  final List<Widget> children;

  const _AutoGrid({
    required this.minItemWidth,
    required this.crossSpacing,
    required this.mainSpacing,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final cols = ((maxW + crossSpacing) / (minItemWidth + crossSpacing))
            .floor()
            .clamp(1, children.length);
        final itemW = (maxW - crossSpacing * (cols - 1)) / cols;

        final rows = <Widget>[];
        for (var i = 0; i < children.length; i += cols) {
          final slice = children.sublist(
            i,
            i + cols > children.length ? children.length : i + cols,
          );
          rows.add(
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var j = 0; j < cols; j++) ...[
                  if (j > 0) SizedBox(width: crossSpacing),
                  SizedBox(
                    width: itemW,
                    child: j < slice.length
                        ? slice[j]
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var r = 0; r < rows.length; r++) ...[
              if (r > 0) SizedBox(height: mainSpacing),
              rows[r],
            ],
          ],
        );
      },
    );
  }
}
