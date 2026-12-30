export 'character_poster_card.dart';

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/design/ui/ui.dart';
import '../../core/services/export_file_saver.dart';
import '../../core/util/wiki_link_parser.dart';
import '../../data/database/app_database.dart';
import '../../providers/character_provider.dart';
import '../../providers/tag_provider.dart';
import '../../providers/world_provider.dart';
import '../world/world_people_state.dart';
import 'character_poster_card.dart';
import 'character_profile_widgets.dart';

/// 3.0 "生成长图" dialog (`d-12`):
/// Preserves real PNG export via [RepaintBoundary] and [saveExportFile] while
/// adopting the 3.0 two-column `UiDialog(large: true)` design.
class CharacterPosterDialog extends ConsumerStatefulWidget {
  final Character character;
  final int worldId;

  const CharacterPosterDialog({
    super.key,
    required this.character,
    required this.worldId,
  });

  @override
  ConsumerState<CharacterPosterDialog> createState() =>
      _CharacterPosterDialogState();
}

class _CharacterPosterDialogState extends ConsumerState<CharacterPosterDialog> {
  final GlobalKey _posterKey = GlobalKey();

  PosterThemeType _selectedTheme = PosterThemeType.magazine;
  double _exportScale = 2.0; // 默认高清
  bool _isExporting = false;

  late final TextEditingController _quoteController;

  bool _showStats = true;
  bool _showPalette = true;
  bool _showBio = true;
  bool _showTags = true;

  String? _selectedImagePath;

  static const _themeLabels = <(PosterThemeType, String)>[
    (PosterThemeType.magazine, '杂志'),
    (PosterThemeType.parchment, '古典'),
    (PosterThemeType.cyber, '霓虹'),
    (PosterThemeType.dossier, '档案'),
  ];

  static const _scaleOptions = <(double, String)>[
    (1.0, '标准'),
    (2.0, '高清'),
    (3.0, '超清'),
  ];

  @override
  void initState() {
    super.initState();
    _selectedImagePath = widget.character.avatarPath;
    _quoteController = TextEditingController();
  }

  @override
  void dispose() {
    _quoteController.dispose();
    super.dispose();
  }

  Future<void> _exportPoster() async {
    try {
      setState(() => _isExporting = true);
      await Future.delayed(const Duration(milliseconds: 100));

      final boundary =
          _posterKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) {
        throw Exception('未能获取长图渲染区域');
      }

      final image = await boundary.toImage(pixelRatio: _exportScale);
      final List<int> pngBytes;
      try {
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        if (byteData == null) {
          throw Exception('PNG 编码失败');
        }
        pngBytes = byteData.buffer.asUint8List();
      } finally {
        image.dispose();
      }

      final safeName = widget.character.name
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
          .trim();
      final defaultFileName =
          '${safeName.isEmpty ? 'character' : safeName}_人设卡.png';
      final savePath = await saveExportFile(
        dialogTitle: '保存长图',
        fileName: defaultFileName,
        extensions: const ['png'],
        write: (path) => File(path).writeAsBytes(pngBytes),
      );
      if (savePath == null) return;

      if (mounted) {
        showUiToast(context, '图片已保存到 $savePath');
      }
    } catch (e) {
      if (mounted) {
        showUiToast(context, '保存图片失败：$e');
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  String _stripWikiBrackets(String raw) {
    return raw.replaceAllMapped(
      WikiLinkParser.wikiLinkRegex,
      (m) => WikiLinkParser.parseLinkContent(m.group(1) ?? '').display,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.uiColors;
    final isWide = context.isUiWide;

    final worldName =
        ref.watch(worldByIdProvider(widget.worldId)).value?.name ?? '';
    final fields =
        ref.watch(characterFieldsProvider(widget.character.id)).value ??
        const <CharacterField>[];
    final stats =
        ref.watch(characterStatsProvider(widget.character.id)).value ??
        const <CharacterStat>[];
    final tags =
        ref.watch(characterTagsProvider(widget.character.id)).value ??
        const <Tag>[];
    final galleries =
        ref.watch(characterGalleriesProvider(widget.character.id)).value ??
        const <CharacterGallery>[];

    final roleField =
        fields.where((f) => f.fieldName == '身份').firstOrNull ??
        fields.where((f) => f.fieldName == '职业').firstOrNull;
    final role = roleField?.value?.trim() ?? '';

    final imageChoices = <({String? path, String label})>[
      if (galleries.isNotEmpty)
        for (final g in galleries)
          (
            path: g.imagePath,
            label: g.caption.trim().isNotEmpty ? g.caption.trim() : '画廊图片',
          )
      else
        (path: widget.character.avatarPath, label: '当前封面'),
    ];

    final selectedPath = imageChoices.any((e) => e.path == _selectedImagePath)
        ? _selectedImagePath
        : imageChoices.first.path;

    final preview = RepaintBoundary(
      key: _posterKey,
      child: _PosterPreviewCard(
        character: widget.character,
        worldName: worldName,
        role: role,
        themeType: _selectedTheme,
        imagePath: selectedPath,
        quoteText: _quoteController.text.trim(),
        bioText: _stripWikiBrackets(widget.character.description),
        stats: stats,
        tags: tags,
        showStats: _showStats,
        showPalette: _showPalette,
        showBio: _showBio,
        showTags: _showTags,
      ),
    );

    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        UiSection(
          title: '样子',
          child: Wrap(
            spacing: AppUiSpace.s8,
            runSpacing: AppUiSpace.s8,
            children: [
              for (final (type, label) in _themeLabels)
                UiFilterChip(
                  label: label,
                  selected: _selectedTheme == type,
                  onPressed: () => setState(() => _selectedTheme = type),
                ),
            ],
          ),
        ),
        if (imageChoices.length > 1) ...[
          const SizedBox(height: AppUiSpace.s22),
          UiSelect<String?>(
            label: '用哪张图',
            value: selectedPath,
            options: [
              for (final item in imageChoices)
                UiSelectOption(value: item.path, label: item.label),
            ],
            onChanged: (v) => setState(() => _selectedImagePath = v),
          ),
        ],
        const SizedBox(height: AppUiSpace.s22),
        UiTextField(
          label: '一句台词',
          controller: _quoteController,
          placeholder: '可以不写',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: AppUiSpace.s22),
        UiSection(
          title: '放进哪些内容',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: UiCheckbox(
                      label: '能力图',
                      value: _showStats,
                      onChanged: (v) => setState(() => _showStats = v),
                    ),
                  ),
                  const SizedBox(width: AppUiSpace.s14),
                  Expanded(
                    child: UiCheckbox(
                      label: '配色',
                      value: _showPalette,
                      onChanged: (v) => setState(() => _showPalette = v),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: UiCheckbox(
                      label: '小传',
                      value: _showBio,
                      onChanged: (v) => setState(() => _showBio = v),
                    ),
                  ),
                  const SizedBox(width: AppUiSpace.s14),
                  Expanded(
                    child: UiCheckbox(
                      label: '标签',
                      value: _showTags,
                      onChanged: (v) => setState(() => _showTags = v),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppUiSpace.s22),
        UiSection(
          title: '清晰度',
          child: Wrap(
            spacing: AppUiSpace.s8,
            runSpacing: AppUiSpace.s8,
            children: [
              for (final (scale, label) in _scaleOptions)
                UiFilterChip(
                  label: label,
                  selected: _exportScale == scale,
                  onPressed: () => setState(() => _exportScale = scale),
                ),
            ],
          ),
        ),
      ],
    );

    return UiDialog(
      title: '生成长图',
      large: true,
      body: isWide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 248,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: AppUiRadius.brCard,
                      border: Border.all(color: c.line),
                    ),
                    child: ClipRRect(
                      borderRadius: AppUiRadius.brCard,
                      child: preview,
                    ),
                  ),
                ),
                const SizedBox(width: 28),
                Expanded(child: controls),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 280),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: AppUiRadius.brCard,
                        border: Border.all(color: c.line),
                      ),
                      child: ClipRRect(
                        borderRadius: AppUiRadius.brCard,
                        child: preview,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppUiSpace.s22),
                controls,
              ],
            ),
      actions: [
        UiButton.quiet(
          label: '取消',
          onPressed: _isExporting ? null : () => Navigator.of(context).pop(),
        ),
        UiButton.primary(
          label: _isExporting ? '正在生成…' : '保存图片',
          onPressed: _isExporting ? null : _exportPoster,
        ),
      ],
    );
  }
}

class _PosterPreviewCard extends StatelessWidget {
  final Character character;
  final String worldName;
  final String role;
  final PosterThemeType themeType;
  final String? imagePath;
  final String quoteText;
  final String bioText;
  final List<CharacterStat> stats;
  final List<Tag> tags;
  final bool showStats;
  final bool showPalette;
  final bool showBio;
  final bool showTags;

  const _PosterPreviewCard({
    required this.character,
    required this.worldName,
    required this.role,
    required this.themeType,
    required this.imagePath,
    required this.quoteText,
    required this.bioText,
    required this.stats,
    required this.tags,
    required this.showStats,
    required this.showPalette,
    required this.showBio,
    required this.showTags,
  });

  @override
  Widget build(BuildContext context) {
    final (bg, fg, sub) = switch (themeType) {
      PosterThemeType.magazine => (
        const Color(0xFFFFFFFF),
        const Color(0xFF111318),
        const Color(0xFF525866),
      ),
      PosterThemeType.parchment => (
        const Color(0xFFF6EFE1),
        const Color(0xFF2D2318),
        const Color(0xFF6B5B47),
      ),
      PosterThemeType.cyber => (
        const Color(0xFF131522),
        const Color(0xFFEFF2FA),
        const Color(0xFF9EA8C2),
      ),
      PosterThemeType.dossier => (
        const Color(0xFFF3F4F6),
        const Color(0xFF181B22),
        const Color(0xFF565E6D),
      ),
    };

    return ColoredBox(
      color: bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: 4 / 5,
            child: CharacterPortraitImage(
              avatarPath: imagePath,
              borderRadius: 0,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  character.name,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: fg,
                    height: 1.2,
                  ),
                ),
                if (role.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(role, style: TextStyle(fontSize: 14, color: sub)),
                ],
                if (quoteText.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    quoteText,
                    style: TextStyle(
                      fontSize: 13,
                      fontStyle: FontStyle.italic,
                      color: sub,
                    ),
                  ),
                ],
                if (showTags && tags.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final t in tags)
                        Text(
                          '#${t.name}',
                          style: TextStyle(fontSize: 12, color: sub),
                        ),
                    ],
                  ),
                ],
                if (showBio && bioText.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    bioText,
                    style: TextStyle(fontSize: 13, height: 1.65, color: fg),
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                if (showStats && stats.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  CharacterRadarChart(
                    stats: [
                      for (final s in stats)
                        (
                          label: s.label,
                          value: s.value,
                          maxValue: s.maxValue <= 0 ? 100.0 : s.maxValue,
                        ),
                    ],
                  ),
                ],
                if (showPalette &&
                    imagePath != null &&
                    imagePath!.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  CharacterPaletteDots(avatarPath: imagePath),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
