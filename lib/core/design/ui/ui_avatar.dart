import 'package:material_ui/material_ui.dart';

import '../components/oc_avatar.dart';
import 'ui_portrait_placeholder.dart';

/// Round character picture. Without an image it shows the same grey portrait
/// as the character cards.
class UiAvatar extends StatelessWidget {
  final String? avatarPath;
  final String name;
  final double size;

  const UiAvatar({
    super.key,
    required this.avatarPath,
    required this.name,
    this.size = 44,
  });

  @override
  Widget build(BuildContext context) => OcAvatar(
    avatarPath: avatarPath,
    name: name,
    size: size,
    fallback: UiPortraitPlaceholder(width: size, height: size),
  );
}
