import 'package:material_ui/material_ui.dart';

import '../../core/l10n/app_strings.dart';
import '../../playback/sources/source_utils.dart';

/// Asks for the Invidious servers to use; answers null when closed.
class ServersDialog extends StatefulWidget {
  const ServersDialog({super.key, required this.servers});

  final List<String> servers;

  @override
  State<ServersDialog> createState() => _ServersDialogState();
}

class _ServersDialogState extends State<ServersDialog> {
  late final TextEditingController _text = TextEditingController(text: widget.servers.join('\n'));
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final Set<String> servers = <String>{};
    for (final String line in _text.text.split('\n')) {
      final String address = line.trim().replaceFirst(RegExp(r'/+$'), '');
      if (address.isEmpty) continue;
      final Uri? uri = Uri.tryParse(webAddress(address, '') ?? '');
      if (uri == null || uri.host.isEmpty || uri.path.isNotEmpty || uri.hasQuery || uri.hasFragment) {
        setState(() => _error = context.strings.invidiousServersWrong(address));
        return;
      }
      servers.add(address);
    }
    Navigator.of(context).pop(servers.toList(growable: false));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.strings.invidiousServers),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: _text,
          minLines: 4,
          maxLines: 8,
          keyboardType: TextInputType.multiline,
          autocorrect: false,
          decoration: InputDecoration(
            helperText: context.strings.invidiousServersHint,
            helperMaxLines: 3,
            errorText: _error,
            errorMaxLines: 3,
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(context.strings.cancel)),
        FilledButton(onPressed: _save, child: Text(context.strings.save)),
      ],
    );
  }
}
