import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../widgets/common.dart';
import '../../widgets/file_select.dart';
import '../../widgets/tag_input.dart';

/// Upload window: file box, tags, version / creator, description, upload with progress.
/// [initialFile]: a file dropped onto the list page, already selected.
class DocUploadPage extends StatefulWidget {
  const DocUploadPage({super.key, required this.type, required this.title, this.initialFile});

  final DocTypeInfo type;
  final String title;
  final PickedFile? initialFile;

  @override
  State<DocUploadPage> createState() => _DocUploadPageState();
}

class _DocUploadPageState extends State<DocUploadPage> {
  late PickedFile? _file = widget.initialFile;
  final Map<String, List<String>> _tags = {};
  final _version = TextEditingController();
  final _description = TextEditingController();
  final _creator = TextEditingController();
  bool _busy = false;

  // purchase IDs are taken from the document itself, versions from the version field
  List<String> get _editableKinds => widget.type.tagKinds.where((k) => k != 'purchase' && k != 'version').toList();

  String? _validate() {
    if (_file == null) return 'Select a file first';
    final req = widget.type.requiredAnyTags;
    if (req.isNotEmpty && !req.any((k) => (_tags[k] ?? []).isNotEmpty)) {
      return 'At least one ${req.map((k) => tagKindLabels[k] ?? k).join(' or ')} tag is required';
    }
    return null;
  }

  Future<void> _upload() async {
    final problem = _validate();
    if (problem != null) {
      showError(context, problem);
      return;
    }
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(
        duration: Duration(minutes: 5),
        content: Row(
          children: [
            SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 12),
            Text('Uploading and parsing document...'),
          ],
        ),
      ),
    );
    try {
      final r = await context.read<AppState>().api.upload(
        widget.type.typeId,
        filename: _file!.name,
        bytes: _file!.bytes,
        tags: _tags,
        version: widget.type.versioned ? _version.text.trim() : '',
        description: _description.text.trim(),
        creator: widget.type.hasCreator ? _creator.text.trim() : '',
      );
      messenger.hideCurrentSnackBar();
      final warnings = (r['warnings'] as List?)?.join('; ') ?? '';
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Done: ${r['rows']} rows parsed${warnings.isEmpty ? '' : ' ($warnings)'}. '
            'Component indexing continues in the background.',
          ),
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      messenger.hideCurrentSnackBar();
      if (mounted) {
        showError(context, e);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.type;
    return Scaffold(
      appBar: appBar(context, 'Upload to ${widget.title}'),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              FileSelectBox(file: _file, extensions: t.extensions, onFile: (f) => setState(() => _file = f)),
              const SizedBox(height: 16),
              for (final kind in _editableKinds) ...[
                TagInput(
                  kind: kind,
                  label: '${tagKindLabels[kind]}${t.requiredAnyTags.contains(kind) ? ' *' : ' (optional)'}',
                  values: _tags[kind] ?? const [],
                  single: t.singleTags.contains(kind),
                  onChanged: (v) => setState(() => _tags[kind] = v),
                ),
                const SizedBox(height: 12),
              ],
              if (t.requiredAnyTags.length > 1)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    '* at least one of them is required',
                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              if (t.versioned) ...[
                TextField(
                  controller: _version,
                  decoration: const InputDecoration(labelText: 'Version', hintText: 'v1.0'),
                ),
                const SizedBox(height: 12),
              ],
              if (t.hasCreator) ...[
                TextField(
                  controller: _creator,
                  decoration: const InputDecoration(labelText: 'Purchase creator (optional)'),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _description,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(labelText: 'Description (optional)'),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _busy ? null : _upload,
                icon: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : SvgIcon('upload', size: 18, color: Theme.of(context).colorScheme.onPrimary),
                label: const Text('Upload'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
