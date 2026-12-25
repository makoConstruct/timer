import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:signals/signals_flutter.dart';

// Crashes that kill the process can't be shown from here, those are handled by CrashActivity.kt. — Opus 5.6

final Signal<List<String>> _launchErrors = Signal([]);

void reportLaunchError(Object error, StackTrace? stack) {
  debugPrint('launch error: $error\n$stack');
  final report = '$error\n\n${stack ?? 'no stack trace'}';
  // deferred because errors are often reported mid-build, when the gate can't be marked dirty. — Opus 5.6
  Timer.run(() {
    final errors = _launchErrors.peek();
    // a widget that fails to build can fail again every frame. — Opus 5.6
    if (errors.length < 10 && !errors.contains(report)) {
      _launchErrors.value = [...errors, report];
    }
  });
}

/// Reports every uncaught error until a few seconds after the first frame, which
/// is long enough to include the work that's kicked off by the first screen.
void catchLaunchErrors() {
  final previousFlutterHandler = FlutterError.onError;
  final previousPlatformHandler = PlatformDispatcher.instance.onError;
  FlutterError.onError = (details) {
    previousFlutterHandler?.call(details);
    if (!details.silent) reportLaunchError(details.exception, details.stack);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    reportLaunchError(error, stack);
    return previousPlatformHandler?.call(error, stack) ?? false;
  };
  WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) async {
    await Future<void>.delayed(const Duration(seconds: 5));
    FlutterError.onError = previousFlutterHandler;
    PlatformDispatcher.instance.onError = previousPlatformHandler;
  });
}

/// Covers [child] with any launch errors. A null [child] means that the app
/// couldn't be started, so there's nothing to continue to.
class const LaunchErrorGate({super.key, final Widget? child})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ?child,
          SignalBuilder(
            builder: (context) {
              final errors = _launchErrors.value;
              if (errors.isEmpty) return const SizedBox.shrink();
              return _LaunchErrorScreen(
                report:
                    '${Platform.operatingSystem} ${Platform.operatingSystemVersion}\n\n${errors.join('\n\n')}',
                onContinue: child == null
                    ? null
                    : () => _launchErrors.value = [],
              );
            },
          ),
        ],
      ),
    );
  }
}

class const _LaunchErrorScreen({
  required final String report,
  required final VoidCallback? onContinue,
}) extends StatefulWidget {
  @override
  State<_LaunchErrorScreen> createState() => _LaunchErrorScreenState();
}

class _LaunchErrorScreenState extends State<_LaunchErrorScreen> {
  String? _copied;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: ThemeData(brightness: MediaQuery.platformBrightnessOf(context)),
      child: Material(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                const Text(
                  'This should never happen. Please send this error to dreamshrinemedia@gmail.com',
                  style: TextStyle(fontSize: 18),
                ),
                Wrap(
                  spacing: 12,
                  children: [
                    FilledButton(
                      onPressed: () async {
                        final report = widget.report;
                        await Clipboard.setData(ClipboardData(text: report));
                        if (mounted) setState(() => _copied = report);
                      },
                      child: Text(
                        _copied == widget.report ? 'Copied' : 'Copy error',
                      ),
                    ),
                    if (widget.onContinue != null)
                      TextButton(
                        onPressed: widget.onContinue,
                        child: const Text('Continue anyway'),
                      ),
                  ],
                ),
                Text(
                  widget.report,
                  style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
