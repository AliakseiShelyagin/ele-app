import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import '../../widgets/common.dart';
import '../../widgets/concave.dart';

/// Downloads the original uploaded file (BOM / purchase PDF) and saves it:
/// a save dialog on desktop/mobile, a regular browser download on web.
Future<void> downloadOriginal(BuildContext context, String type, int id, String filename) async {
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(SnackBar(content: Text('Downloading $filename...')));
  try {
    final bytes = await context.read<AppState>().api.documentFile(type, id);
    final saved = await FilePicker.saveFile(fileName: filename, bytes: bytes);
    messenger.hideCurrentSnackBar();
    if (saved != null || kIsWeb) {
      messenger.showSnackBar(SnackBar(content: Text('Saved $filename')));
    }
  } catch (e) {
    messenger.hideCurrentSnackBar();
    if (context.mounted) showError(context, e);
  }
}

class DownloadButton extends StatelessWidget {
  const DownloadButton({super.key, required this.type, required this.id, required this.filename});

  final String type;
  final int id;
  final String filename;

  /// A concave button with a primary coloured arrow: told apart from the neutral edit button.
  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return IconButton(
      tooltip: 'Download original ($filename)',
      style: concaveButtonStyle(context, tint: primary),
      icon: SvgIcon('download', color: primary),
      onPressed: () => downloadOriginal(context, type, id, filename),
    );
  }
}
