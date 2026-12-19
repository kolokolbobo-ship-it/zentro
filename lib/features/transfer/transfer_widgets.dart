import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/app_strings.dart';
import '../../design/tokens.dart';

/// The frame of the import and transfer pages: one readable column.
class TransferPage extends StatelessWidget {
  const TransferPage({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ZScheme.of(context).bg,
      appBar: AppBar(
        leading: IconButton(
          tooltip: context.strings.back,
          onPressed: () => context.canPop() ? context.pop() : context.go('/settings'),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: Text(title),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(ZSpace.lg, ZSpace.md, ZSpace.lg, ZSpace.xxl),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: SizedBox(width: double.infinity, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// A titled block. The same surface, border and radius as in Settings.
class TransferCard extends StatelessWidget {
  const TransferCard({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: ZSpace.md),
      padding: const EdgeInsets.all(ZSpace.lg),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ZRadius.lg),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (title != null) ...<Widget>[
            Text(title!, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: ZSpace.sm),
          ],
          // Rows draw their hover and tap effects on this layer.
          Material(
            type: MaterialType.transparency,
            child: ListTileTheme.merge(
                titleTextStyle: Theme.of(context).textTheme.titleSmall,
                subtitleTextStyle: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: c.textMuted, height: 1.4),
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class TransferText extends StatelessWidget {
  const TransferText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: ZSpace.xs),
      child: Text(
        text,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: ZScheme.of(context).textSecondary, height: 1.5),
      ),
    );
  }
}

/// "Subscriptions … 120".
class TransferCount extends StatelessWidget {
  const TransferCount({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            flex: 3,
            child: Text(label, style: text.bodyMedium?.copyWith(color: c.textSecondary)),
          ),
          const SizedBox(width: ZSpace.md),
          Expanded(
            flex: 2,
            child: Text(value, textAlign: TextAlign.end, style: text.titleSmall),
          ),
        ],
      ),
    );
  }
}

class TransferSwitch extends StatelessWidget {
  const TransferSwitch({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      value: value,
      onChanged: onChanged,
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
    );
  }
}

/// A problem (danger) or something worth knowing before going on.
class TransferNotice extends StatelessWidget {
  const TransferNotice({super.key, required this.text, this.danger = false});

  final String text;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return Semantics(
      liveRegion: danger,
      child: Container(
        margin: const EdgeInsets.only(bottom: ZSpace.md),
        padding: const EdgeInsets.all(ZSpace.md),
        decoration: BoxDecoration(
          color: danger ? c.dangerSoft : c.surfaceAlt,
          borderRadius: BorderRadius.circular(ZRadius.md),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(
              danger ? Icons.error_outline_rounded : Icons.info_outline_rounded,
              size: 18,
              color: danger ? c.danger : c.textMuted,
            ),
            const SizedBox(width: ZSpace.sm),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: c.text, height: 1.45),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// [value] null means the length of the work is not known.
class TransferProgress extends StatelessWidget {
  const TransferProgress({super.key, required this.label, this.value, this.detail, this.onCancel});

  final String label;
  final double? value;
  final String? detail;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return TransferCard(
      children: <Widget>[
        Text(label, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: ZSpace.md),
        ClipRRect(
          borderRadius: BorderRadius.circular(ZRadius.pill),
          child: LinearProgressIndicator(
            value: value,
            minHeight: 6,
            backgroundColor: c.surfaceAlt,
            valueColor: AlwaysStoppedAnimation<Color>(c.accent),
          ),
        ),
        if (detail != null) ...<Widget>[
          const SizedBox(height: ZSpace.sm),
          Text(
            detail!,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: c.textMuted),
          ),
        ],
        if (onCancel != null) ...<Widget>[
          const SizedBox(height: ZSpace.md),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(onPressed: onCancel, child: Text(context.strings.cancel)),
          ),
        ],
      ],
    );
  }
}

class TransferDone extends StatelessWidget {
  const TransferDone({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return TransferCard(
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(Icons.check_circle_outline_rounded, color: c.success, size: 24),
            const SizedBox(width: ZSpace.sm),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(title, style: Theme.of(context).textTheme.titleMedium),
              ),
            ),
          ],
        ),
        const SizedBox(height: ZSpace.md),
        ...children,
      ],
    );
  }
}
