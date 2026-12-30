import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../core/formatters.dart';
import '../../core/l10n/app_strings.dart';
import '../../design/tokens.dart';
import '../../playback/player_controller.dart';
import '../../playback/sleep_timer.dart';
import '../../playback/speed_memory.dart';

/// Speed and sleep timer, side by side where there is room.
class PlaybackCards extends StatelessWidget {
  const PlaybackCards({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) => box.maxWidth < 620
          ? const Column(
              children: <Widget>[SpeedCard(), SizedBox(height: ZSpace.xs), SleepCard()],
            )
          : const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(child: SpeedCard()),
                SizedBox(width: ZSpace.sm),
                Expanded(child: SleepCard()),
              ],
            ),
    );
  }
}

/// The speed of this channel: a slider, and whether Zentro remembers it.
class SpeedCard extends ConsumerStatefulWidget {
  const SpeedCard({super.key});

  static const double slowest = 0.5;
  static const double fastest = 2;

  @override
  ConsumerState<SpeedCard> createState() => _SpeedCardState();
}

class _SpeedCardState extends ConsumerState<SpeedCard> {
  double? _dragged;

  @override
  Widget build(BuildContext context) {
    final PlaybackController player = ref.watch(playbackControllerProvider);
    final SpeedMemory memory = ref.watch(speedMemoryProvider);
    final AppStrings strings = context.strings;
    final TextStyle? note = Theme.of(context).textTheme.bodySmall?.copyWith(color: ZScheme.of(context).textMuted);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[player, memory]),
      builder: (BuildContext context, Widget? _) {
        final PlaybackSnapshot snapshot = player.snapshot;
        final double rate = _dragged ?? snapshot.rate;
        return _Card(
          title: strings.playbackSpeed,
          value: formatSpeed(snapshot.isLive ? 1 : rate, strings.languageCode),
          children: <Widget>[
            if (snapshot.isLive)
              Text(strings.speedLive, style: note)
            else ...<Widget>[
              _CardSlider(
                key: const ValueKey<String>('speed-slider'),
                label: strings.playbackSpeed,
                value: rate,
                min: SpeedCard.slowest,
                max: SpeedCard.fastest,
                divisions: 30,
                format: (double v) => formatSpeed(v, strings.languageCode),
                onChanged: snapshot.videoId == null
                    ? null
                    : (double v) {
                        setState(() => _dragged = _round(v));
                        unawaited(player.setRate(_round(v)));
                      },
                onChangeEnd: (double v) {
                  setState(() => _dragged = null);
                  unawaited(memory.choose(_round(v)));
                },
              ),
              if (memory.isRemembered)
                Row(
                  children: <Widget>[
                    Expanded(child: Text(strings.speedRemembered, style: note)),
                    TextButton(
                      key: const ValueKey<String>('speed-forget'),
                      onPressed: () => unawaited(memory.forget()),
                      child: Text(strings.reset),
                    ),
                  ],
                ),
            ],
          ],
        );
      },
    );
  }

  /// Steps of 0.05 without the tail of a binary fraction.
  static double _round(double v) => (v * 20).round() / 20;
}

/// Sets, shows, extends and turns off the sleep timer.
class SleepCard extends ConsumerStatefulWidget {
  const SleepCard({super.key});

  static const int longestMinutes = 180;

  @override
  ConsumerState<SleepCard> createState() => _SleepCardState();
}

class _SleepCardState extends ConsumerState<SleepCard> {
  double? _dragged;

  @override
  Widget build(BuildContext context) {
    final SleepTimer timer = ref.watch(sleepTimerProvider);
    final AppStrings strings = context.strings;
    return ListenableBuilder(
      listenable: timer,
      builder: (BuildContext context, Widget? _) {
        final double? dragged = _dragged;
        final double minutes = dragged ?? (timer.remaining?.inSeconds ?? 0) / 60;
        return _Card(
          title: strings.sleepTimer,
          value: dragged != null
              ? strings.minutesShort(dragged.round())
              : sleepLabel(strings, timer) ?? '',
          children: <Widget>[
            _CardSlider(
              key: const ValueKey<String>('sleep-slider'),
              label: strings.sleepTimer,
              value: minutes.clamp(0, SleepCard.longestMinutes).toDouble(),
              min: 0,
              max: SleepCard.longestMinutes.toDouble(),
              divisions: null,
              format: (double v) => strings.minutesShort(v.round()),
              onChanged: (double v) => setState(() => _dragged = v.roundToDouble()),
              onChangeEnd: (double v) {
                setState(() => _dragged = null);
                timer.start(Duration(minutes: v.round()));
              },
            ),
            Wrap(
              spacing: ZSpace.xs,
              runSpacing: ZSpace.xs,
              children: <Widget>[
                if (timer.isActive) ...<Widget>[
                  if (!timer.isUntilEnd)
                    _Pill(label: strings.sleepMore(15), onTap: () => timer.extend(const Duration(minutes: 15))),
                  _Pill(label: strings.turnOff, onTap: timer.cancel),
                ] else
                  for (final int m in const <int>[15, 30, 45, 60])
                    _Pill(label: strings.minutesShort(m), onTap: () => timer.start(Duration(minutes: m))),
                _Pill(label: strings.sleepUntilEnd, selected: timer.isUntilEnd, onTap: timer.startUntilEnd),
              ],
            ),
            const SizedBox(height: ZSpace.xs),
            Text(
              strings.sleepHint,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: ZScheme.of(context).textMuted),
            ),
          ],
        );
      },
    );
  }
}

/// What is left on the timer, or null when it is off.
String? sleepLabel(AppStrings strings, SleepTimer timer) {
  if (timer.isUntilEnd) return strings.sleepUntilEnd;
  final Duration? left = timer.remaining;
  // Rounded up, so that a timer of 15 minutes begins with 15:00.
  return left == null ? null : formatClock(Duration(seconds: (left.inMilliseconds / 1000).ceil()));
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.value, required this.children});

  final String title;
  final String value;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    final TextStyle? style = Theme.of(context).textTheme.titleSmall;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(ZSpace.md),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ZRadius.lg),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Flexible(child: Text(title, style: style)),
              const SizedBox(width: ZSpace.xs),
              Flexible(
                child: Text(value, textAlign: TextAlign.end, style: style?.copyWith(color: c.accentStrong)),
              ),
            ],
          ),
          ...children,
        ],
      ),
    );
  }
}

class _CardSlider extends StatelessWidget {
  const _CardSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.format,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String Function(double) format;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        activeTrackColor: c.accent,
        inactiveTrackColor: c.border,
        thumbColor: c.accentStrong,
        activeTickMarkColor: Colors.transparent,
        inactiveTickMarkColor: Colors.transparent,
        trackHeight: 3,
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      ),
      child: Semantics(
        label: label,
        child: Slider(
          value: value.clamp(min, max).toDouble(),
          min: min,
          max: max,
          divisions: divisions,
          semanticFormatterCallback: format,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.onTap, this.selected = false});

  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final ZScheme c = ZScheme.of(context);
    return Material(
      color: selected ? c.accentSoft : c.surfaceAlt,
      borderRadius: BorderRadius.circular(ZRadius.pill),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(ZRadius.pill),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: ZSpace.sm, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected ? c.accentStrong : c.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
