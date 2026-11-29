import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../widgets/common.dart';
import '../widgets/tag_input.dart';
import '../widgets/shadow_card.dart';

/// Edit the project and PCB tag lists. Each card works like the tag selection window
/// (search, "New tag" first, one tag per line). Renaming for everyone; deleting
/// (crosses) only in super-user mode.
class TagEditorPage extends StatelessWidget {
  const TagEditorPage({super.key});

  static const kinds = ['project', 'pcb'];

  @override
  Widget build(BuildContext context) {
    final su = context.watch<AppState>().superuser;
    final api = context.read<AppState>().api;

    Future<void> rename(Tag t) async {
      final name = (await askText(context, 'Rename tag', initial: t.name))?.trim() ?? '';
      if (name.isNotEmpty && name != t.name) await api.renameTag(t.id, name);
    }

    Future<void> delete(Tag t) async {
      final used = t.usage > 0 ? ' It is used by ${t.usage} document(s).' : '';
      if (await confirm(context, 'Delete tag', 'Delete "${t.name}"?$used')) await api.deleteTag(t.id);
    }

    Widget card(String kind) => ShadowCard(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tagKindLabels[kind]!, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            Expanded(
              child: TagListPanel(
                // rebuild the panels when super-user mode changes (crosses appear/disappear)
                key: ValueKey('$kind-$su'),
                kind: kind,
                onSelect: (t) => rename(t),
                onRename: rename,
                onDelete: su ? delete : null,
              ),
            ),
          ],
        ),
      ),
    );

    final hint = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Text(
        su ? 'Super user: tags can be deleted.' : 'Tap a tag to rename it. Deleting tags requires super user mode.',
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
    return Scaffold(
      appBar: appBar(context, 'Tag editor'),
      body: isWide(context)
          ? Column(
              children: [
                hint,
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: card(kinds[0])),
                        const SizedBox(width: 16),
                        Expanded(child: card(kinds[1])),
                      ],
                    ),
                  ),
                ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                hint,
                for (final k in kinds)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: SizedBox(height: 460, child: card(k)),
                  ),
              ],
            ),
    );
  }
}
