import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';
import 'concave.dart';

class PickedFile {
  PickedFile(this.name, this.bytes);

  final String name;
  final Uint8List bytes;
}

bool get dragAndDropSupported =>
    kIsWeb ||
    defaultTargetPlatform == TargetPlatform.windows ||
    defaultTargetPlatform == TargetPlatform.linux ||
    defaultTargetPlatform == TargetPlatform.macOS;

Future<PickedFile?> pickFile({List<String>? extensions, FileType type = FileType.custom}) async {
  final files = await FilePicker.pickFiles(
    type: extensions == null ? type : FileType.custom,
    allowedExtensions: extensions?.map((e) => e.replaceFirst('.', '')).toList(),
  );
  if (files.isEmpty) return null;
  final f = files.first;
  return PickedFile(f.name, await f.readAsBytes());
}

/// Wraps [child] with a drop target on PC; calls [onFile] for the first dropped file.
/// Only the page on top takes drops. [hint] is shown in the middle while a file is dragged over.
class FileDropArea extends StatefulWidget {
  const FileDropArea({
    super.key,
    required this.child,
    required this.onFile,
    this.extensions,
    this.hint,
    this.enabled = true,
  });

  final Widget child;
  final ValueChanged<PickedFile> onFile;
  final List<String>? extensions;
  final String? hint;
  final bool enabled;

  @override
  State<FileDropArea> createState() => _FileDropAreaState();
}

class _FileDropAreaState extends State<FileDropArea> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    if (!dragAndDropSupported) return widget.child;
    final scheme = Theme.of(context).colorScheme;
    bool active() => widget.enabled && (ModalRoute.of(context)?.isCurrent ?? true);
    return DropTarget(
      enable: widget.enabled,
      onDragEntered: (_) => setState(() => _hover = active()),
      onDragExited: (_) => setState(() => _hover = false),
      onDragDone: (detail) async {
        setState(() => _hover = false);
        if (detail.files.isEmpty || !active()) return;
        final f = detail.files.first;
        final ext = f.name.contains('.') ? '.${f.name.split('.').last.toLowerCase()}' : '';
        if (widget.extensions != null && !widget.extensions!.contains(ext)) {
          showError(context, 'Unsupported file type $ext (allowed: ${widget.extensions!.join(', ')})');
          return;
        }
        widget.onFile(PickedFile(f.name, await f.readAsBytes()));
      },
      child: Stack(
        children: [
          widget.child,
          if (_hover)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.08),
                    border: Border.all(color: scheme.primary, width: 1.5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: widget.hint == null
                      ? null
                      : Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                            decoration: ShapeDecoration(color: scheme.primary, shape: const StadiumBorder()),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SvgIcon('upload', size: 20, color: scheme.onPrimary),
                                const SizedBox(width: 10),
                                Flexible(
                                  child: Text(
                                    widget.hint!,
                                    style: TextStyle(
                                      color: scheme.onPrimary,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "File select box": tap to choose; on PC also drag and drop.
class FileSelectBox extends StatelessWidget {
  const FileSelectBox({super.key, required this.file, required this.onFile, required this.extensions});

  final PickedFile? file;
  final ValueChanged<PickedFile> onFile;
  final List<String> extensions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hint = dragAndDropSupported ? 'Drop a file here or click to select' : 'Tap to select a file';
    return FileDropArea(
      extensions: extensions,
      onFile: onFile,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          try {
            final f = await pickFile(extensions: extensions);
            if (f != null) onFile(f);
          } catch (e) {
            if (context.mounted) showError(context, e);
          }
        },
        child: Container(
          height: 140,
          width: double.infinity,
          decoration: concaveDecoration(context, radius: 12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SvgIcon(file == null ? 'upload' : 'file', size: 32, color: scheme.primary),
              const SizedBox(height: 8),
              Text(file?.name ?? hint, textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text(
                file == null ? extensions.join('  ') : '${(file!.bytes.length / 1024).toStringAsFixed(1)} KB',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
