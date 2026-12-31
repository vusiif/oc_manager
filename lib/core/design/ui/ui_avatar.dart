import 'package:material_ui/material_ui.dart';

import '../app_ui.dart';
import '../components/oc_avatar.dart';
import 'ui_dashed_frame.dart';
import 'ui_portrait_placeholder.dart';

/// Round character picture. Without an image it shows the same grey portrait
/// as the character cards; draft characters get a dashed ring.
class UiAvatar extends StatelessWidget {
  final String? avatarPath;
  final String name;
  final double size;
  final bool isDraft;

  const UiAvatar({
    super.key,
    required this.avatarPath,
    required this.name,
    this.size = 44,
    this.isDraft = false,
  });

  @override
  Widget build(BuildContext context) {
    if (!isDraft) return _picture(size);
    final gap = size < 32 ? 2.5 : 3.5;
    return UiDraftFrame(
      radius: size / 2,
      gap: gap,
      color: context.uiColors.mute,
      child: _picture(size - gap * 2),
    );
  }

  Widget _picture(double size) => OcAvatar(
    avatarPath: avatarPath,
    name: name,
    size: size,
    fallback: UiPortraitPlaceholder(width: size, height: size),
  );
}
