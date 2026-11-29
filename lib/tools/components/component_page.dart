import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../widgets/common.dart';
import 'component_view.dart';

/// Loads one component by id and shows the full component window.
class ComponentLoader extends StatefulWidget {
  const ComponentLoader({super.key, required this.componentId});

  final int componentId;

  @override
  State<ComponentLoader> createState() => _ComponentLoaderState();
}

class _ComponentLoaderState extends State<ComponentLoader> {
  ComponentFull? _c;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ComponentLoader old) {
    super.didUpdateWidget(old);
    if (old.componentId != widget.componentId) {
      setState(() => _c = null);
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final c = await context.read<AppState>().api.component(widget.componentId);
      if (mounted) {
        setState(() {
          _c = c;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return MessageView(_error.toString(), onRetry: _load);
    if (_c == null) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(onRefresh: _load, child: ComponentDetails(_c!));
  }
}

class ComponentPage extends StatelessWidget {
  const ComponentPage({super.key, required this.componentId});

  final int componentId;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: appBar(context, 'Component'),
    body: ComponentLoader(componentId: componentId),
  );
}
