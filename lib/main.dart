// this file tries to only concern itself with the core logic of the app. Anything whose functionality would be obvious just from its name/context but can't be fully modularized will be in boring.dart. Main and Boring aren't separable, so why separate them? I guess you could say main is like a "best of" of the code.

import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:async';
import 'dart:async' as async;
import 'dart:ui';

import 'package:collection/collection.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:dynamic_color/dynamic_color.dart';
import 'package:makos_timer/platform_notifications.dart';
import 'package:flutter_refresh_rate_control/flutter_refresh_rate_control.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:improved_wrap/improved_wrap.dart';
// hide tau because boring.dart already defines one.
import 'package:just_liquid_glass/just_liquid_glass.dart';
// imported as because there's a name collision with Column, lmao
import 'package:drift/drift.dart' as drift;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter/scheduler.dart' hide Priority;
import 'package:flutter/services.dart';
import 'package:hsluv/extensions.dart';
import 'package:makos_timer/platform_audio.dart';
import 'package:hsluv/hsluvcolor.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:makos_timer/background_service_stuff.dart';
import 'package:makos_timer/boring.dart';
import 'package:makos_timer/boring.dart' as boring;
import 'package:makos_timer/crank_game.dart';
import 'package:makos_timer/trainscape.dart'
    show TrainscapeLevelScreen, trainscapeName, unlockAllTrainscapeMenus;
// import 'package:makos_timer/journeying_game.dart';
import 'package:makos_timer/database.dart';
import 'package:makos_timer/launch_errors.dart';
import 'package:makos_timer/size_reporter.dart';
import 'package:makos_timer/timer_intent.dart';
import 'package:makos_timer/mobj.dart';
import 'package:makos_timer/type_help.dart';
import 'package:provider/provider.dart';
import 'package:screen_corner_radius/screen_corner_radius.dart';
import 'package:animove/animove.dart';
import 'package:signals/signals_flutter.dart';
import 'package:uuid/v4.dart';

const maxFreeTimerUses = 81;
const maxFreeTimerUsersCritical = 108;

Future<void> deleteDatabase() async {
  final directory = await getApplicationSupportDirectory();
  final file = File(p.join(directory.path, '$databaseName.sqlite'));
  await file.delete();
  debugPrint("CRITICAL: deleted database file as commanded");
}

Future<void> torchDatabase(TheDatabase db) async {
  debugPrint('CRITICAL ERROR: Clearing all data from the database!');
  await db.kVs.deleteAll();
}

// think about this later after spawning a foreground task
// Future<DriftIsolate> createIsolateManually() async {
//   final receiveIsolate = ReceivePort('receive drift isolate handle');
//   await Isolate.spawn<SendPort>((message) async {
//     final server = DriftIsolate.inCurrent(() {
//       // Again, this needs to return the LazyDatabase or the connection to use.
//     });

//     // Now, inform the original isolate about the created server:
//     message.send(server);
//   }, receiveIsolate.sendPort);

//   final server = await receiveIsolate.first as DriftIsolate;
//   receiveIsolate.close();
//   return server;
// }

final sharedDriftIsolateName = "sharedDrift";

const bool debugging = true;

const databaseName = 'mako_timer_db';

const double defaultTimerOutline = 7;
const double timerGap = 11;
// might make this user-configurable
final Signal<double> timerWidgetRadius = Signal(24);

const double standardLineWidth = 6;

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();
final GlobalKey<ScaffoldMessengerState> globalScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

final GlobalKey configButtonKey = GlobalKey();

const backingCornerRounding = 0.6;

/// A common thickness for thick lines
const makoLineThickness = 8.0;

const double standardShadowRadius = 60;

const double standardShadowOpacity = 0.14;

Widget fittedPlayIcon(color) => PaintedPlayIcon(size: 10, color: color);

/// Was supposed to be a custom Hero flight shuttle builder with 60ms delay, but I it looks like it does nothing, I can't see how the movement part of the animation would be affected by this, it would only affect an animation over the hero widget
/// should have been a builder for createRectTween instead
Widget delayedHeroFlightShuttleBuilder(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection flightDirection,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  final delayedAnimation = CurvedAnimation(
    parent: animation,
    curve: const Interval(0.3, 1.0, curve: Curves.fastOutSlowIn),
  );

  // Get the child from the destination hero
  final Widget toHeroChild = (flightDirection == HeroFlightDirection.push)
      ? (toHeroContext.widget as Hero).child
      : (fromHeroContext.widget as Hero).child;

  return AnimatedBuilder(
    animation: delayedAnimation,
    builder: (context, child) {
      return toHeroChild;
    },
  );
}

Future<void> initializeDatabase() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = TheDatabase();
  // the db will be accessed via this singleton from then on
  // initialize version one of the db
  await MobjRegistry.initialize(db);
  final fversion = Mobj.getOrCreate(
    dbVersionID,
    type: IntType(),
    initial: () => 0,
    debugLabel: "version",
  );
  await Future.wait(<Future>[
    Mobj.getOrCreate(
      timerListID,
      type: ListType(StringType()),
      initial: () => <MobjID>[],
    ),
    Mobj.getOrCreate(
      transientTimerListID,
      type: ListType(StringType()),
      initial: () => <MobjID>[],
    ),
    Mobj.getOrCreate(
      binListID,
      type: ListType(StringType()),
      initial: () => <MobjID>[],
    ),
    Mobj.getOrCreate(nextHueID, type: DoubleType(), initial: () => 0.252),
    Mobj.getOrCreate(
      isRightHandedID,
      type: BoolType(),
      initial: () => true,
      debugLabel: "is right handed",
    ),
    Mobj.getOrCreate(
      padVerticallyAscendingID,
      type: BoolType(),
      initial: () => false,
      debugLabel: "pad vertically ascending",
    ),
    Mobj.getOrCreate(
      padLandscapeID,
      type: BoolType(),
      initial: () => false,
      debugLabel: "pad landscape",
    ),
    Mobj.getOrCreate(
      systemTimerFontID,
      type: BoolType(),
      initial: () => false,
      debugLabel: "system timer font",
    ),
    Mobj.getOrCreate(
      liquidGlassOnID,
      type: BoolType(),
      initial: () => Platform.isIOS || Platform.isMacOS,
      debugLabel: "liquid glass on",
    ),
    Mobj.getOrCreate(
      continuousCornersID,
      type: BoolType(),
      initial: () => continuousCornersDefault,
      debugLabel: "continuous corners",
    ),
    Mobj.getOrCreate(
      bouncyAnimationsID,
      type: BoolType(),
      initial: () => Platform.isIOS,
      debugLabel: "bouncy animations",
    ),
    Mobj.getOrCreate(
      liquidBirthAnimationID,
      type: BoolType(),
      initial: () => false,
      debugLabel: "liquid birth animation",
    ),
    Mobj.getOrCreate(
      materialYouID,
      type: BoolType(),
      initial: () =>
          Platform.isAndroid || Platform.isWindows || Platform.isLinux,
      debugLabel: "material you",
    ),
    Mobj.getOrCreate(
      selectedAudioID,
      type: AudioInfoType(),
      initial: () => PlatformAudio.assetSounds[0],
      debugLabel: "selected audio",
    ),
    Mobj.getOrCreate(
      hasSelectedAudioID,
      type: BoolType(),
      initial: () => false,
      debugLabel: "has selected audio",
    ),
    Mobj.getOrCreate(
      persistentAlarmModeID,
      type: BoolType(),
      initial: () => false,
      debugLabel: "persistent alarm mode",
    ),
    Mobj.getOrCreate(
      timeFirstUsedApp,
      type: DateTimeType(),
      initial: () => DateTime.now(),
      debugLabel: "first used app",
    ),
    Mobj.getOrCreate(
      hasCreatedTimerID,
      type: BoolType(),
      initial: () => false,
      debugLabel: "has created timer",
    ),
    Mobj.getOrCreate(
      exitedSetupID,
      type: BoolType(),
      initial: () => false,
      debugLabel: "left setup",
    ),
    Mobj.getOrCreate(
      completedSetupID,
      type: BoolType(),
      initial: () => false,
      debugLabel: "completed setup",
    ),
    Mobj.getOrCreate(
      buttonSpanID,
      type: DoubleType(),
      initial: () => 60.0,
      debugLabel: "button span",
    ),
    Mobj.getOrCreate(
      buttonScaleDialOnID,
      type: BoolType(),
      initial: () => false,
      debugLabel: "button scale dial on",
    ),
    Mobj.getOrCreate(
      crankGameWinMessageIndexID,
      type: IntType(),
      initial: () => 0,
      debugLabel: "crank game win message index",
    ),
    Mobj.getOrCreate(
      trainscapeProgressID,
      type: MapType(StringType(), IntType()),
      initial: () => <String, int>{},
      debugLabel: "trainscape progress",
    ),
    Mobj.getOrCreate(
      usedDragActionRecordID,
      type: IntType(),
      initial: () => 0,
      debugLabel: "used drag action count",
    ),
    Mobj.getOrCreate(
      usedMenuCountID,
      type: IntType(),
      initial: () => 0,
      debugLabel: "used menu count",
    ),
    Mobj.getOrCreate(
      hintGetsCompositeTimersID,
      type: BoolType(),
      initial: () => false,
      debugLabel: "has created cycle timer",
    ),
    Mobj.getOrCreate(
      numberOfTimersCreatedID,
      type: IntType(),
      initial: () => 0,
      debugLabel: "number of timers created",
    ),
    Mobj.getOrCreate(
      realishTimerUsesID,
      type: IntType(),
      initial: () => 0,
      debugLabel: "realish timer uses",
    ),
    Mobj.getOrCreate(
      paymentNotRequiredID,
      type: BoolType(),
      initial: () => true,
      debugLabel: "payment not required",
    ),
    Mobj.getOrCreate(
      autodeleteModeID,
      type: IntType(),
      initial: () => AutodeleteMode.bin.index,
      debugLabel: "autodelete mode",
    ),
    Mobj.getOrCreate(
      openedSpecialTimerMenuID,
      type: IntType(),
      initial: () => 0,
      debugLabel: "opened special timer menu",
    ),
    fversion,
  ]);
}

const mainNotificationPortName = 'main_notification';
ReceivePort? notificationResponseReceivePort;

/// Pays, at a moment nobody is looking, a cost that otherwise lands on the
/// first screen with selectable text on it.
///
/// Every [SelectableRegion] (so every [SelectionArea], and every
/// `selectable: true` markdown body) asks Android in its `initState` which
/// `ACTION_PROCESS_TEXT` activities exist, to fill in its selection toolbar.
/// That's a PackageManager query, it takes a quarter of a second the first time
/// a process makes one, and since Flutter runs the Dart UI thread merged with
/// Android's main thread, it blocks the isolate outright — a ~250ms freeze on
/// the frame where that screen appears. The OS caches the answer, so making the
/// same query early makes every later one cheap.
///
/// Deferred past the first frame so it doesn't hold up startup instead, and
/// past a further second so it doesn't land in the middle of whatever the timer
/// screen does on arrival.
void warmTextSelection() {
  if (!Platform.isAndroid) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    Future<void>.delayed(const Duration(seconds: 1), () {
      DefaultProcessTextService().queryTextActions();
    });
  });
}

void main() async {
  // await deleteDatabase();
  WidgetsFlutterBinding.ensureInitialized();
  catchLaunchErrors();
  SignalsObserver.instance = null;
  // failing to get the corner radius or the refresh rate is worth reporting but shouldn't prevent the app from starting. — Opus 5.6
  final cornerRadiusWaiting = _loadCornerRadius().then<void>(
    (_) {},
    onError: reportLaunchError,
  );
  // warm the glass shader programs so the first ring can render as glass rather
  // than an unmasked child for a few frames.
  GlassLayer.precache();
  warmTextSelection();
  try {
    await Future.wait([
      // wait for the corner radius, but don't wait too long, we can render with a false one and update later if we have to
      Future.any(<Future<void>>[
        cornerRadiusWaiting,
        Future<void>.delayed(const Duration(milliseconds: 200)),
      ]),
      FlutterRefreshRateControl().requestHighRefreshRate().then<void>(
        (_) {},
        onError: (Object e, StackTrace st) {
          // the plugin is deliberately missing on android 11, see MainActivity.kt — Opus 5.6
          if (e is! MissingPluginException) reportLaunchError(e, st);
        },
      ),
      initializeDatabase(),
      Future(() async {
        notificationResponseReceivePort = ReceivePort();
        // tombstone: registerPortWithName doesn't work if there's already a port with that name, so when main died and then was reborn, this registration would fail. So you have to removePortWithMapping first.
        IsolateNameServer.removePortNameMapping(mainNotificationPortName);
        IsolateNameServer.registerPortWithName(
          notificationResponseReceivePort!.sendPort,
          mainNotificationPortName,
        );
        notificationResponseReceivePort!.listen((message) {
          if (message == 'dismissAlarms') {
            debugPrint("main message to dismissAlarms");
            globalTimerHolm?.dismissAlarms();
          } else if (message == 'ready') {
            // The foreground task finished starting and registered its port; send
            // it anything we buffered while it was coming up.
            flushBufferedTaskMessages();
          }
        });
        await PlatformNotifications.ensureChannel(
          channelKey: completionChannelKey,
          channelName: 'Timer Completion',
          channelDescription: 'Notifications when timers complete',
        );
        // Dismissing or acting on a completion notification dismisses the alarm.
        PlatformNotifications.setActionListener(_sendDismissAlarms);
      }),
      TimerIntents.listen(receiveTimerIntent),
      // eager, and with a timeout, because otherwise anything that hung would leave the user on the splash screen with no error. — Opus 5.6
    ], eagerError: true).timeout(const Duration(seconds: 30));
  } catch (e, st) {
    reportLaunchError(e, st);
    runApp(const LaunchErrorGate());
    return;
  }
  runApp(const LaunchErrorGate(child: TimersApp()));
}

/// Timer intents that haven't been acted on yet. A cold start from the intent is
/// the normal case, so they routinely arrive before there's a screen to act on
/// them; [TimerScreenState] drains this once it's laid out.
final List<TimerIntentRequest> pendingTimerIntents = [];
void Function()? _timerIntentDrain;

void receiveTimerIntent(TimerIntentRequest request) {
  pendingTimerIntents.add(request);
  _timerIntentDrain?.call();
}

void _sendDismissAlarms() {
  IsolateNameServer.lookupPortByName(mainNotificationPortName)
      ?.send('dismissAlarms');
  IsolateNameServer.lookupPortByName(foregroundServicePortName)
      ?.send('dismissAlarms');
}

/// Drives the persistent notification from the main isolate while the app is
/// backgrounded-but-alive (see the effect in TimerScreenState). A no-op natively
/// if the service isn't running.
async.Timer? _mainBgNotificationTimer;
void _updateBackgroundedNotification() {
  final holm = globalTimerHolm;
  if (holm == null) return;
  final n = buildTimersNotification(holm);
  if (n != null) {
    ForegroundControl.update(title: n.title, text: n.text);
  }
}

final Signal<bool> isBackgrounded = Signal(false);

/// how many times the special-timer menu must be opened before the label
/// tutorial stops showing. See [openedSpecialTimerMenuID].
/// disabled for now, looks bad, doesn't contribute much, the amount of work it would require to make it look seamless is quite large, it would have to start labels evenly spaced and lerp when one's selected, and also translate velocity from the global animation to the individual ones
const int specialTimerMenuMaxRequired = -1;

/// Tutorial spring for the special-timer menu: while the user is still learning
/// it (the [openedSpecialTimerMenuID] counter hasn't yet run out), each open
/// splays out every item's label. Its value is maxed in with each item's own
/// label spring in [DragActionRingState] — but only for items that are actually
/// visible — and it's reversed the moment the user selects an item. Global
/// because it's driven from the menu button's pan-down (in [TimerScreenState])
/// yet read by the ring's label rendering. Lazily created with a vsync in
/// [TimerScreenState.initState].
LabelSpring? tutorialShowLabelsAnimation;

/// The ids of timers that are currently counting down or going off — i.e. the
/// timers that give the foreground service a reason to exist. Maintained
/// reactively by [TimerHolm.enlivenTimer], so it works identically over the
/// main isolate's [globalTimerHolm] and over the service isolate's own
/// TimerHolm (each isolate has its own copy of these statics).
///
/// A list rather than a set: it's expected to stay small (linear scans win on
/// cache coherence at this size), and keeping insertion order is mildly nice.
final Signal<List<MobjID<TimerData>>> activeTimers = Signal([]);
final Computed<bool> someTimerActive = Computed(
  () => activeTimers.value.isNotEmpty,
);

/// Whether the persistent foreground-service notification should be open.
/// It's only pointless when the app is hidden (alive but not in front of the
/// user) and nothing is running, so: open iff the app is in the foreground OR a
/// timer is active. Driven into the actual service by an effect in the main
/// isolate (starts/stops it) and a stop-only effect in the service isolate.
final Computed<bool> foregroundServiceOpen = Computed(
  () => !isBackgrounded.value || someTimerActive.value,
);

TimerHolm? globalTimerHolm;

/// this is in charge of running timer sounds in response to changes to the timer list
/// eventually it will be responsible for doing repeat timer logic
/// ideally the background thread would also use it
class TimerHolm {
  late JukeBox jukeBox;
  final Mobj<List<MobjID<TimerData>>> list;
  Map<MobjID<TimerData>, TimerTrack> tracking = {};
  // initialized to a high number to make sure that notifications from the main thread wont id collide with notifications from the background thread
  int _notificationIdCounter = 200000;

  late EffectCleanup _backgroundedReaction;

  /// Null while stood down, which is also what makes [enliven] idempotent —
  /// subscribing twice would leak the first subscription and double every
  /// timer's handling. — Opus 5
  StreamSubscription<Mobj<TimerData>>? _newTimerReaction;
  late QuerySet<TimerData> allTimers;
  TimerHolm({
    required this.list,
    required this.jukeBox,
    bool dismissOnForeground = true,
    DateTime? fastForwardTo,
  }) {
    allTimers = MobjRegistry.createQuerySet(TimerDataType());
    if (fastForwardTo != null) _fastForwardAll(fastForwardTo);
    enliven();
    _backgroundedReaction = effect(() {
      if (dismissOnForeground && !isBackgrounded.value) {
        dismissAlarms();
      }
    });
  }

  /// Subscribes every timer, arming its alarms from whatever state it's in.
  void enliven() {
    if (_newTimerReaction != null) return;
    // runs every time a new timer is created or loaded
    _newTimerReaction = allTimers.forAll((mobj) {
      if (!tracking.containsKey(mobj.id)) {
        final tt = TimerTrack()..mobj = mobj;
        tracking[mobj.id] = tt;
        tt.subscription = enlivenTimer(tt, mobj, jukeBox);
      }
    });
  }

  /// Drops every subscription and pending alarm, leaving the mobjs alone.
  void unenliven() {
    _newTimerReaction?.cancel();
    _newTimerReaction = null;
    for (final id in tracking.keys.toList()) {
      stopTracking(id);
    }
  }

  /// iOS caps an app at 64 pending notifications. The cap is ours alone and we
  /// replace the whole set each time, so all 64 are available — the last is held
  /// back to say we ran out rather than going quiet without explanation.
  static const _notificationSlots = 64;

  /// Nothing of ours runs while iOS has us suspended or backgrounded, so a backgrounded alarm
  /// only sounds if the OS was told in advance. Works by repeatedly taking the soonest
  /// event across every running timer until the iOS notification limit is reached.
  void scheduleBackgroundAlarms() {
    final now = DateTime.now();
    final streams = <Iterator<({DateTime at, Mobj<TimerData> timer})>>[];
    for (final id in list.peek() ?? const []) {
      final mobj = Mobj.seekTypedAlreadyLoaded(id, TimerDataType());
      if (mobj == null || !(mobj.peek()?.isRunning ?? false)) continue;
      final fires = upcomingFires(mobj).iterator;
      if (fires.moveNext()) streams.add(fires);
    }

    final items = <Map<String, Object?>>[];
    DateTime? ranOutAt;

    while (streams.isNotEmpty) {
      var soonest = 0;
      for (var i = 1; i < streams.length; i++) {
        if (streams[i].current.at.isBefore(streams[soonest].current.at)) {
          soonest = i;
        }
      }
      final fire = streams[soonest].current;
      if (items.length >= _notificationSlots - 1) {
        ranOutAt = fire.at;
        break;
      }
      // the stage that's going off, not the timercule containing it: they sound
      // different from one another and are named separately
      final d = fire.timer.peek();
      final delay = fire.at.difference(now);
      if (!delay.isNegative) {
        items.add({
          'identifier': '${fire.timer.id}#${items.length}',
          'seconds': delay.inMilliseconds / 1000.0,
          'title': 'timer complete',
          'subtitle': d == null ? null : _completionSubtitle(d),
          'soundUri': d == null ? null : _audioForTimer(d).url,
        });
      }
      if (!streams[soonest].moveNext()) streams.removeAt(soonest);
    }

    if (ranOutAt != null) {
      items.add({
        'identifier': 'slots-exhausted',
        'seconds': ranOutAt.difference(now).inMilliseconds / 1000.0,
        'title': 'notification limit reached',
        'subtitle': 'iOS prevents us from cycling indefinitely, you must open the app to continue',
        'soundUri': null,
      });
    }

    PlatformNotifications.scheduleCompletions(items);
  }

  void _fastForwardAll(DateTime to) {
    for (final id in list.peek() ?? const []) {
      final mobj = Mobj.seekTypedAlreadyLoaded(id, TimerDataType());
      if (mobj != null) fastForwardTimer(mobj, to);
    }
  }

  void dismissAlarms() {
    jukeBox.stopAudio();
    debugPrint("dismissAlarms");
    PlatformNotifications.cancelAll();
    for (final tt in tracking.values) {
      debugPrint("dismissing alarm ${tt.mobj?.id}");
      final d = tt.mobj?.peek();
      if (d != null && d.isGoingOff) {
        tt.mobj!.value = d.withChanges(isGoingOff: false);
        tt.vibrationRepeatTimer?.cancel();
        tt.vibrationRepeatTimer = null;
      }
    }
  }

  /// What to say after "timer complete", or null when there's nothing worth
  /// adding. A persistent alarm is still going and wants acknowledging, so it
  /// says so; an ordinary one has finished sounding by the time this is read,
  /// and what's useful then is which timer it was. — Opus 5
  String? _completionSubtitle(TimerData d) {
    if (d.title != null && d.title!.isNotEmpty) {
      return d.title;
    }
    final persistent =
        d.persistentAlarm ??
        (Mobj.getAlreadyLoaded(persistentAlarmModeID, BoolType()).peek() ??
            false);
    if (persistent) return 'tap to dismiss';
    return d.digits.isEmpty ? null : formatTime(d.digits);
  }

  Future<void> _sendCompletionNotification(TimerTrack tt) async {
    debugPrint("_sendCompletionNotification");
    final d = tt.mobj?.peek();
    await PlatformNotifications.showCompletion(
      id: _notificationIdCounter++,
      channelKey: completionChannelKey,
      title: 'timer complete',
      subtitle: d == null ? null : _completionSubtitle(d),
      soundUri: d == null ? null : _audioForTimer(d).url,
    );
  }

  void stopTracking(MobjID id) {
    final tt = tracking[id];
    if (tt == null) {
      return;
    }
    tt.completionTimer?.cancel();
    tt.completionTimer = null;
    tt.startAlarmTimer?.cancel();
    tt.startAlarmTimer = null;
    tt.subscription?.call();
    tt.subscription = null;
    tt.mobj = null;
    tracking.remove(id);
  }

  AudioInfo _audioForTimer(TimerData d) =>
      d.soundEffect ??
      Mobj.getAlreadyLoaded(selectedAudioID, AudioInfoType()).value!;

  void _timerStartAlarm(TimerTrack tt, Mobj<TimerData> mobj) {
    tt.startAlarmTimer = null;
    vibrateAlertOnce();
    jukeBox.playAudio(_audioForTimer(mobj.peek()!));
  }

  void _timerGoesOff(TimerTrack tt, Mobj<TimerData> mobj) {
    final d = mobj.value!;
    tt.completionTimer = null;
    if (totalDuration(d) > 30) {
      final realishTimerUses = Mobj.getAlreadyLoaded(
        realishTimerUsesID,
        IntType(),
      );
      realishTimerUses.value = realishTimerUses.value! + 1;
    }
    // No dart runs while iOS has us suspended, so on resume every completion we
    // slept through arrives at once. Those already went off as notifications, so
    // catching up should move state without making a sound. — Opus 5
    final span = totalDuration(d);
    final due = span.isFinite
        ? d.startTime.add(Duration(microseconds: (span * 1000000).round()))
        : null;
    if (due != null &&
        DateTime.now().difference(due) > const Duration(seconds: 3)) {
      mobj.value = d.withRunningState(TimerData.completed);
      returnAndContinueParent(mobj);
      return;
    }
    if (d.soundsOnStart) {
      // alarm already played at start; complete silently
      mobj.value = d.withRunningState(TimerData.completed);
      returnAndContinueParent(mobj);
      return;
    } else {
      vibrateAlertOnce();
      final audio = _audioForTimer(d);
      final persistentAlarmMode =
          Mobj.getAlreadyLoaded(persistentAlarmModeID, BoolType()).value ??
          false;
      if (isBackgrounded.peek() && (d.persistentAlarm ?? persistentAlarmMode)) {
        // then it needs to send a notification and scream repeatedly until acknowledged
        jukeBox.playAudioLooping(audio);
        mobj.value = d
            .withRunningState(TimerData.completed)
            .withChanges(isGoingOff: true);
        tt.vibrationRepeatTimer?.cancel();
        tt.vibrationRepeatTimer = async.Timer.periodic(
          const Duration(seconds: 8),
          (_) => vibrateAlertOnce(),
        );
        _sendCompletionNotification(tt);
      } else {
        jukeBox.playAudio(audio);
        mobj.value = d.withRunningState(TimerData.completed);
        // ios can't play audio from a suspended app, so a backgrounded
        // completion is only heard through the notification scheduled on the
        // way out — which is already pending, so there's nothing to post here.
        // — Opus 5
      }
      // actuate any parent timers
      returnAndContinueParent(mobj);
    }
  }

  /// calls the next timer in the chain and such
  /// it's kind of like the reverse of a program stack, like we're going to be creating a lot of unnecessary stack frames that don't mean anything and don't do anything on unwind. I considered rearranging this to use a more conventional interpreter structure but it just wasn't necessary.
  static void returnAndContinueParent(Mobj<TimerData> childMobj) {
    final child = childMobj.peek();
    if (child?.parentId == null) return;

    final parentMobj = Mobj.seekTypedAlreadyLoaded(
      child!.parentId!,
      TimerDataType(),
    );
    // if the parent isn't a timer, can't be actuated
    if (parentMobj == null) return;
    TimerData parent = parentMobj.peek()!;

    switch (parent.kind) {
      case TimerKind.series:
      case TimerKind.loop:
        final childIdx = parent.children.indexOf(childMobj.id);
        while (true) {
          final nextIdx = (childIdx + 1) % parent.children.length;
          if (parent.kind != TimerKind.loop && nextIdx == 0) {
            parentMobj.value = parent.withChanges(
              runningState: TimerData.completed,
              completedRecently: true,
            );
            return returnAndContinueParent(parentMobj);
          } else {
            bool timerComplete = startTimer(
              parentMobj,
              reset: false,
              suggestedStart: nextIdx,
            );
            if (!timerComplete) {
              return;
            } else if (nextIdx == childIdx) {
              // breaks out of instant loops
              parentMobj.value = parent.withChanges(
                runningState: TimerData.completed,
                completedRecently: true,
              );
              return returnAndContinueParent(parentMobj);
            }
          }
        }
      case TimerKind.parallelStartJustified:
        final allCompleted = parent.children.every(
          (id) =>
              Mobj.getAlreadyLoaded(id, TimerDataType()).peek()?.isCompleted ??
              false,
        );
        if (allCompleted) {
          parentMobj.value = parent.withChanges(
            runningState: TimerData.completed,
            completedRecently: true,
          );
          returnAndContinueParent(parentMobj);
        }
      // parallelEndJustified: completion is handled by TimerTrack.completionTimer in enlivenTimer
      default:
        break;
    }
  }

  static Future<void> _destroyMaybeUnloadedTimer(MobjID<TimerData> id) async {
    final Mobj<TimerData> m;
    try {
      m = await Mobj.fetch(id, type: TimerDataType());
    } catch (_) {
      // no such row; it was already destroyed
      return;
    }
    final t = m.value;
    m.value = null;
    if (t != null && t.isComposite) {
      for (MobjID c in t.children) {
        unawaited(_destroyMaybeUnloadedTimer(c));
      }
    }
  }

  /// how each timer is subscribed to and responded to, imbued with spirit and voice
  /// I'm not sure how I really feel about this approach, where everything is reactions. There are many situations where we had to fully understand how this reaction converges with itself when it causes reactions in the process of doing its thing. Yet, there was always a way to make it converge.
  void Function() enlivenTimer(
    TimerTrack tt,
    Mobj<TimerData> mobj,
    JukeBox jukeBox,
  ) {
    // once null always null
    if (mobj.peek() == null) {
      return () {};
    }
    TimerData? prev;
    return effect(() {
      final TimerData? d = mobj.value;
      // completedRecently keeps a timer "active" so the foreground service (and
      // its notification) sticks around after completion — showing "completed"
      // and not cutting off the completion sound — until the user revisits the
      // app, at which point the timer widget acknowledges it (clears the flag).
      final active =
          d != null && (d.isRunning || d.isGoingOff || d.completedRecently);
      final present = activeTimers.peek().contains(mobj.id);
      if (active && !present) {
        activeTimers.value = [...activeTimers.peek(), mobj.id];
      } else if (!active && present) {
        activeTimers.value = copyWithout(
          activeTimers.peek(),
          (m) => m == mobj.id,
        );
      }
      if (d == null) {
        // delete its children too if it has any. One destroyed out of the bin
        // may never have had its children loaded.
        if (prev?.isComposite ?? false) {
          for (final childId in prev!.children) {
            unawaited(_destroyMaybeUnloadedTimer(childId));
          }
        }
        //remove it from its parent
        final parent = Mobj.seekTypedsAlreadyLoaded(prev!.parentId!, [
          TimerDataType(),
          ListType(StringType()),
        ]);
        if (parent != null && parent.peek() != null) {
          writeBackChildren(
            parent,
            childrenOf(parent).toList()..remove(mobj.id),
          );
        }
        stopTracking(mobj.id);
      } else {
        if (prev?.isRunning != d.isRunning) {
          switch (d.kind) {
            case TimerKind.timer:
              // delete most of this, this should be handled by the thing that triggers the change in state, since it needs to propagate in one direction or another, without stepping on itself, which may be possible with effects, but effects make it less clear what's happening
              if (d.isRunning) {
                tt.startAlarmTimer?.cancel();
                tt.completionTimer?.cancel();
                final total = Duration(
                  microseconds: (totalDuration(d) * 1000000).round(),
                );
                final elapsed = DateTime.now().difference(d.startTime);
                if (d.soundsOnStart) {
                  // fire start alarm when startTime arrives (startTime is in the future by the delay)
                  final timeUntilStart = d.startTime.difference(DateTime.now());
                  tt.startAlarmTimer = async.Timer(
                    timeUntilStart.isNegative ? Duration.zero : timeUntilStart,
                    () => _timerStartAlarm(tt, mobj),
                  );
                }
                tt.completionTimer = async.Timer(
                  Duration(
                    milliseconds: (total - elapsed).inMilliseconds.ceil(),
                  ),
                  () => _timerGoesOff(tt, mobj),
                );
              } else {
                tt.startAlarmTimer?.cancel();
                tt.startAlarmTimer = null;
                tt.completionTimer?.cancel();
                tt.completionTimer = null;
              }
            case TimerKind.parallelEndJustified:
              // an endless child makes the whole thing endless, so there's no
              // completion to schedule — Opus 5
              if (d.isRunning && totalDuration(d).isFinite) {
                tt.completionTimer?.cancel();
                final total = Duration(
                  microseconds: (totalDuration(d) * 1000000).round(),
                );
                final elapsed = DateTime.now().difference(d.startTime);
                tt.completionTimer = async.Timer(
                  Duration(
                    milliseconds: (total - elapsed).inMilliseconds.ceil(),
                  ),
                  () => _timerGoesOff(tt, mobj),
                );
              } else {
                tt.completionTimer?.cancel();
                tt.completionTimer = null;
              }
            // tombstone: the reason timercule behaviors are handled by togglePlaying methods is that when we were handling them here, the reaction would get in its own way. Starting a timer in a timercule parent would also start the parent, which would then start the first child, and pause all others, which may then again cycle or something, I don't know, I don't think it did cycle, but things weren't working right, and it was hard to reason about a pure reactive approach, so I decided to just use methods.
            default:
          }
        }

        if (d.isComposite && d.children.isNotEmpty) {
          Mobj.getAlreadyLoaded(hintGetsCompositeTimersID, BoolType()).value =
              true;
        }
      }
      prev = d;
    });
  }

  void dispose() {
    _backgroundedReaction();
    _newTimerReaction?.cancel();
    _newTimerReaction = null;
    allTimers.dispose();
    for (final tt in tracking.values) {
      tt.completionTimer?.cancel();
      tt.startAlarmTimer?.cancel();
      tt.vibrationRepeatTimer?.cancel();
      tt.subscription?.call();
    }
    // Drop this holm's timers from the global active list (the subscriptions
    // are gone, so their enlivenTimer effects won't clean themselves up).
    activeTimers.value = [...activeTimers.peek()]
      ..removeWhere(tracking.containsKey);
    tracking.clear();
  }
}

/// Puts the whole timercule [ki] belongs to back to its start, not just [ki].
///
/// A member has no run of its own to rewind: where the structure stands is the
/// composite's startTime, and rewinding one member while the composite runs on
/// leaves that startTime describing a run that never happened — which the next
/// [fastForwardTimer] faithfully restores, undoing the reset. — Opus 5
void resetTimer(MobjID ki) {
  _resetSubtree(rootTimer(Mobj.getAlreadyLoaded(ki, TimerDataType())));
}

void _resetSubtree(Mobj<TimerData> mobj) {
  mobj.value = mobj.peek()!.withChanges(
    ranTime: Duration.zero,
    runningState: TimerData.completed,
    startTime: DateTime.now(),
    completedRecently: false,
  );
  for (final childId in mobj.peek()!.children) {
    final child = Mobj.seekTypedAlreadyLoaded(childId, TimerDataType());
    if (child != null) _resetSubtree(child);
  }
}

class TimerTrack {
  Function()? subscription;
  async.Timer? completionTimer;
  async.Timer? startAlarmTimer;
  async.Timer? vibrationRepeatTimer;
  Mobj<TimerData>? mobj;
}

/// Toggle this timer and propagate to children and parents via Mobj graph.
/// Returns whether the timer is now running.
bool toggleRunning(Mobj<TimerData> mobj, {bool reset = false}) {
  // decide based on the rootmost ancestor's state, not the clicked timer's,
  // so play/pause act on the whole structure coherently
  final root = rootTimer(mobj);
  final wasRunning = root.peek()!.isRunning;
  final nowRunning = !wasRunning;

  if (nowRunning) {
    playTimer(root, reset: reset);
  } else {
    pauseTimer(root, reset: reset);
  }

  return nowRunning;
}

/// walk up to the rootmost ancestor (the topmost loaded timer with no parent)
Mobj<TimerData> rootTimer(Mobj<TimerData> mobj) {
  Mobj<TimerData> a = mobj;
  while (true) {
    final d = a.peek()!;
    if (d.parentId == null) break;
    final parentMobj = Mobj.seekTypedAlreadyLoaded(
      d.parentId!,
      TimerDataType(),
    );
    if (parentMobj == null) break;
    a = parentMobj;
  }
  return a;
}

void playTimer(Mobj<TimerData> mobj, {required bool reset}) {
  // ignores return value because there's no parent to return and continue within
  startTimer(rootTimer(mobj), reset: reset);
}

void pauseTimer(Mobj<TimerData> mobj, {required bool reset}) {
  _pauseTimer(rootTimer(mobj), reset: reset);
}

/// Moves [mobj] to the state it should hold at [to], for when we've been
/// suspended and no dart ran. Must happen before enlivening: the completion
/// timers enlivening arms are computed from whatever state it finds, so running
/// it after would leave stale ones to race the corrected ones. Silent by
/// design — everything it skips past already went off as a notification.
/// — Opus 5
void fastForwardTimer(Mobj<TimerData> mobj, DateTime to) {
  final d = mobj.peek();
  if (d == null || !d.isRunning) return;
  final total = totalDuration(d);
  final elapsed = to.difference(d.startTime).inMicroseconds / 1000000.0;
  if (elapsed <= 0) return;

  switch (d.kind) {
    case TimerKind.stopwatch:
      return;
    case TimerKind.timer:
      if (elapsed >= total) {
        mobj.value = _completed(d);
      }
    case TimerKind.loop:
      // Where a cycle sits is elapsed modulo one lap, rather than however many
      // laps we slept through. A lap containing another cycle never comes back
      // around, so there's nothing to take a modulus of and we walk it straight
      // through instead, landing inside the inner cycle. — Opus 5
      final lap = lapDuration(d);
      if (lap <= 0) return;
      _fastForwardSequence(d, lap.isFinite ? elapsed % lap : elapsed, to);
    case TimerKind.series:
      if (elapsed >= total) {
        for (final id in d.children) {
          final c = Mobj.seekTypedAlreadyLoaded(id, TimerDataType());
          if (c?.peek() != null) c!.value = _completed(c.peek()!);
        }
        mobj.value = _completed(d);
      } else {
        _fastForwardSequence(d, elapsed, to);
      }
    case TimerKind.parallelStartJustified:
    case TimerKind.parallelEndJustified:
      for (final id in d.children) {
        final c = Mobj.seekTypedAlreadyLoaded(id, TimerDataType());
        if (c != null) fastForwardTimer(c, to);
      }
      if (elapsed >= total) {
        mobj.value = _completed(d);
      }
  }
}

/// Not withChanges: reaching completed also has to settle ranTime to the full
/// duration, or [TimerData.transpired] still reads as barely started and the pie
/// draws empty. — Opus 5
TimerData _completed(TimerData d) => d.withRunningState(TimerData.completed);

/// Places a series/loop at [pos] seconds into one pass of its children.
void _fastForwardSequence(TimerData parent, double pos, DateTime to) {
  var remaining = pos;
  var placed = false;
  for (final id in parent.children) {
    final child = Mobj.seekTypedAlreadyLoaded(id, TimerDataType());
    final cd = child?.peek();
    if (child == null || cd == null) continue;
    if (placed) {
      // only the ones still claiming to run need shutting off; leaving the rest
      // alone keeps them completed, which is what a member not yet reached this
      // pass looks like. Marking them paused instead would leave several members
      // claiming to be the resume point that [_startChildren] then has to choose
      // between. — Opus 5
      if (cd.isRunning) child.value = _completed(cd);
    } else {
      final td = totalDuration(cd);
      if (remaining < td) {
        child.value = cd.withChanges(
          runningState: TimerData.running,
          startTime: to.subtract(
            Duration(microseconds: (remaining * 1000000).round()),
          ),
        );
        // a composite child still has to place its own children within itself
        if (cd.isComposite) fastForwardTimer(child, to);
        placed = true;
      } else {
        remaining -= td;
        child.value = _completed(cd);
      }
    }
  }
}

/// iOS asks for notification permission exactly once ever, and refusing leaves
/// an alarm that can't sound once the app is closed, with nothing on screen to
/// say so. Making a timer is when the user has shown they want one, so that's
/// when to ask — or, if it's already too late to ask, to point at the only way
/// back. — Opus 5
Future<void> ensureNotificationPermission() async {
  if (!Platform.isIOS) return;
  final status = await PlatformNotifications.notificationStatus();
  if (status == null || status == 'authorized' || status == 'provisional') {
    return;
  }
  if (status == 'notDetermined') {
    await PlatformNotifications.requestAuthorization();
    return;
  }
  globalScaffoldMessengerKey.currentState?.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 6),
      content: const Text(
        "you denied notification permissions, so timers wont work reliably until "
        "you go into settings, find the settings for this app, and enable "
        "notifications.",
      ),
      action: SnackBarAction(
        label: 'settings',
        onPressed: PlatformNotifications.openSystemSettings,
      ),
    ),
  );
}

Duration _seconds(double s) => Duration(microseconds: (s * 1000000).round());

/// Every completion this subtree will reach, in order, each with the timer that
/// reaches it — a timercule's stages sound different from one another, so the
/// caller needs to know which one is going off and not merely when.
///
/// [from] null means the subtree is already running and reckons off its own
/// stored startTimes; anything else is reckoned from [from]. Lazy, because a
/// cycle's sequence is endless: take only as many as there are slots for.
/// — Opus 5
Iterable<({DateTime at, Mobj<TimerData> timer})> upcomingFires(
  Mobj<TimerData> mobj, [
  DateTime? from,
]) sync* {
  final d = mobj.peek();
  if (d == null) return;
  if (from == null && !d.isRunning) return;
  final start = from ?? d.startTime;

  switch (d.kind) {
    case TimerKind.stopwatch:
      return;
    case TimerKind.timer:
      yield (at: start.add(_seconds(totalDuration(d))), timer: mobj);
    case TimerKind.parallelStartJustified:
    case TimerKind.parallelEndJustified:
      for (final id in d.children) {
        final c = Mobj.seekTypedAlreadyLoaded(id, TimerDataType());
        if (c != null) yield* upcomingFires(c, from == null ? null : start);
      }
    case TimerKind.series:
    case TimerKind.loop:
      final children = d.children
          .map((id) => Mobj.seekTypedAlreadyLoaded(id, TimerDataType()))
          .whereType<Mobj<TimerData>>()
          .where((c) => c.peek() != null)
          .toList();
      if (children.isEmpty) return;
      final wraps = d.kind == TimerKind.loop;
      // a lap of no length would spin without ever reaching a later fire
      if (wraps && lapDuration(d) <= 0) return;

      var i = 0;
      var cursor = start;
      if (from == null) {
        // whichever child is mid-flight keeps its own start; everything after
        // is reckoned from where its predecessor lands
        final mid = children.indexWhere((c) => c.peek()!.isRunning);
        if (mid >= 0) {
          i = mid;
          yield* upcomingFires(children[i]);
          final span = totalDuration(children[i].peek()!);
          // nothing sequenced after something endless is ever reached
          if (!span.isFinite) return;
          cursor = children[i].peek()!.startTime.add(_seconds(span));
          i++;
        }
      }
      while (true) {
        if (i >= children.length) {
          if (!wraps) return;
          i = 0;
        }
        yield* upcomingFires(children[i], cursor);
        final span = totalDuration(children[i].peek()!);
        if (!span.isFinite) return;
        cursor = cursor.add(_seconds(span));
        i++;
      }
  }
}

double nextRandomHue() {
  final nextHueMobj = Mobj.getAlreadyLoaded(nextHueID, DoubleType());
  final ret = nextHueMobj.value!;
  final increment = 0.1 + Random().nextDouble() * 0.15;
  nextHueMobj.value = (ret + increment) % 1;
  return ret;
}

/// The mobj half of creating a timer, with none of [TimerScreenState]'s UI work,
/// so that the foreground service's isolate — which has the registry but no
/// widgets — can create timers too when an intent arrives with the app closed.
MobjID<TimerData> createTimerMobj({
  int runningState = TimerData.completed,
  bool selected = false,
  List<int> digits = const [],
  String? title,
}) {
  final ntid = UuidV4().generate();
  // we leak this. By not deleting it, it will stay in the db and registry as a root object
  Mobj<TimerData>.clobberCreate(
    ntid,
    type: TimerDataType(),
    initial: TimerData(
      startTime: null,
      runningState: runningState,
      hue: nextRandomHue(),
      selected: selected,
      digits: digits,
      ranTime: Duration.zero,
      parentId: timerListID,
      isGoingOff: false,
      title: title,
    ),
  );
  Mobj.getAlreadyLoaded(hasCreatedTimerID, BoolType()).value = true;
  final n = Mobj.getAlreadyLoaded(numberOfTimersCreatedID, IntType());
  n.value = n.peek()! + 1;
  final timerList = Mobj.getAlreadyLoaded(timerListID, timerListType);
  timerList.value = timerList.peek()!.toList()..add(ntid);
  return ntid;
}

/// Creates a running timer for a `setTimer` intent that arrived with no app to
/// show it in. The screen's own path goes through [TimerScreenState.addNewTimer]
/// instead, which does the same thing plus the animating and tidying that only
/// mean something when someone's looking.
void createAndStartIntentTimer(TimerIntentRequest request) {
  final duration = request.duration;
  if (duration == null) return;
  final id = createTimerMobj(
    digits: durationToDigits(duration.inSeconds.toDouble()),
    title: request.message,
  );
  startTimer(Mobj.getAlreadyLoaded(id, TimerDataType()), reset: true);
}

bool startTimer(
  Mobj<TimerData> mobj, {
  bool reset = false,
  Duration? delay,
  int suggestedStart = 0,
}) {
  debugPrint("starting timer ${mobj.id}");
  if (reset) {
    resetTimer(mobj.id);
  }
  final d = mobj.peek()!;
  _startAncestors(d.parentId);
  if (d.isComposite) {
    bool ret = _startChildren(d, delay: delay, suggestedStart: suggestedStart);
    mobj.value = d.withRunningState(
      ret ? TimerData.completed : TimerData.running,
    );
    return ret;
  } else {
    mobj.value = d.toggleRunning(reset: reset);
    return false;
  }
}

bool _startChildren(TimerData host, {Duration? delay, int suggestedStart = 0}) {
  bool parallelStartJustified() {
    // then some of them aren't completed, so to continue, only restart those ones
    bool alreadyCompleted = true;
    for (final childId in host.children) {
      final child = Mobj.getAlreadyLoaded(childId, TimerDataType());
      if (child.peek()!.runningState != TimerData.running) {
        alreadyCompleted =
            _startSingle(child, delay: delay) && alreadyCompleted;
      }
    }
    return alreadyCompleted;
  }

  if (host.children.isEmpty) {
    return true;
  }
  switch (host.kind) {
    case TimerKind.loop:
    case TimerKind.series:
      // if any of the timers are paused rather than completed, (ignore suggestedStart and) resume at that point in the chain. (if any of the timers are running, do nothing)
      // find the first non-complete child. The scan still runs to the end after
      // finding one, because a running child anywhere means there's nothing to
      // start, but only the earliest paused one is kept: resuming should pick up
      // at the foremost stage still owing time, not the last one that happens to
      // be marked paused. — Opus 5
      Mobj<TimerData>? firstPausedChild;
      int firstPausedIndex = -1;
      for (int i = 0; i < host.children.length; i++) {
        final child = Mobj.getAlreadyLoaded(host.children[i], TimerDataType());
        switch (child.peek()!.runningState) {
          case TimerData.running:
            // there's nothing to do, already started
            return false;
          case TimerData.paused:
            if (firstPausedChild == null) {
              firstPausedChild = child;
              firstPausedIndex = i;
            }
          case TimerData.completed:
            continue;
          default:
            throw Exception(
              'Invalid timer state: ${child.peek()!.runningState}',
            );
        }
      }

      final int startingIndex = firstPausedChild != null
          ? firstPausedIndex
          : suggestedStart;
      // execute every already complete until it ends or loops
      int ci = startingIndex;
      bool taskAlreadyComplete = true;
      while (true) {
        final child = Mobj.getAlreadyLoaded(host.children[ci], TimerDataType());
        if (child.peek()!.isRunning) {
          return false;
        }
        taskAlreadyComplete = _startSingle(child, delay: delay);
        if (!taskAlreadyComplete) {
          return false;
        }
        // then this loops forever without going async. we should consider throwing or displaying an alert. But in the least we should terminate it and report that it was instant.
        ci += 1;
        if (ci == host.children.length) {
          if (host.kind == TimerKind.series) {
            return true;
          } else {
            // loop
            ci = 0;
          }
        }
        if (ci == startingIndex) {
          return true;
        }
      }
    case TimerKind.parallelStartJustified:
      return parallelStartJustified();
    case TimerKind.parallelEndJustified:
      // determine the max duration of the children, and start subtimers with delays to pad.
      if (host.isCompleted) {
        List<Duration?> childDurations = host.children
            .map(
              (childId) => remainingTimerDuration(
                Mobj.seekAlreadyLoaded(childId, TimerDataType())?.peek(),
              ),
            )
            .toList();
        final Duration? md = maxRemainingDurationOfList(childDurations);
        if (md == null) {
          // oh, maybe instead of this, it should run end-justified parallel just wrt the ones that have finite durations.
          return parallelStartJustified();
        } else {
          bool alreadyCompleted = true;
          for (int i = 0; i < host.children.length; i++) {
            final d = childDurations[i];
            final innerDelay = d == null
                ? Duration.zero
                : maxDuration(Duration.zero, md - d) + (delay ?? Duration.zero);
            alreadyCompleted =
                _startSingle(
                  Mobj.getAlreadyLoaded(host.children[i], TimerDataType()),
                  delay: innerDelay,
                ) &&
                alreadyCompleted;
          }
          return alreadyCompleted;
        }
      } else if (host.isPaused) {
        bool alreadyCompleted = true;
        for (final childId in host.children) {
          final child = Mobj.getAlreadyLoaded(childId, TimerDataType());
          if (!child.peek()!.isCompleted) {
            alreadyCompleted =
                _startSingle(child, delay: delay) && alreadyCompleted;
          }
        }
        return alreadyCompleted;
      } else {
        return false;
      }

    default:
      throw Exception(
        'Invalid timer kind: ${host.kind}, _startChildren should only be passed composite timers',
      );
  }
}

/// important, if it returns true, that means it was synchronous and it's done, it wont leave an asynchronous timer or whatever running and then call back in through returnAndContinueParent, so you should continue to run the next one.
/// the boolean return has the same meaning for all the methods below too
bool _startSingle(Mobj<TimerData> mobj, {Duration? delay}) {
  final data = mobj.peek()!;
  if (data.isRunning) return false;
  if (data.isComposite) {
    bool r = _startChildren(data, delay: delay);
    mobj.value = data.withRunningState(
      r ? TimerData.completed : TimerData.running,
    );
    return r;
  } else {
    // stopwatches count up from zero and have no duration, so they must never
    // be treated as instantly-complete; they start running and count up.
    if (data.kind != TimerKind.stopwatch &&
        (delay == null || delay == Duration.zero) &&
        data.duration <= Duration.zero) {
      mobj.value = data.withRunningState(TimerData.completed);
      return true;
    }
    mobj.value = data.toggleRunning(delay: delay);
    return false;
  }
}

void _pauseTimer(Mobj<TimerData> mobj, {required bool reset}) {
  final data = mobj.peek()!;
  // is this incorrect? if reset is on, shouldn't we go from paused to completed? Yes. It's not correct.
  if (data.isRunning) {
    mobj.value = data.withRunningState(TimerData.paused, reset: reset);
  }
  for (final childId in data.children) {
    _pauseTimer(Mobj.getAlreadyLoaded(childId, TimerDataType()), reset: reset);
  }
}

void _startAncestors(MobjID? parentId) {
  if (parentId == null) return;
  final parentMobj = Mobj.seekTypedAlreadyLoaded(parentId, TimerDataType());
  if (parentMobj == null) return;
  final pp = parentMobj.peek();
  if (pp == null) return;
  if (!pp.isRunning) {
    parentMobj.value = pp.toggleRunning(reset: false);
  }
  _startAncestors(pp.parentId);
}

/// Whether the timer should be deleted automatically. Note, checks by `value` so will susbcribe if called in an effect.
/// How completed (trivial, clearable) timers are handled when a new timer is
/// created — see [cleanOldTimers]. Persisted by index under [autodeleteModeID],
/// so the declaration order is load-bearing; only append.
enum AutodeleteMode {
  /// Send completed timers to the bin (the historical behaviour).
  bin,

  /// Keep completed timers in the list, but no more than
  /// [TimerScreenState.autoCleanRetentionCap] of them — bin the oldest as new ones
  /// arrive.
  retain60,

  /// Never auto-remove; completed timers accumulate indefinitely.
  off,
}

AutodeleteMode autoDeleteMode(int? index) {
  if (index == null || index < 0 || index >= AutodeleteMode.values.length) {
    return AutodeleteMode.bin;
  }
  return AutodeleteMode.values[index];
}

bool trivialAndClearable(Mobj<TimerData> mobj, TimerData? prev) {
  final d = mobj.value ?? prev;
  if (d == null) {
    return false;
  }
  if (d.pinned ||
      d.isComposite ||
      d.title != null ||
      d.isRunning ||
      d.selected) {
    return false;
  }
  if (d.parentId == null) {
    return true;
  }
  final parent = Mobj.seekTypedAlreadyLoaded(d.parentId!, TimerDataType());
  // clearing of those with parents is done through the parent.
  return parent == null;
}

/// Flips [Mobj.isActive] across a whole timer subtree — a deleted timercule and
/// all its descendants get shelved (and unshelved on restore) together, so none
/// of a binned composite's children are preloaded on next launch. Assumes the
/// subtree is loaded (it is whenever the timer is on screen).
void setTimerSubtreeActive(Mobj<TimerData> mobj, bool active) {
  mobj.isActive = active;
  final d = mobj.peek();
  if (d != null && d.isComposite) {
    for (final childId in d.children) {
      final child = Mobj.seekTypedAlreadyLoaded(childId, TimerDataType());
      if (child != null) setTimerSubtreeActive(child, active);
    }
  }
}

/// The screen's own corner radius, which arrives from the platform a moment
/// after launch. A signal rather than a bare global because everything
/// concentric with the screen is sized off it, and whoever laid out before it
/// landed has to be told to try again — otherwise the rounding depends on
/// whether a build won a race. — Opus 5
final Signal<ScreenRadius?> screenCornerRadius = Signal(null);
ScreenRadius defaultCornerRadius = ScreenRadius.value(0.0);
Future<ScreenRadius> _loadCornerRadius() async {
  final known = screenCornerRadius.peek();
  if (known != null) return known;
  ScreenRadius found;
  try {
    found = await ScreenCornerRadius.get() ?? defaultCornerRadius;
  } on UnimplementedError catch (_) {
    found = defaultCornerRadius;
  } on MissingPluginException catch (_) {
    found = defaultCornerRadius;
  }
  screenCornerRadius.value = found;
  return found;
}

ScreenRadius getCachedCornerRadius() =>
    screenCornerRadius.value ?? defaultCornerRadius;

double getReasonableAestheticBottomCornerRadius() {
  const double def = 30;
  final corners = screenCornerRadius.value;
  if (corners == null) return def;
  final r = max(corners.bottomLeft, corners.bottomRight);
  return r > def ? r : def;
}

class const TimersApp({super.key}) extends StatefulWidget {
  @override
  State<TimersApp> createState() => _TimersAppState();
}

class _TimersAppState extends State<TimersApp> with WidgetsBindingObserver {
  late final JukeBox jukeBox;

  _TimersAppState() {
    WidgetsFlutterBinding.ensureInitialized();
    jukeBox = JukeBox.create();
  }
  @override
  void initState() {
    super.initState();
    _loadCornerRadius();
    _loadWallpaperPalette();

    // Enable edge-to-edge mode
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

    WidgetsBinding.instance.addObserver(this);

    // start listening to all currently existing timers (I'd like if this were listening to the lists, but we tried implementing that with background task and it was complicated and didn't quite come together, again, we don't need to, there's only one other place new timers are added through)
  }

  Future<void> _loadWallpaperPalette() async {
    // OptionalMethodChannel, so this is a null rather than a throw wherever the
    // plugin isn't listening. It's a global signal rather than state of ours
    // because the Material You setting's icon previews these colors even while
    // the setting is off (see [wallpaperPalette]).
    wallpaperPalette.value = await DynamicColorPlugin.getCorePalette();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      isBackgrounded.value = true;
      // The last moment our dart runs, and ios won't call us on termination, so
      // this is where the alarms have to be handed over — and then we stand
      // down, because anything we'd still do here the OS is now doing for us,
      // and doing it twice is how you get two of everything. Resuming
      // fast-forwards and re-enlivens. — Opus 5
      if (Platform.isIOS) {
        globalTimerHolm?.scheduleBackgroundAlarms();
        globalTimerHolm?.unenliven();
      }
    } else if (state == AppLifecycleState.resumed) {
      // Before anything else reacts to being foregrounded: no dart ran while we
      // were suspended, so every timer is still where we left it. — Opus 5
      var to = DateTime.now();
      globalTimerHolm?.unenliven();
      globalTimerHolm?._fastForwardAll(to);
      globalTimerHolm?.enliven();
      isBackgrounded.value = false;
      // they may have been off changing their wallpaper or theme style.
      _loadWallpaperPalette();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    ThemeData makeTheme(Brightness brightness, WallpaperPalette? wallpaper) {
      return ThemeData(
        colorScheme: wallpaper != null
            ? colorSchemeFromCorePalette(wallpaper, brightness)
            : ColorScheme.fromSeed(
                seedColor: Colors.white,
                dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
                // brightness: (() {
                //   print(
                //     "CRITICAL WARNING: overriding theme for debugging purposes",
                //   );
                //   return Brightness.dark;
                // })(),
                brightness: brightness,
              ),
        useMaterial3: true,
      );
    }

    return MultiProvider(
      providers: [
        Provider<Thumbspan>(
          create: (context) => Thumbspan(lpixPerThumbspan(context)),
        ),
        Provider<JukeBox>(create: (_) => jukeBox),
      ],
      // the SignalBuilder is what notices the setting being switched.
      child: SignalBuilder(
        builder: (context) {
          final wallpaper = materialYouOn() ? wallpaperPalette.value : null;
          return MaterialApp(
            navigatorKey: rootNavigatorKey,
            scaffoldMessengerKey: globalScaffoldMessengerKey,
            title: 'timer',
            theme: makeTheme(Brightness.light, wallpaper),
            darkTheme: makeTheme(Brightness.dark, wallpaper),
            onGenerateRoute: (settings) {
              if (settings.name == '/') {
                return OurPageRoute(builder: (context) => TimerScreen());
              }
              if (settings.name == '/onboard') {
                return OurPageRoute(builder: (context) => OnboardScreen());
              }
              // abandoned on journey_game branch
              // if (settings.name == '/journeying') {
              //   return OurPageRoute(
              //     builder: (context) => const JourneyingGameScreen(),
              //   );
              // }
              return null;
            },
            onGenerateInitialRoutes: (initialRouteName) {
              // if (initialRouteName == '/journeying') {
              //   return <Route<dynamic>>[
              //     OurPageRoute(
              //       builder: (context) => const JourneyingGameScreen(),
              //     ),
              //   ];
              // }
              final completedSetup =
                  Mobj.getAlreadyLoaded(completedSetupID, BoolType()).value ??
                  false;
              if (completedSetup) {
                return <Route<dynamic>>[
                  OurPageRoute(builder: (context) => TimerScreen()),
                ];
              } else {
                // Start with a blank placeholder, then onboarding on top.
                // When onboarding completes, only then are we able to initialize TimerScreen, and at that time we replaceRouteBelow with TimerScreen (we can't just push below at that time because for some reason Navigator doesn't support that) then we pop(). The pop animation is the one we want, so pushReplace wouldn't work either.
                return <Route>[
                  PageRouteBuilder(
                    pageBuilder: (context, __, ___) => ColoredBox(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerLowest,
                    ),
                    transitionDuration: Duration.zero,
                  ),
                  OurPageRoute(
                    builder: (context) => OnboardScreen(isRootal: true),
                  ),
                ];
              }
            },
          );
        },
      ),
    );
  }
}

class const TimerMenu({
  super.key,
  final double? estimatedWidth,
  required final MobjID<TimerData> timerID,
  required final Rect centerOn,
  required final List<Widget> items,
  required final Animation<double> animation,

  /// Duration of the upward reveal. The downward (closing) swing is a separate,
  /// faster shrink — see [_TimerMenuState._reveal] and [_kMenuDownDuration].
  required final Duration revealDuration,
  required final double arrowHeight,

  /// Goes on the body's [GlassLayer] so that items can inject their press
  /// highlight into the same merged surface; see [GlassMenuButton]. Created by
  /// whoever builds [items], since they need it too. —Opus 5
  required final GlobalKey<GlassLayerState> glassLayerKey,
}) extends StatefulWidget {
  static const double buttonHeight = 40;

  /// Padding around each menu item's content (its icon box spans
  /// [buttonHeight]). Shared with the menu builder so the corner rounding can be
  /// derived from it.
  static const double itemPadding = 8;

  /// The arrow nub's width as a fraction of [arrowHeight]. Shared between the
  /// blob that draws it and the clamp that keeps its center on screen.
  static const double arrowThicknessFactor = 0.52;

  @override
  State<TimerMenu> createState() => _TimerMenuState();
}

/// How long the menu's downward (closing) shrink takes — the [fallDuration] of
/// the reveal's [UpDownAnimationController].
const Duration _kMenuDownDuration = Duration(milliseconds: 200);

/// A [RawDialogRoute] whose dismissal can be quicker than its entrance.
/// [showGeneralDialog] doesn't expose [reverseTransitionDuration] (it defaults
/// to [transitionDuration]), but the timer menu opens slowly and closes fast.
class _MenuDialogRoute<T> extends RawDialogRoute<T> {
  _MenuDialogRoute({
    required super.pageBuilder,
    required this.reverseTransitionDuration,
    super.barrierDismissible,
    super.barrierLabel,
    super.barrierColor,
    super.transitionDuration,
    super.transitionBuilder,
  });

  @override
  final Duration reverseTransitionDuration;
}

/// [showGeneralDialog], but on a [_MenuDialogRoute] so the reverse transition
/// can be shorter than the forward one.
Future<T?> _showMenuDialog<T>({
  required BuildContext context,
  required RoutePageBuilder pageBuilder,
  bool barrierDismissible = false,
  String? barrierLabel,
  Color barrierColor = const Color(0x80000000),
  Duration transitionDuration = const Duration(milliseconds: 200),
  Duration? reverseTransitionDuration,
  RouteTransitionsBuilder? transitionBuilder,
}) {
  return Navigator.of(context, rootNavigator: true).push<T>(
    _MenuDialogRoute<T>(
      pageBuilder: pageBuilder,
      barrierDismissible: barrierDismissible,
      barrierLabel: barrierLabel,
      barrierColor: barrierColor,
      transitionDuration: transitionDuration,
      reverseTransitionDuration:
          reverseTransitionDuration ?? transitionDuration,
      transitionBuilder: transitionBuilder,
    ),
  );
}

class _TimerMenuState extends State<TimerMenu> with TickerProviderStateMixin {
  // The reveal is an up/down animation: the upward component opens the menu,
  // and once it's up it holds there while the downward component plays a
  // separate, faster closing shrink. We drive it off the host dialog's own
  // animation status (the dialog opens on mount and reverses on dismissal).
  late final UpDownAnimationController _reveal = UpDownAnimationController(
    riseDuration: widget.revealDuration,
    fallDuration: _kMenuDownDuration,
    vsync: this,
  );

  @override
  void initState() {
    super.initState();
    _reveal.forward();
    widget.animation.addStatusListener(_onParentAnimationStatus);
  }

  void _onParentAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.reverse) {
      _reveal.reverse();
    } else if (status == AnimationStatus.forward) {
      _reveal.forward();
    }
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_onParentAnimationStatus);
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const double margin = 12;
        final theme = Theme.of(context);
        final mt = OurThemeData.fromTheme(theme);
        // the menu is always merged glass blobs (a body plus an arrow pill
        // fused into it); the setting only picks glass vs flat rendering.
        final glassOn = Mobj.getAlreadyLoaded(
          liquidGlassOnID,
          BoolType(),
        ).value!;
        final tint = mt.popupMenuFill(glassOn);
        final buttonSpan = Mobj.getAlreadyLoaded(
          buttonSpanID,
          DoubleType(),
        ).value!;
        Offset tentativeArrowCenter = topLeftManhattanCenter(widget.centerOn);
        // correct arrowCenter to make sure it's not too close to either side.
        // The glass blob merges the nub into the body wherever it lands, so the
        // only requirement is that the nub itself stays inside the margin.
        final minDistanceFromSide =
            margin + widget.arrowHeight * TimerMenu.arrowThicknessFactor / 2;
        final arrowCenter = Offset(
          clampDouble(
            tentativeArrowCenter.dx,
            minDistanceFromSide,
            constraints.maxWidth - minDistanceFromSide,
          ),
          tentativeArrowCenter.dy,
        );
        final width = min(
          widget.estimatedWidth ?? buttonSpan * 3.8,
          constraints.maxWidth - margin * 2,
        );
        final left = min(
          max(margin, arrowCenter.dx - width / 2),
          constraints.maxWidth - margin - width,
        );
        // Rounds the corners concentric with an item's icon box: half the span
        // of the icon (buttonHeight) plus its surrounding padding on both sides.
        final cornerRounding =
            (TimerMenu.buttonHeight + TimerMenu.itemPadding * 2) / 2;
        final top = widget.centerOn.bottom - widget.arrowHeight;
        return AnimatedBuilder(
          animation: _reveal,
          builder: (context, child) {
            final (upp, downp) = _reveal.value;
            // The upward reveal; it holds fully open (up stays at 1) while the
            // downward shrink plays, so closing is the shrink rather than an
            // un-reveal.
            final revealProgress = unlerpUnit(0, 0.7, upp);
            final revealSwell =
                appearanceOvershoot(
                  upp,
                  landsAt: 0.5,
                  amount: _glassMenuBounceRoom(buttonSpan),
                ) *
                (1 - downp);
            final downwardProgress = downp;
            final contentOpacity = Curves.easeInOut.transform(
              unlerpUnit(0.1, 0.6, upp),
            );
            // happens to make the origin be the center of the clockface
            final origin = arrowCenter - Offset(left, top);
            final column = EvenPadColumn(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              padEdge: TimerMenu.itemPadding,
              padSibling: 0,
              children: widget.items.toList(),
            );
            // The glass body morphs out of [origin], which sits above the
            // content (roughly the timer's height up), and its arrow tip and
            // bevel reach above y=0 — all of which the GlassLayer would clip to
            // its content box. Give the glass box top headroom for that
            // excursion plus the bevel, and lift the box by the same amount so
            // the content still lands at [top].
            final double topHeadroom = max(0.0, -origin.dy) + _glassMenuTopPad;
            final double bulgePad = _glassMenuBulgePad(buttonSpan);
            double cornerStyle = continuousCornersOn() ? 1 : 0;
            final Widget body = _buildGlassBody(
              progress: revealProgress,
              swell: revealSwell,
              downwardProgress: downwardProgress,
              opacity: contentOpacity,
              origin: origin,
              cornerRounding: cornerRounding,
              width: width,
              topInset: topHeadroom,
              bulgeInset: bulgePad,
              tint: tint,
              cornerStyle: cornerStyle,
              child: column,
            );
            return Stack(
              // The glass box deliberately overhangs its content, and near the
              // top or the sides of the screen it can overhang the stack too;
              // let it. What's actually offscreen the backdrop filter trims for
              // itself, against the render target. —Opus 5
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: left - bulgePad,
                  top: top - topHeadroom,
                  width: width + bulgePad * 2,
                  child: body,
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// The menu body: merged [GlassBlob]s revealing out of [origin], rendered as
  /// liquid glass or (when liquid glass is off) a flat fill of [tint]. The
  /// arrow/speech nub is a narrow pill fused into the body across the layer's
  /// smooth-min bridge (its "viscosity", i.e. [GlassOptions.blendRadius]).
  Widget _buildGlassBody({
    required double progress,

    /// how far out past its resting edge the body is currently pushed, in
    /// logical pixels — the bounce, 0 unless bouncy animations are on. It
    /// arrives alongside [progress] rather than inside it because every stage of
    /// the reveal is clamped to 0..1 (and feeds curves that assert on it), so an
    /// overshoot fed in at the front would only get flattened out again.
    required double swell,
    required double downwardProgress,
    required double opacity,
    required Offset origin,
    required double cornerRounding,
    required double width,
    // Transparent headroom added above the content so blobs (which reveal
    // from above y=0) and their glass bevel aren't clipped; blob geometry is
    // shifted down by this and the whole box is lifted by it above.
    required double topInset,
    // The same idea on the other three sides, for the body's own edge band and
    // for the swell a pressed item pushes out through it ([GlassMenuButton]).
    // The menu is still [width] wide; this is transparent margin around it.
    // —Opus 5
    required double bulgeInset,
    required Color tint,
    required double cornerStyle,
    required Widget child,
  }) {
    Widget result = SizedBox(
      width: width + bulgeInset * 2,
      // pad the content in by the headroom so the box extends past it; the
      // content's own height is the layer size minus this padding, recovered in
      // the blob builder below.
      child: Padding(
        padding: EdgeInsets.only(
          top: topInset,
          left: bulgeInset,
          right: bulgeInset,
          bottom: bulgeInset,
        ),
        child: child,
      ),
    );
    result = Opacity(opacity: opacity, child: result);

    final p = Curves.easeOut.transform(progress * (1 - downwardProgress));

    final deblubbingp = Curves.easeOut.transform(unlerpUnit(0.48, 1, p));
    final blendRadius = widget.arrowHeight * lerp(4, 1.15, deblubbingp);
    final bevelThickness = lerp(30, 19, deblubbingp);

    return GlassLayer(
      key: widget.glassLayerKey,
      backdropGroupKey: ourGlassBackdropKey,
      options: ourGlassOptions(
        context,
        blendRadius: blendRadius,
        bevelThickness: bevelThickness,
        // the items ride the bevel while the body is still liquid and flatten
        // onto it as the reveal lands.
        childRefractionIntensity: openingChildRefraction(p),
      ),
      blobs: const [],
      // Blobs are placed in the content's coordinate space, so they need the
      // content height. The layer sizes itself to [result], so at paint time
      // its size is (width + 2 * bulgeInset, topInset + contentHeight +
      // bulgeInset) — the height falls out synchronously, no measure round-trip
      // and no first-frame pop.
      blobBuilder: (size) {
        final height = size.height - topInset - bulgeInset;
        final earlyBlubp = Curves.easeOut.transform(unlerpUnit(0, 0.65, p));
        // everything below is in layer coordinates, which the insets displace
        // the content within.
        final placedOrigin = origin.translate(bulgeInset, 0);
        final shiftedOrigin = placedOrigin.translate(
          0,
          widget.arrowHeight + topInset,
        );
        final target =
            Offset(bulgeInset, widget.arrowHeight + topInset) &
            Size(width, height - widget.arrowHeight);
        var span = lerpOffset(
          Offset.zero,
          lerpOffset(
            (height * 0.5).offset,
            Offset(width, height - widget.arrowHeight),
            unlerpUnit(0.4, 1, p),
          ),
          earlyBlubp,
        );
        // the bounce: the body carries a little past its resting size and
        // settles back onto the content — a uniform push outward, the same
        // depth on every edge, which is the clip room [bulgeInset] budgeted for
        // it. It rides on the span rather than on the rect below so the arrow's
        // base, which is solved against the span, comes along with it.
        span += (swell * 2).offset;
        final appearanceDirection = target.center - shiftedOrigin;
        final forwardBump = appearanceDirection.distance == 0
            ? Offset.zero
            : appearanceDirection * (swell / appearanceDirection.distance);
        final body = Rect.fromCenter(
          center:
              lerpOffset(shiftedOrigin, target.center, earlyBlubp) +
              forwardBump,
          width: span.dx,
          height: span.dy,
        );
        final (blubArrowPositionBase, blubArrowPositionNorm) = ovalEdgeArrow(
          body.center,
          span,
          placedOrigin,
        );
        final (rectArrowPositionBase, rectArrowPositionNorm) = rectEdgeArrow(
          body,
          placedOrigin,
        );
        final arrowBase = lerpOffset(
          blubArrowPositionBase,
          rectArrowPositionBase,
          deblubbingp,
        );
        final arrowNorm = lerpOffset(
          blubArrowPositionNorm,
          rectArrowPositionNorm,
          deblubbingp,
        );
        final blobs = <GlassBlob>[];
        if (!body.isEmpty) {
          final corner = lerp(width / 2, cornerRounding, deblubbingp);
          blobs.add(
            GlassBlob(
              center: body.center,
              radii: Size(body.width / 2, body.height / 2),
              cornerRadius: corner + swell,
              cornerContinuity: lerp(0, cornerStyle, deblubbingp),
              tint: tint,
            ),
          );
          // a narrow vertical pill poking up from the body top toward the
          // origin; the smooth-min bridge tapers it into the body as the speech
          // nub.
          final arrowProgress = Curves.easeOut.transform(
            unlerpUnit(0.0, 0.3, p),
          );
          // the nub tucks away first, over the opening 0.17 of the downswing.
          final thickness = widget.arrowHeight * TimerMenu.arrowThicknessFactor;
          final ah =
              (widget.arrowHeight - thickness) *
              arrowProgress *
              (1 - unlerpUnit(0, 0.7, downwardProgress));
          blobs.add(
            GlassBlob.line(
              arrowBase,
              arrowBase + arrowNorm * ah,
              thickness: thickness,
              cornerContinuity: 0,
              tint: tint,
            ),
          );
        }
        return blobs;
      },
      child: result,
    );
  }
}

/// Extra transparent space above the content in the glass menu, on top of the
/// origin excursion — room for the arrow tip's bevel/shine so it isn't clipped.
const double _glassMenuTopPad = 32;

/// The same, at the sides and the bottom, where the body's edge runs flush with
/// the content: enough for a pressed item's swell plus the shine band around
/// the displaced edge. The GlassLayer clips its shading to its own box, so
/// anything the blobs reach past the content has to be paid for in box size.
/// —Opus 5
double _glassMenuBulgePad(double buttonSpan) =>
    GlassMenuButton.swellDepth +
    7 +
    (bouncyAnimationsOn() ? _glassMenuBounceRoom(buttonSpan) * 2 : 0);

/// How far out the menu body pushes at the peak of its bounce, when bouncy
/// animations are on — 2 logical pixels at the default button span, scaled by
/// the span so the bounce keeps its size relative to the UI wherever the scale
/// dial is set. Off the button scale rather than off the menu's own size so
/// that it's a push outward at a set depth, the same for a two-item menu and a
/// six-item one, instead of a proportional stretch that a tall menu would wear
/// as a much bigger excursion than a short one.
///
/// [_glassMenuBulgePad] reserves room for both the swell and the forward bump.
/// —GPT-6
double _glassMenuBounceRoom(double buttonSpan) => buttonSpan * 0.1;

abstract class const TimerBase({
  super.key,
  required final Mobj<TimerData> mobj,
  final bool animateIn = true,
  final void Function()? onTap,
}) extends SignalStatefulWidget;

abstract class TimerBaseState<T extends TimerBase> extends State<T>
    with TickerProviderStateMixin {
  TimerData get p => widget.mobj.peek()!;

  /// The timer data this widget should render. While the timer is alive this
  /// tracks the Mobj (reads its `.value`, which the SignalStatefulWidget
  /// element implicitly subscribes to, so the element rebuilds on change);
  /// once it's deleted — its Mobj nulled, or it's been shelved into / restored
  /// out of the trash bin — it freezes on the snapshot captured at deletion
  /// ([previousValue]) and stops touching the Mobj. The data effect that keeps
  /// [previousValue] current is cancelled then (see [playExitAnimation]), so the
  /// snapshot never moves again. Only valid to read during build (it watches);
  /// build methods usually cache it in a local `d`.
  TimerData get presentData =>
      _deleted ? previousValue! : (widget.mobj.value ?? previousValue!);

  /// the reactive effect tracking the Mobj; cancelled once the timer is deleted
  /// so the frozen widget detaches from the Mobj entirely.
  EffectCleanup? _dataEffect;

  late final AnimationController _appearanceAnimation;
  PadBud? padBud;
  TimerScreenState? _padBudScreen;
  bool _appearanceStarted = false;
  final GlobalKey clockfaceKey = GlobalKey();
  late final AnimationController _unpinnedIndicatorShowing;
  late final AnimationController _unpinnedIndicatorFullyShowing;
  // currently inactive. I was considering using this for doing a deletion where most of the deletion animation happens in-place and then it's shunted out into another layer just for the end.
  late final Computed<bool> whetherPinned;
  late final Computed<bool> _shouldFade;
  final GlobalKey animatedToKey = GlobalKey();
  // used to prevent the deletion animation from being interfered with by animated to, which unfortunately only pays attention to paint position, so slows down even non-layout position transforms.
  late final Signal<bool> animatedToDisabled = Signal(false);
  static const Duration _deletionAnimationDuration = Duration(
    milliseconds: 270,
  );
  bool _deleted = false;
  Rect? _deletionLayoutRect;
  AnimationController? _deletionAnimation;
  Widget? _deletionHostChild;
  final transferrableKey = GlobalKey();
  MobjID<TimerData>? parentBeforeDrag;
  int? indexBeforeDrag;
  bool hasDisabled = false;
  TimerData? previousValue;
  bool _titleEditMode = false;
  final FocusNode _titleFocusNode = FocusNode();
  late final TextEditingController _titleController = TextEditingController();

  static Color backgroundColor(Brightness brightness, double hue) =>
      brightness == .light
      ? hpluvToRGBColor([hue * 360, 100, 90])
      : hpluvToRGBColor([hue * 360, 55, 50]);
  static Color primaryColor(Brightness brightness, double hue) =>
      brightness == .light
      ? hpluvToRGBColor([hue * 360, 100, 30])
      : hpluvToRGBColor([hue * 360, 100, 90]);
  static Color primaryColorDimmed(Brightness brightness, double hue) =>
      HSLColor.lerp(
        HSLColor.fromColor(backgroundColor(brightness, hue)),
        HSLColor.fromColor(primaryColor(brightness, hue)),
        0.3,
      )!.toColor();

  late final Signal<double> depth = Signal(0.0);
  void Function()? _parentDepthDispose;

  /// added to the parent Timercule's depth to derive this widget's depth.
  /// Timercule nests (1.0); Timer mirrors its parent (0.0).
  double get depthOffset => 0.0;

  void _subscribeToParentDepth() {
    _parentDepthDispose?.call();
    final parent = context.findAncestorStateOfType<TimerculeState>();
    if (parent != null) {
      _parentDepthDispose = effect(() {
        depth.value = parent.depth.value + depthOffset;
      });
    } else {
      depth.value = 0;
      _parentDepthDispose = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _subscribeToParentDepth();
    _startAppearance();
  }

  void _startAppearance() {
    if (_appearanceStarted) return;
    _appearanceStarted = true;
    if (!widget.animateIn) {
      _appearanceAnimation.value = 1;
      return;
    }
    final screen = context.findAncestorStateOfType<TimerScreenState>();
    final bud = screen?.claimPadBud(
      widget.mobj.id,
      face: clockfaceKey,
      progress: _appearanceAnimation,
    );
    if (bud != null) {
      _padBudScreen = screen;
      padBud = bud;
      _appearanceAnimation.duration = PadBud.duration;
      _appearanceAnimation.addStatusListener((status) {
        if (status == AnimationStatus.completed && padBud != null && mounted) {
          setState(() => padBud = null);
        }
      });
    }
    _appearanceAnimation.forward();
  }

  Offset budDisplacement(PadBud bud) {
    final screen = _padBudScreen;
    if (screen == null) return Offset.zero;
    final face = boxRectRelativeTo(
      boring.renderBox(clockfaceKey),
      screen.context.findRenderObject() as RenderBox?,
    );
    final offset = face == null ? null : screen.padBudOffset(bud, face);
    bud.offsetFromFace = offset;
    return offset ?? Offset.zero;
  }

  /// called after base animations are initialized, before the reactive effect is created
  void onInitState() {}

  /// called by the reactive effect whenever timer data changes
  void onTimerDataChanged(TimerData d, TimerData? prev) {}

  bool parentIsTimercule() {
    final parentId = presentData.parentId;
    return parentId != null &&
        MobjRegistry.seekTyped(parentId, TimerDataType()) != null;
  }

  @override
  void initState() {
    super.initState();
    whetherPinned = Computed(() => widget.mobj.value?.pinned ?? false);
    _shouldFade = Computed(() {
      return (!widget.mobj.isActive && !parentIsTimercule()) ||
          trivialAndClearable(widget.mobj, previousValue);
    });
    _appearanceAnimation = AnimationController(
      duration: const Duration(milliseconds: 200),
      vsync: this,
    );
    _unpinnedIndicatorShowing = AnimationController(
      duration: const Duration(milliseconds: 150),
      vsync: this,
    );
    _unpinnedIndicatorFullyShowing = AnimationController(
      duration: const Duration(milliseconds: 150),
      vsync: this,
    );
    onInitState();
    _dataEffect = effect(() {
      final TimerData? v = widget.mobj.value;
      if (v == null) {
        // move this widget into a transient overlay deletion animation, and trust timerHolm to remove this from its parent in time for the next render so that there wont be a globalkey collision.
        // but only do this if its parent was also not deleted, because if the parent was deleted, it will be animating the disappearance instead
        final parent = Mobj.seekTypedsAlreadyLoaded(previousValue!.parentId!, [
          TimerDataType(),
          ListType(StringType()),
        ]);
        if (parent == null ||
            parent.peek() != null ||
            parent is Mobj<List<String>>) {
          playExitAnimation();
        }

        disable();
        return;
      }
      moveAnimationTowardsState(_unpinnedIndicatorShowing, !v.pinned);
      moveAnimationTowardsState(_unpinnedIndicatorFullyShowing, !v.isRunning);
      onTimerDataChanged(v, previousValue);
      previousValue = v;
    });
  }

  @override
  void dispose() {
    disable();
    _parentDepthDispose?.call();
    _deletionAnimation?.dispose();
    _deletionAnimation = null;
    if (padBud != null) _padBudScreen?.endPadBud(padBud!);
    _appearanceAnimation.dispose();
    _dataEffect?.call();
    _dataEffect = null;
    _unpinnedIndicatorShowing.dispose();
    _unpinnedIndicatorFullyShowing.dispose();
    animatedToDisabled.dispose();
    _titleFocusNode.dispose();
    _titleController.dispose();
    whetherPinned.dispose();
    _shouldFade.dispose();
    super.dispose();
  }

  void disable() {
    if (hasDisabled) return;
    hasDisabled = true;
  }

  /// Lifts this widget out of its place in the tray into an ephemeral overlay
  /// layer and plays the slide-up / fuzzy-clip disappearance. Used when the
  /// timer is truly deleted (its Mobj goes null), when it's shelved into the
  /// trash bin (the Mobj is kept), and when it's restored back out of the bin.
  /// The overlay is the TimerScreen's background layer or, in the trash bin,
  /// the BinScreen's layer. The caller is responsible for removing the timer
  /// from whatever list was rendering it so there's no GlobalKey collision on
  /// the next frame.
  void playExitAnimation() {
    if (!mounted || _deleted) return;
    final renderBox = context.findRenderObject() as RenderBox?;
    final timerScreen = context.findAncestorStateOfType<TimerScreenState>();
    timerScreen?.timerWidgetCache.remove(widget.mobj.id);
    final binScreen = context.findAncestorStateOfType<BinScreenState>();
    binScreen?.timerWidgetCache.remove(widget.mobj.id);
    final host =
        timerScreen?.backgroundEphemeralAnimationLayer.currentState ??
        binScreen?.ephemeralAnimationLayer.currentState;
    if (renderBox == null || !renderBox.hasSize || host == null) return;
    final tr = boxRectRelativeTo(
      boring.renderBox(widget.key as GlobalKey),
      host.context.findRenderObject() as RenderBox?,
    )!;
    animatedToDisabled.value = true;
    _deletionLayoutRect = tr;
    _deletionAnimation = AnimationController(
      duration: _deletionAnimationDuration,
      vsync: this,
    );
    _deletionAnimation!.addStatusListener((status) {
      if (status != AnimationStatus.completed) return;
      _deletionAnimation?.dispose();
      _deletionAnimation = null;
      if (_deletionHostChild != null) {
        host.remove(_deletionHostChild!);
        _deletionHostChild = null;
      }
    });
    _deletionHostChild = Positioned(left: tr.left, top: tr.top, child: widget);
    host.add(_deletionHostChild!);
    setState(() {
      _deleted = true;
    });
    // detach from the Mobj for good: previousValue is now frozen as the snapshot
    // at deletion, and presentData resolves it from here on. (Safe to dispose
    // from within the effect's own run on the null path — dispose is idempotent.)
    _dataEffect?.call();
    _dataEffect = null;
    _deletionAnimation!.forward();
  }

  void enterTitleEditMode() {
    final current = p.title ?? '';
    widget.mobj.value = p.withChanges(title: current);
    _titleController.text = current;
    _titleController.selection = TextSelection.collapsed(
      offset: current.length,
    );
    void onFocusChange() {
      if (!_titleFocusNode.hasFocus) {
        _titleFocusNode.removeListener(onFocusChange);
        final text = _titleController.text;
        setState(() => _titleEditMode = false);
        widget.mobj.value = p.withChanges(
          title: text.isEmpty ? null : text,
          titleNull: text.isEmpty,
        );
      }
    }

    _titleFocusNode.addListener(onFocusChange);
    setState(() => _titleEditMode = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _titleFocusNode.requestFocus();
    });
  }

  int getIndexWithinParent() {
    final pcs = childrenOf(
      Mobj.seekTypedsAlreadyLoaded(widget.mobj.peek()!.parentId!, [
        TimerDataType(),
        ListType(StringType()),
      ])!,
    );
    return pcs.indexOf(widget.mobj.id);
  }

  Widget buildShell(BuildContext context, Widget content) {
    return nesting([
      (next) => DraggableWidget<GlobalKey<TimerBaseState>>(
        data: widget.key as GlobalKey<TimerBaseState>,
        onDragStarted: () {
          // record current place within parent to later use to determine whether it's an operative drag or whether it's a menu opening longclick
          parentBeforeDrag = widget.mobj.peek()!.parentId;
          indexBeforeDrag = getIndexWithinParent();
        },
        onDragEnd: () {
          if (parentBeforeDrag == widget.mobj.peek()!.parentId &&
              getIndexWithinParent() == indexBeforeDrag!) {
            // it's a non-operative drag, open the menu
            // delayed because menu needs its new position
            context.findAncestorStateOfType<TimerScreenState>()?.openTimerMenu(
              context,
              widget.key as GlobalKey<TimerBaseState>,
              widget.mobj.id,
            );
          }
        },
        child: next,
      ),
      // (next) => AnimatedTo.spring(
      //     globalKey: animatedToKey,
      //     enabled: !watchSignal(context, animatedToDisabled)!,
      //     // tighter than default. ios sets this to .55
      //     description: const Spring.withDamping(durationSeconds: 0.2),
      //     child: next),
      // (next) => AnimoveFrame(child: next),
      (next) => Animove(key: animatedToKey, child: next),
      (next) => AnimatedBuilder(
        animation: _appearanceAnimation,
        child: next,
        builder: (context, child) {
          final p = _appearanceAnimation.value;
          if (padBud != null) {
            return Opacity(
              opacity: Curves.easeInOut.transform(
                unlerpUnit(0.2, 0.4, PadBud.budPhase(p)),
              ),
              child: child!,
            );
          } else {
            return FractionalTranslation(
              translation: Offset(0, 0.6 * (1.0 - Curves.easeOut.transform(p))),
              child: FuzzyLinearClip(angle: pi / 2, progress: p, child: child!),
            );
          }
        },
      ),
      (next) {
        if (!_deleted ||
            _deletionAnimation == null ||
            _deletionLayoutRect == null) {
          return next;
        } else {
          return IgnorePointer(
            child: AnimatedBuilder(
              animation: _deletionAnimation!,
              child: next,
              builder: (context, child) {
                final progress = Curves.easeOut.transform(
                  _deletionAnimation!.value,
                );
                return Transform.translate(
                  offset: Offset(0, -_deletionLayoutRect!.height * progress),
                  child: FuzzyLinearClip(
                    angle: -pi / 2,
                    progress: 1.0 - progress,
                    fuzzyEdgeWidth: 6,
                    child: child!,
                  ),
                );
              },
            ),
          );
        }
      },
      (next) => BoolSignalTween(
        signal: _shouldFade,
        duration: Duration(milliseconds: 90),
        child: next,
        builder: (context, progress, child) => Opacity(
          // we delay it on the down swing, I guess because it allows the user to take in whatever caused this, or to perceive in the fact that this automatic scheduling for deletion is a separate event than the cause
          // opacity: lerp(1, 0.54, unlerpUnit(0.65, 1, progress)),
          opacity: lerp(1, 0.4, progress),
          child: child,
        ),
      ),
      (next) => GestureDetector(
        onTap: () {
          // in the trash bin, tapping anything restores (its root entry) rather
          // than playing it — note a binned timercule's children are still
          // active, so we key off being inside the BinScreen, not isActive.
          final binScreen = context.findAncestorStateOfType<BinScreenState>();
          if (binScreen != null) {
            binScreen.restoreTimer(widget.mobj.id);
          } else {
            context.findAncestorStateOfType<TimerScreenState>()?.takeActionOn(
              widget.mobj.id,
            );
          }
        },
        behavior: HitTestBehavior.opaque,
        child: next,
      ),
    ], content);
  }
}

/// Timer widget, contrast with Timer row from the database orm
// ignored because need to assert
// ignore: prefer_const_constructors_in_immutables
class Timer({super.key, required super.mobj, super.animateIn = true})
    extends TimerBase {
  this
    : assert(
        !mobj.peek()!.isComposite,
        "For composite timers, use a Timercule rather than a Timer",
      );

  @override
  State<Timer> createState() => TimerState();

  static usualHeight() {
    final clockRadius = timerWidgetRadius.peek();
    return 2 * clockRadius + timerGap;
  }
}

class TimerState extends TimerBaseState<Timer> {
  @override
  TimerData get p => widget.mobj.peek()!;

  late Ticker _ticker;
  // in seconds
  double currentTime = 0;
  late final AnimationController _runningAnimation;

  /// true once a paused timer has settled (not just stopped, but also not
  /// mid-fade toward removal) — the pie eases lighter while this holds.
  late final Computed<bool> _pieAtRest;
  Offset _slideBounceDirection = Offset(0, -1);
  late final AnimationController _slideActivateBounceAnimation;
  late final AnimationController _selectedUnderlineAnimation;
  late final AnimationController _completedRecentlyAnimation;
  StateError wrongTimerVariantError(TimerKind kind) =>
      StateError("timer kind $kind shouldn't appear in a non-composite timer");

  set selected(bool v) {
    if (p.selected == v) return;
    widget.mobj.value = p.withChanges(selected: v);
  }

  // not sure we use this
  // set duration(double d) {
  //   final digits = durationToDigits(d);
  //   if (currentTime >= d) {
  //     currentTime = d;
  //     isCompleted = true;
  //   } else {
  //     isCompleted = false;
  //   }
  // }

  double get duration {
    return durationToSeconds(digitsToDuration(p.digits));
  }

  set digits(List<int> value) {
    widget.mobj.value = p.withChanges(digits: value);
  }

  // the timerID should never change, we don't respond to widget updates
  // @override
  // void didUpdateWidget(Timer oldWidget) {
  //   super.didUpdateWidget(oldWidget);
  //   if (widget.hue != oldWidget.hue) {
  //     setState(() {
  //       hue = widget.hue;
  //     });
  //   }
  // }

  @override
  void onInitState() {
    _runningAnimation = AnimationController(
      duration: const Duration(milliseconds: 80),
      vsync: this,
    );
    _slideActivateBounceAnimation = AnimationController(
      duration: const Duration(milliseconds: 200),
      vsync: this,
    );
    _selectedUnderlineAnimation = AnimationController(
      duration: const Duration(milliseconds: 120),
      vsync: this,
    );
    _completedRecentlyAnimation = AnimationController(
      duration: const Duration(milliseconds: 510),
      vsync: this,
    );
    _ticker = createTicker((d) {
      setTime(durationToSeconds(DateTime.now().difference(p.startTime)));
    });
    _pieAtRest = Computed(
      () => !(widget.mobj.value?.isRunning ?? false) && !_shouldFade.value,
    );
  }

  @override
  dispose() {
    _runningAnimation.dispose();
    _slideActivateBounceAnimation.dispose();
    _selectedUnderlineAnimation.dispose();
    _completedRecentlyAnimation.dispose();
    _pieAtRest.dispose();
    super.dispose();
  }

  @override
  void disable() {
    if (hasDisabled) return;
    super.disable();
    _ticker.dispose();
  }

  void setTime(double nd) {
    if (currentTime == nd) {
      return;
    }
    setState(() {
      currentTime = nd;
      // we don't set the timer off/change its state, enlivenTimer bindings do that
    });
  }

  @override
  void onTimerDataChanged(TimerData d, TimerData? prev) {
    if ((prev?.isRunning ?? false) != d.isRunning) {
      if (d.isRunning) {
        _completedRecentlyAnimation.value = 0;
        _runningAnimation.forward();
        _ticker.start();
      } else {
        _runningAnimation.reverse();
        _ticker.stop();
      }
    }
    if (prev?.completedRecently != d.completedRecently && d.completedRecently) {
      // acknowledge and begin display
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final d2 = widget.mobj.peek();
        if (d2 != null && d2.completedRecently) {
          widget.mobj.value = d2.withChanges(completedRecently: false);
        }
      });
      _completedRecentlyAnimation.forward(from: 0);
    }
    // if we're just initializing for the first time and it didn't complete recently/has been acknowledged, don't run the acknowledgement animation
    if (prev == null &&
        d.runningState == TimerData.completed &&
        !d.completedRecently) {
      _completedRecentlyAnimation.value = 1;
    }
    moveAnimationTowardsState(_selectedUnderlineAnimation, d.selected);
  }

  @override
  Widget build(BuildContext context) {
    final d = presentData;
    final theme = Theme.of(context);
    final mt = OurThemeData.fromTheme(theme);
    final moveTextWhenUp = 0.1;
    final systemFont =
        Mobj.getAlreadyLoaded(systemTimerFontID, BoolType()).value ?? false;
    final clockRadius = timerWidgetRadius.value;
    final outerBackground = mt.timerculeHighlightBackground(0);
    final depth = this.depth.value;

    // final thumbSpan = Thumbspan.of(context);

    final totalDuration = durationToSeconds(digitsToDuration(d.digits));
    double dt = d.transpired;
    double pieCompletion = dt / totalDuration;
    final durationDigits = d.digits;
    // timers count down (show time remaining); stopwatches count up (elapsed).
    // round the remaining time up so it reads 0 exactly when the timer
    // completes, rather than a second early. (negative/overrun is left raw —
    // durationToDigits already rounds its magnitude up via isNegative.)
    final double remaining = totalDuration - dt;
    final double displayTime = d.kind == TimerKind.timer
        ? (remaining > 0 ? remaining.ceilToDouble() : remaining)
        : dt;
    bool timeIsNegative = displayTime < 0;
    final timeDigits = durationToDigits(
      displayTime.abs(),
      isNegative: timeIsNegative,
      padLevel: padLevelFor(durationDigits.length),
    );

    Color clockfaceBaseColor = TimerBaseState.primaryColor(
      theme.colorScheme.brightness,
      d.hue,
    );
    Color clockfaceBackgroundColor = TimerBaseState.backgroundColor(
      theme.colorScheme.brightness,
      d.hue,
    );

    List<int> withDigitsReplacedWith(List<int> v, int d) =>
        List.filled(v.length, d);

    // Selected underline animation
    Widget selectionUnderline = AnimatedBuilder(
      animation: _selectedUnderlineAnimation,
      builder: (context, child) {
        final progress = Curves.easeInOut.transform(
          _selectedUnderlineAnimation.value,
        );
        final underlineHeight = makoLineThickness;

        // the underline form
        // return Positioned(
        //   left: 0,
        //   right: 0,
        //   bottom: -underlineHeight - gap,
        //   child: FractionallySizedBox(
        //     alignment: Alignment.centerLeft,
        //     widthFactor: progress,
        //     child: Container(
        //       height: underlineHeight,
        //       decoration: BoxDecoration(
        //         color: mt.foreBackColor,
        //         borderRadius: BorderRadius.circular(underlineHeight / 2),
        //       ),
        //     ),
        //   ),
        // );

        // the hind glow form
        return Positioned.fill(
          child: SignedPadding(
            insets: EdgeInsets.symmetric(
              vertical: -underlineHeight / 2,
              horizontal: -(underlineHeight / 2 + 3),
            ),
            child: Opacity(
              opacity: progress,
              child: Transform.scale(
                scale: lerp(0.7, 1.0, progress),
                child: Container(
                  height: underlineHeight / 2,
                  decoration: BoxDecoration(
                    color: theme.brightness == .dark
                        ? clockfaceBackgroundColor.withAlpha(60)
                        : mt.foreBackColor.withAlpha(128),
                    borderRadius: BorderRadius.circular(underlineHeight * 1.5),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    Widget timeText(
      List<int> digits, {
      int? centiseconds,
      bool withTimeLevel = false,
      bool isNegative = false,
      bool bold = false,
    }) {
      // adds a second invisible but laid-out copy of the text, underneath the top text, so that if the width of the numerals changes the width of the timer doesn't. We assume that 0 is the widest digit, because it was on mako's machine. If this fails to hold, we can precalculate which is the widest digit.
      Widget fmt(List<int> ds, int? cs, {bool maybeWithTimeLevel = false}) {
        if (maybeWithTimeLevel && withTimeLevel) {
          return boring.formatTimeWithTimeLevel(
            ds,
            padLevel: padLevelFor(ds.length),
            centiseconds: cs,
          );
        }
        final base = boring.formatTime(ds);
        if (systemFont) {
          return Text(
            cs == null ? base : '$base.${cs.toString().padLeft(2, '0')}',
            overflow: TextOverflow.clip,
          );
        }
        return BandCenteredText(
          cs == null ? base : '$base.${cs.toString().padLeft(2, '0')}',
          band: InkBand.digits,
          overflow: TextOverflow.clip,
        );
      }

      return DefaultTextStyle.merge(
        style: TextStyle(
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Opacity(
              opacity: 0,
              child: fmt(
                withDigitsReplacedWith(digits, 0),
                centiseconds != null ? 0 : null,
              ),
            ),
            fmt(digits, centiseconds, maybeWithTimeLevel: true),
            if (isNegative)
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionalTranslation(
                    translation: const Offset(-1, 0),
                    child: Text('-'),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    /// this whole feature ended up being insufficiently visually clean, but I can't bring myself to remove the code yet.
    const bool showingTimeLevels = false;

    var animatedTextPartForTimer = AnimatedBuilder(
      animation: _runningAnimation,
      builder: (context, child) {
        final v = Curves.easeInCubic.transform(_runningAnimation.value);
        return FractionalTranslation(
          translation: Offset(0, lerp(-moveTextWhenUp, moveTextWhenUp, v)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              Transform.scale(
                alignment: Alignment.bottomLeft,
                scale: lerp(0.63, 1, v),
                child: timeText(
                  timeDigits,
                  isNegative: timeIsNegative,
                  bold: true,
                ),
              ),
              Transform.scale(
                alignment: Alignment.topLeft,
                scale: lerp(1, 0.63, v),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    selectionUnderline,
                    // this is where you'd set withTimeLevel to true to have that feature
                    timeText(durationDigits, withTimeLevel: showingTimeLevels),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );

    Widget titledTextPart() {
      // TextField doesn't inherit DefaultTextStyle, so the same style has to be
      // passed to it explicitly or the title changes font while being edited.
      final titleStyle = TextStyle(
        color: theme.colorScheme.onSurface,
        height: systemFont ? 1.24 : 0.71,
        fontFamily: systemFont
            ? theme.textTheme.bodyMedium!.fontFamily
            : 'Dongle',
        fontSize: systemFont ? 14 : 26,
        leadingDistribution: TextLeadingDistribution.even,
      );
      final Widget titleWidget = DefaultTextStyle.merge(
        style: titleStyle,
        child: _titleEditMode
            ? IntrinsicWidth(
                child: TextField(
                  focusNode: _titleFocusNode,
                  controller: _titleController,
                  style: titleStyle,
                  decoration: InputDecoration.collapsed(
                    hintText: 'description',
                  ),
                  onChanged: (text) {
                    widget.mobj.value = p.withChanges(title: text);
                  },
                ),
              )
            : Text(d.title!, overflow: TextOverflow.clip),
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          titleWidget,
          switch (d.kind) {
            TimerKind.timer => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                timeText(timeDigits, isNegative: timeIsNegative, bold: true),
                Text('/'),
                timeText(durationDigits, withTimeLevel: showingTimeLevels),
              ],
            ),
            TimerKind.stopwatch => timeText(
              timeDigits,
              bold: true,
              centiseconds: ((dt % 1) * 100).toInt(),
              isNegative: timeIsNegative,
              withTimeLevel: true,
            ),
            _ => throw wrongTimerVariantError(d.kind),
          },
        ],
      );
    }

    final Widget textPart = ignoreVerticalHeight(
      DefaultTextStyle.merge(
        style: TextStyle(
          height: systemFont ? 1.24 : 0.71,
          fontSize: systemFont ? 18 : 35,
          fontFamily: systemFont
              ? theme.textTheme.bodyMedium!.fontFamily
              : 'Dongle',
          leadingDistribution: TextLeadingDistribution.even,
        ),
        child: (d.title != null || _titleEditMode)
            ? titledTextPart()
            : switch (d.kind) {
                TimerKind.timer => animatedTextPartForTimer,
                TimerKind.stopwatch => timeText(
                  timeDigits,
                  bold: true,
                  centiseconds: ((dt % 1) * 100).toInt(),
                  isNegative: timeIsNegative,
                  withTimeLevel: showingTimeLevels,
                ),
                _ => throw wrongTimerVariantError(d.kind),
              },
      ),
    );

    final stopwatchPulse = d.transpired % 1;
    final stopwatchPulseProgress =
        stopwatchPulse *
        (1 -
            Curves.easeOutCubic.transform(unlerpUnit(0.84, 1, stopwatchPulse)));
    final double timerOutline = depth > 0 ? 1.4 : defaultTimerOutline;
    final double innerTimerSpan = 2 * (clockRadius - defaultTimerOutline);
    final bool stopwatchPulseFillsFace =
        theme.brightness == Brightness.dark && !parentIsTimercule();
    final stopwatchPulseMax = stopwatchPulseFillsFace
        ? innerTimerSpan * 0.87
        : innerTimerSpan - defaultTimerOutline * 2;
    final stopwatchPulseSize = lerp(
      stopwatchPulseMax,
      stopwatchPulseMax * 0.4,
      // Curves.easeOutCubic.transform(stopwatchPulse) *
      stopwatchPulseProgress,
    );

    Decoration containerShape(Color color) => d.kind == TimerKind.stopwatch
        ? ShapeDecoration(
            shape: StarBorder.polygon(
              sides: 8,
              pointRounding: 0.5,
              rotation: 45 / 2,
            ),
            color: color,
          )
        : BoxDecoration(shape: BoxShape.circle, color: color);

    // in dark mode both clockface pastels already contrast with the page
    // background on their own, so a timer standing on its own doesn't need a
    // visible fringe: paint it the same color as the clockface's own
    // background instead of the surrounding highlight, so it blends away
    // while the clockface (and its contrasting foreground) keeps the same
    // size it has in light mode. inside a timercule the fringe stays visible,
    // so the timer still reads as part of the group.
    final Color timerRingColor =
        theme.brightness == Brightness.dark && !parentIsTimercule()
        ? clockfaceBackgroundColor
        : outerBackground;

    Widget clockDial = nesting(
      [
        (next) {
          return PinAnimation(
            isPinned: whetherPinned,
            child: Container(
              width: 2 * clockRadius,
              height: 2 * clockRadius,
              padding: EdgeInsets.all(defaultTimerOutline - timerOutline),
              child: Container(
                padding: EdgeInsets.all(timerOutline),
                decoration: containerShape(timerRingColor),
                child: next,
              ),
            ),
          );
        },
      ],
      BoolSignalTween(
        signal: _pieAtRest,
        duration: const Duration(milliseconds: 90),
        builder: (context, atRestProgress, child) {
          Color litColor = lerpColor(
            clockfaceBaseColor,
            TimerBaseState.primaryColorDimmed(theme.brightness, d.hue),
            Curves.easeInOut.transform(atRestProgress),
          );
          return switch (d.kind) {
            TimerKind.timer => AnimatedBuilder(
              animation: _completedRecentlyAnimation,
              builder: (context, child) {
                var pie = Pie(
                  innerRadp:
                      (1 -
                          Curves.easeOutCubic.transform(
                                unlerpUnit(
                                  0.2,
                                  0.46,
                                  _completedRecentlyAnimation.value,
                                ),
                              ) *
                              ((defaultTimerOutline * 2) / innerTimerSpan)) *
                      (1 -
                          unlerpUnit(
                            0.5,
                            1,
                            Curves.easeInCubic.transform(
                              _completedRecentlyAnimation.value,
                            ),
                          )),
                  backgroundColor: clockfaceBackgroundColor,
                  color: litColor,
                  value: pieCompletion,
                  size: innerTimerSpan,
                );
                return pie;
              },
            ),
            TimerKind.stopwatch => Container(
              width: innerTimerSpan,
              height: innerTimerSpan,
              decoration: containerShape(clockfaceBackgroundColor),
              child: Center(
                child: Container(
                  width: stopwatchPulseSize,
                  height: stopwatchPulseSize,
                  decoration: ShapeDecoration(
                    shape: StarBorder.polygon(
                      sides: 8,
                      // it should linger in the full roundness for a moment
                      pointRounding: lerp(
                        0.5,
                        1,
                        unlerpUnit(0.0, 0.8, stopwatchPulseProgress),
                      ),
                      rotation: 45 / 2,
                    ),
                    color: litColor,
                  ),
                ),
              ),
            ),
            _ => throw wrongTimerVariantError(d.kind),
          };
        },
      ),
    );

    final bud = padBud;
    if (bud != null) {
      clockDial = SizedBox.square(
        key: clockfaceKey,
        dimension: 2 * clockRadius,
        child: AnimatedBuilder(
          animation: _appearanceAnimation,
          child: clockDial,
          builder: (context, child) =>
              Transform.translate(offset: budDisplacement(bud), child: child),
        ),
      );
    }

    return buildShell(
      context,
      Container(
        clipBehavior: Clip.none,
        height: clockRadius * 2 + timerGap,
        padding: EdgeInsets.all(timerGap / 2),
        // do a bounce animation to respond to slide to start interactions
        child: AnimatedBuilder(
          animation: _slideActivateBounceAnimation,
          builder: (context, child) => Transform.translate(
            offset:
                _slideBounceDirection *
                13.5 *
                defaultPulserFunction(_slideActivateBounceAnimation.value),
            child: child,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              clockDial,
              // the dial/text spacer collapses to 0 inside a timercule, where
              // the timer appears as a static part of a larger whole
              TweenAnimationBuilder<double>(
                tween: Tween(end: parentIsTimercule() ? 0.0 : timerGap * 0.4),
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                builder: (context, width, _) => SizedBox(width: width),
              ),
              textPart,
            ],
          ),
        ),
      ),
    );
  }
}

class const Timercule({super.key, required super.mobj, super.animateIn = true})
    extends TimerBase {
  @override
  State<Timercule> createState() => TimerculeState();
}

class TimerculeState extends TimerBaseState<Timercule> {
  final GlobalKey iWrapKey = GlobalKey();
  final ValueNotifier<Size?> _handleSizeNotifier = ValueNotifier(null);
  Map<MobjID<TimerData>, TimerBase>? timerWidgetCache;
  final frameKey = GlobalKey();

  @override
  TimerData get p => widget.mobj.peek()!;

  @override
  double get depthOffset => 1.0;

  @override
  Widget build(BuildContext context) {
    final d = presentData;
    final theme = Theme.of(context);
    final double timerHeight = timerWidgetRadius.value * 2;
    final depth = this.depth.value;
    final mt = OurThemeData.fromContext(context);
    final backgroundColor = mt.timerculeHighlightBackground(depth);
    final cornerRadius = mt.timerculeBackingCornerRadius;
    final systemFont =
        Mobj.getAlreadyLoaded(systemTimerFontID, BoolType()).value ?? false;
    Widget? titleWidget;
    if (d.title != null || _titleEditMode) {
      final titleStyle = TextStyle(
        color: theme.colorScheme.onSurface,
        height: systemFont ? 1.24 : 0.71,
        fontFamily: systemFont
            ? theme.textTheme.bodyMedium!.fontFamily
            : 'Dongle',
        fontSize: systemFont ? 15 : 26,
      );
      titleWidget = Padding(
        padding: const EdgeInsets.all(timerGap / 2),
        child: DefaultTextStyle.merge(
          style: titleStyle,
          child: _titleEditMode
              ? TextField(
                  focusNode: _titleFocusNode,
                  controller: _titleController,
                  style: titleStyle,
                  decoration: InputDecoration.collapsed(
                    hintText: 'description',
                  ),
                  onChanged: (text) {
                    widget.mobj.value = p.withChanges(title: text);
                  },
                )
              : Text(d.title!, overflow: TextOverflow.clip),
        ),
      );
    }

    Widget handleContainer({required Widget child}) => Container(
      constraints: BoxConstraints(
        minWidth: timerHeight * 0.7,
        minHeight: timerHeight + timerGap,
        maxWidth: timerHeight * 3,
      ),
      child: child,
    );

    Widget handle = handleContainer(
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          Positioned.fill(
            child: Center(
              child: timerKindIcon(
                d.kind,
                color: mt.timerculeHighlightBackground(depth + 1),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
            child: titleWidget ?? const SizedBox.shrink(),
          ),
        ],
      ),
    );

    Widget tail = Container(
      width: timerHeight * 0.333,
      height: timerHeight * 0.333,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(5)),
    );

    // apparently, sometimes Timers have to build in places where TimerScreenState is no longer in the ancestry (probably from the overlay, during dragging), so we have to retain the map and not assume we'll always be able to make the connection and fetch it.
    // in the trash bin there's no TimerScreenState; without a cache here the
    // children would be rebuilt fresh (new GlobalKeys) every rebuild and replay
    // their appear animation each time, so fall back to the BinScreen's cache.
    // this would be prettier if we had a shared Provider<WidgetCache> instead of fetching these specific hosts, but this is the only code that would be affected by a fix, so not worth doing.
    timerWidgetCache ??=
        context.findAncestorStateOfType<TimerScreenState>()?.timerWidgetCache ??
        context.findAncestorStateOfType<BinScreenState>()?.timerWidgetCache;

    final content = buildShell(
      context,
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: timerGap / 2),
        child: PinAnimation(
          isPinned: whetherPinned,
          child: Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: timerGap / 2,
                bottom: timerGap / 2,
                child: AnisizedContainer(
                  // todo: shrink background vertically by timerGap/2, if possible. If not possible, maybe build that.
                  decoration: BoxDecoration(
                    // color: TimerBaseState.backgroundColor(d.hue),
                    color: backgroundColor,
                    borderRadius: BorderRadius.circular(cornerRadius),
                  ).cornerStyled,
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: timerHeight,
                  minWidth: timerHeight,
                ),
                child: AnimoveFrame(
                  key: frameKey,
                  child: IWrap(
                    key: iWrapKey,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    alignment: WrapAlignment.end,
                    children: [
                      SizeFollower(sizeNotifier: _handleSizeNotifier),
                      ...d.children.map<Widget>(
                        (id) => getOrCreateTimerWidget(
                          timerWidgetCache,
                          id,
                          // don't animate children in for a shelved (binned)
                          // timercule — it appears as a static whole
                          animateIn: widget.mobj.isActive,
                        ),
                      ),
                      tail,
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                child: SizeReporter(
                  previousSize: _handleSizeNotifier,
                  child: handle,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return DragTarget<GlobalKey<TimerBaseState>>(
      builder: (context, candidateData, rejectedData) => content,
      onWillAcceptWithDetails: (details) {
        // we have to ensure that this timer isn't any of our ancestors
        bool checkAncestorsRecurse(Mobj<TimerData> ancestor) {
          if (ancestor.id ==
              (details.data.currentWidget! as TimerBase).mobj.id) {
            return false;
          }
          final nextAncestor = Mobj.seekTypedAlreadyLoaded(
            ancestor.peek()!.parentId!,
            TimerDataType(),
          );
          if (nextAncestor == null) {
            return true;
          } else {
            return checkAncestorsRecurse(nextAncestor);
          }
        }

        return checkAncestorsRecurse(widget.mobj);
      },
      onAcceptWithDetails: (details) {
        final iWrapInsertion = insertionOf(iWrapKey, details.offset);
        final timerId = (details.data.currentWidget! as TimerBase).mobj.id;
        final children = widget.mobj.peek()!.children;
        final Mobj<TimerData> cm =
            (details.data.currentWidget! as TimerBase).mobj;
        // Convert IWrap-space insertion index to children-space (subtract 1 for handle)
        final insertAt = (iWrapInsertion.midwayInsertionIndex() - 1).clamp(
          0,
          children.length,
        );
        final childIndex = children.indexOf(timerId);
        if (childIndex != -1) {
          // Already a child - reorder
          final (operative, atIWrap) = iWrapInsertion.cleverInsertionIndexFor(
            childIndex + 1,
            children.length + 2,
          );
          if (operative) {
            final at = (atIWrap - 1).clamp(0, children.length);
            widget.mobj.value = widget.mobj.peek()!.withChanges(
              children: children.toList()
                ..insert(at, timerId)
                ..removeAt(childIndex > at ? childIndex + 1 : childIndex),
            );
          }
        } else {
          if (cm.peek()!.parentId != null) {
            final oldList = Mobj.seekTypedsAlreadyLoaded(cm.peek()!.parentId!, [
              TimerDataType(),
              ListType(StringType()),
            ])!;
            final oldChildren = childrenOf(oldList);
            writeBackChildren(
              oldList,
              oldChildren.toList()..removeAt(oldChildren.indexOf(timerId)),
            );
          }
          widget.mobj.value = widget.mobj.peek()!.withChanges(
            children: children.toList()..insert(insertAt, timerId),
          );
          // why selected false? because if a user drags a timer onto a composite timer, it indicates that they're done editing it
          cm.value = cm.peek()!.withChanges(
            parentId: widget.mobj.id,
            selected: false,
          );
          if (cm.peek()!.isRunning) {
            _startAncestors(widget.mobj.id);
          }
        }
      },
    );
  }

  @override
  void dispose() {
    _handleSizeNotifier.dispose();
    super.dispose();
  }
}

class const FadingDial({
  super.key,
  required super.listenable,
  required final double angle,
  required final double radius,
  required final Color topColor,
  required final Color bottomColor,
  final double holeRadius = 0,
}) extends AnimatedWidget {
  Animation<double> get visibility => listenable as Animation<double>;
  @override
  Widget build(BuildContext context) {
    final vv = visibility.value;
    return FractionalTranslation(
      translation: (-0.5).offset,
      child: Transform.rotate(
        angle: angle,
        child: Opacity(
          opacity: vv,
          child: AnimatedScale(
            scale: lerp(0.9, 1.0, vv),
            duration: Duration(milliseconds: 140),
            curve: Curves.easeOut,
            child: CustomPaint(
              size: Size.square(radius * 2),
              painter: SweepGradientCirclePainter(
                topColor,
                bottomColor,
                holeRadius: holeRadius,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final timerListType = ListType(StringType());

/// A widget that displays a sequence of timers with drag and drop functionality.
/// Can optionally be displayed within a scrollview.
class const TimerTray({
  super.key,

  /// The Mobj that stores the timer data list. Replacing this with a MobjID wouldn't be a big deal
  required final Mobj<List<MobjID<TimerData>>> mobj,

  /// Background color for the sequence container
  required final Color backgroundColor,
  required final Computed<TimerWidgets> timerWidgets,

  /// Icon widget that displays above the sequence
  final Widget? icon,

  /// Whether this sequence should render within a scrollview
  final bool useScrollView = true,

  /// Callback for when a timer is dropped into this sequence
  final Function(MobjID<TimerData> timerId)? onTimerDropped,
}) extends StatefulWidget {
  @override
  State<TimerTray> createState() => TimerTrayState();
}

typedef TimerWidgets = Map<MobjID<TimerData>, TimerBase>;

class TimerTrayState extends State<TimerTray> {
  late final GlobalKey wrapKey;

  @override
  void initState() {
    super.initState();
    wrapKey = GlobalKey();
  }

  List<MobjID<TimerData>> get p => widget.mobj.peek()!;

  @override
  Widget build(BuildContext context) {
    return SignalBuilder(
      builder: (context) {
        final isRightHanded = Mobj.getAlreadyLoaded(
          isRightHandedID,
          BoolType(),
        ).value!;
        return nesting<Widget>(
          [
            // biased towards the hand while the tray is small, tapering to
            // centered once the timers come within 30 of filling the width, so
            // a full tray gets even margins instead of hugging one edge.
            (child) => TaperedAlign(
              bias: isRightHanded ? 0.8 : 0.2,
              centeringSlack: 30,
              child: child,
            ),
            // very minor bug: we can't have this yet, because resizes cause movement discontinuities. This will make scrolling the timertray feel sluggish. Fix animove.
            // (child) => AnimoveFrame(child: child),
          ],
          IWrap(
            key: wrapKey,
            textDirection: isRightHanded
                ? TextDirection.ltr
                : TextDirection.rtl,
            // TextDirection.rtl,
            clipBehavior: Clip.none,
            verticalDirection: VerticalDirection.down,
            alignment: WrapAlignment.end,
            crossAxisAlignment: .end,
            children: widget.mobj.value!
                .map((ki) => widget.timerWidgets.value[ki]!)
                .toList(),
          ),
        );
      },
    );
  }
}

class const TimerScreen({super.key}) extends SignalStatefulWidget {
  @override
  State<TimerScreen> createState() => TimerScreenState();
}

/// a circle of colors sampled from a uniform circle in the hsluv space at lightness 70
/// for some reason like none of the hsluv apis provide polar coordinates, so you can't get perceptually uniform saturation. I refuse to implement polar coordinates, so I just copied some points at constant saturation from the hsluv site.
const List<HSLuvColor> colorCircle = [
  HSLuvColor.fromHSL(0, 67, 70),
  HSLuvColor.fromHSL(26.7, 54, 70),
  HSLuvColor.fromHSL(48.1, 58, 70),
  HSLuvColor.fromHSL(81, 72, 70),
  HSLuvColor.fromHSL(111, 63, 70),
  HSLuvColor.fromHSL(134, 60, 70),
  HSLuvColor.fromHSL(158, 88, 70),
  HSLuvColor.fromHSL(180, 100, 70),
  HSLuvColor.fromHSL(205, 94, 70),
  HSLuvColor.fromHSL(234, 67, 70),
  HSLuvColor.fromHSL(262, 69, 70),
  HSLuvColor.fromHSL(294, 61, 70),
  HSLuvColor.fromHSL(326, 63, 70),
  HSLuvColor.fromHSL(346, 68, 70),
];

/// hue is in degrees
/// we might not need this, hpluv is pretty good.
HSLuvColor interpolateHuePoints(double hue, List<HSLuvColor> colorCircle) {
  assert(hue >= 0 && hue <= 360);
  hue = hue % 360;
  // then move iHint so that it's lower than or equal tohue
  int iHint = (hue / 360 * colorCircle.length).floor();
  while (colorCircle[iHint].hue > hue) {
    if (iHint == 0) {
      break;
    }
    iHint -= 1;
  }
  // but that it's the highest allowable hue
  while (iHint < colorCircle.length - 1 && colorCircle[iHint + 1].hue <= hue) {
    iHint += 1;
  }
  // now interpolate between the two colors
  final lower = colorCircle[iHint];
  final upper = colorCircle[(iHint + 1) % colorCircle.length];
  final hueDiff = iHint < colorCircle.length - 1
      ? upper.hue - lower.hue
      : 360 - lower.hue + upper.hue;
  final t = (hue - lower.hue) / hueDiff;
  return HSLuvColor.fromHSL(
    lerp(lower.hue, upper.hue, t),
    lerp(lower.saturation, upper.saturation, t),
    lerp(lower.lightness, upper.lightness, t),
  );
}

final List<double> numericRadialActivatorPositions = [-pi / 2, -pi];
void pausePlaySelected(TimerScreenState tss) {
  tss.pausePlaySelected();
}

final List<Function(TimerScreenState)> numericRadialActivatorFunctions = [
  (tss) {
    final dagc = Mobj.getAlreadyLoaded(usedDragActionRecordID, IntType());
    dagc.value = dagc.peek()! + 1;
    pausePlaySelected(tss);
  },
  (tss) {
    final dagc = Mobj.getAlreadyLoaded(usedDragActionRecordID, IntType());
    dagc.value = dagc.peek()! + 1;
    tss.numeralPressed([0, 0]);
    pausePlaySelected(tss);
  },
];

/// The revealed `(rect, cornerRadius)` of a drag ring label pill at [progress]:
/// a fully-rounded rect whose line lengthens away from the menu handle (so the
/// bar's origin end is the pill's inner end, the pinned [anchor] corner), while
/// its circle grows out of the pill point facing this item's icon, with the
/// constant-change-in-area math of the crank game progress bar.
///
/// The pill is a wide box pinned by its inner [anchor] corner, so its body sits
/// off to the side of the radial ray — the icon's bearing from the pill is not
/// the radial (menu centre -> label) bearing. [iconOffset] is the icon centre
/// measured from that pinned corner; since the bearing depends on the pill's
/// (text-dependent) width and height, the circleOrigin is resolved here, with
/// [size] in hand. Used to place the glass pill blob.
(Rect, double) pillFluidGeometry(
  Size size,
  double progress, {
  required Offset iconOffset,
  required Alignment anchor,
}) {
  // The line lengthens away from the handle: its origin end is the inner end,
  // the pinned [anchor] corner. (Cross axis ignored by the geometry.)
  final lineOrigin = anchor;

  // The circle grows out of the pill point facing the icon. Locate the disc's
  // full-radius centre (the inner end, cross-centred) and aim circleOrigin from
  // there toward the icon (whose centre, in pill-local coords, is the pinned
  // [anchor] corner plus [iconOffset]).
  final bool horiz = size.width >= size.height;
  final double maxR = (horiz ? size.height : size.width) / 2;
  final double larger = horiz ? size.width : size.height;
  final double lineLong = horiz ? lineOrigin.x : lineOrigin.y;
  final double cLong = maxR + (lineLong + 1) / 2 * (larger - 2 * maxR);
  final Offset discCentre = horiz
      ? Offset(cLong, size.height / 2)
      : Offset(size.width / 2, cLong);
  final Offset iconLocal =
      Offset(
        (anchor.x + 1) / 2 * size.width,
        (anchor.y + 1) / 2 * size.height,
      ) +
      iconOffset;
  final Offset dir = iconLocal - discCentre;
  final Alignment circleOrigin = dir.distance == 0
      ? Alignment.center
      : Alignment(dir.dx / dir.distance, dir.dy / dir.distance);

  return fluidBarGeometry(
    size,
    progress,
    lineOrigin: lineOrigin,
    circleOrigin: circleOrigin,
  );
}

class const DragActionRing({
  super.key,
  required final Offset position,
  required final Signal<int?> dragEvents,

  /// used to close the ring if another one opens
  final Listenable? suppressionBus,

  /// position represents the touch origin, visualPosition is where the visual should be centered. The reason we distinguish these things is it looks wrong or imprecise if the visual origin doesn't come from the UI element it's associated with, while the touch origin also absolutely needs to be correct or else you're injecting random error to the user choice.
  required final Offset visualPosition,
  final bool? shuntRight,
  required final List<Widget> radialActivatorIcons,
  final List<String>? radialActivatorLabels,
  required final List<double> radialActivatorPositions,

  /// which graphic this ring renders (see the blob-building branch in
  /// [buildWithGivenAnimationParameters]): the special-timer menu's sliding arc
  /// band (true) versus the numeral ring's per-item circles (false). This is the
  /// single explicit selector for the ring's kind — everything that used to be
  /// inferred from proxies (which builder was passed in, [useSpringExpansion],
  /// label presence) keys off it. Either way the blobs render as a liquid-glass
  /// [GlassLayer] (subject to the [liquidGlassOnID] setting; in flat mode the
  /// blobs still do the masking).
  required final bool arcModeNotBlobMode,

  /// when true, the ring is rendered permanently (its collapsed phase is the
  /// button itself) instead of being added/removed ephemerally: it starts
  /// closed, opens on pan-down, and returns to rest instead of self-removing.
  final bool persistent = false,

  /// set true (by the persistent host) on the ring that's bowing out after a selection. The ring stops taking input and plays its [completionAnimation] down — thinning its arc to nothing while its selection keeps sliding home — then calls [onRetireComplete] so the host drops it.
  final bool retiring = false,

  /// a persistent live ring calls this when its selection lands, so the host can retire it and stand up a fresh live ring in its place.
  final VoidCallback? onRetire,

  /// a retiring ring calls this once its completion animation finishes, so its container can remove it.
  final VoidCallback? onRetireComplete,
  final bool useSpringExpansion = false,
}) extends SignalStatefulWidget {
  /// each activator icon disc's box side, as a fraction of thumbSpan. The arc
  /// band's half-thickness is half of this.
  static const double actionRadiusFraction = 0.6;

  /// the arc band's half-thickness — equivalently the radius of its rounded end
  /// caps (the "nubs"). Since the ring fans out to one side only, this is how
  /// far the nubs poke past its center on the opposite side, so it's the
  /// clearance the ring needs from a screen edge it's anchored against.
  static double nubReach(double thumbSpan) =>
      thumbSpan * actionRadiusFraction / 2;

  @override
  State<DragActionRing> createState() => DragActionRingState();
}

class DragActionRingState extends State<DragActionRing>
    with TickerProviderStateMixin {
  int numberSelected = -1;
  // mirrors numberSelected, but not always
  int centeredNumber = -1;

  /// the selection the ring opens with (nothing). Moving off it to a real item
  /// is what dismisses the [tutorialShowLabelsAnimation] label splay.
  int initialSelectedItem = -1;

  /// The hint pills' entrance springs, whose kick/stiffness differ between glass
  /// and flat, so the cell rebuilds (disposing the old springs and re-attaching
  /// the settle listeners) whenever the glass setting is toggled. Read through
  /// [labelAnimations].
  late final ComputedWithDisposer<List<LabelSpring>> _labelAnimationsCell;
  List<LabelSpring> get labelAnimations => _labelAnimationsCell.value;

  /// per-item growth of the selection circle, so the highlight animates as the selection moves between items.
  late final List<AnimationController> selectionAnimations;

  /// physical springs tracking the arc's start and end cap angles (in handedness-rectified space). They rest at the first/last activator and both retarget to the current selection when one exists. The arc clip reads their values in lieu of a linear average over the per-item selection animations.
  late final TargetSpring _arcStartSpring;
  late final TargetSpring _arcEndSpring;

  /// 2D focal point (x/y springs) in normalized ring space — center is the
  /// origin and a selected item's slot is the unit vector at its angle. Rests at
  /// the center and is kicked out to the chosen item on selection. Read by the
  /// numeral ring's blob building (scaled to pixels) as the point the whole
  /// figure hangs off.
  late final TargetSpring _focalXSpring;
  late final TargetSpring _focalYSpring;

  /// The up/down expansion controller (when not using spring expansion), whose
  /// rise duration differs between glass and flat, so the cell rebuilds
  /// (disposing the old controller and re-wiring its closed listeners) whenever
  /// the glass setting is toggled. Null while [_spring] is in use. Read through
  /// [_upDown].
  ComputedWithDisposer<UpDownAnimationController>? _upDownCell;
  UpDownAnimationController? get _upDown => _upDownCell?.value;
  SpringExpansionController? _spring;

  /// closed listeners registered via [_addExpansionClosedListener] while [_upDown]
  /// is in use, kept so a rebuilt controller can be re-wired to them.
  final List<VoidCallback> _expansionClosedListeners = [];
  void _wireUpDownClosed(UpDownAnimationController c, VoidCallback listener) {
    c.addStatusListener((status) {
      if (status == AnimationStatus.dismissed) listener();
    });
  }

  Listenable get _expansionListenable => _upDown ?? _spring!;
  double get _expansionGrowth =>
      _upDown != null ? _upDown!.scalarValue : _spring!.value;

  void _expansionForward() {
    if (_upDown != null) {
      _upDown!.forward();
    } else {
      _spring!.forward();
    }
  }

  void _expansionReverse() {
    if (_upDown != null) {
      _upDown!.reverse();
    } else {
      _spring!.reverse();
    }
  }

  void _addExpansionClosedListener(VoidCallback listener) {
    final upDown = _upDown;
    if (upDown != null) {
      // record it so a glass-toggle rebuild of the controller re-wires it.
      _expansionClosedListeners.add(listener);
      _wireUpDownClosed(upDown, listener);
    } else {
      _spring!.addClosedListener(listener);
    }
  }

  late final AnimationController optionActivationAnimation =
      AnimationController(vsync: this, duration: Duration(milliseconds: 400));
  late final AnimationController optionConsiderationAnimation =
      AnimationController(vsync: this, duration: Duration(milliseconds: 200));

  /// 0 = fully present, 1 = thinned away to nothing. A retiring ring plays this forward to vanish; while it runs, build scales the arc's thickness (and the icons/labels) down by it.
  late final AnimationController completionAnimation = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 350),
  );

  /// 0 = unborn (rest radius scaled to 0, so the band collapses to a filled disc of halfThickness), 1 = normal rest. Forwarded on initState so every fresh ring eases in.
  late final AnimationController growInAnimation = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 220),
  );
  Function()? dragEventsSubscription;

  void _onOtherRingOpens() {
    _expansionReverse();
  }

  /// persistent rings call this once fully closed (upDown dismissed): clear the selection state. It's invisible because at growth 0 the arc is collapsed to a disc at the center regardless of selection.
  void _silentReset() {
    if (!mounted) return;
    for (final c in selectionAnimations) {
      c.value = 0;
    }
    for (final c in labelAnimations) {
      c.reset();
    }
    optionConsiderationAnimation.value = 0;
    optionActivationAnimation.value = 0;
    setState(() {
      numberSelected = -1;
      centeredNumber = -1;
    });
    // ring's invisible — jump the springs straight to rest instead of animating, so they're ready for the next open.
    final (restStart, restEnd) = _restCapAngles();
    _arcStartSpring.jump(restStart);
    _arcEndSpring.jump(restEnd);
    _focalXSpring.jump(0);
    _focalYSpring.jump(0);
  }

  /// rendered-space (handedness-rectified) angle of the activator at [i].
  double _rectifiedAngleAt(int i) {
    final isRightHanded =
        Mobj.getAlreadyLoaded(isRightHandedID, BoolType()).peek() ?? true;
    return conditionallyApplyIf<double>(
      !isRightHanded,
      flipAngleHorizontally,
      widget.radialActivatorPositions[i],
    );
  }

  /// rendered-space (handedness-rectified) angles of the first and last activators — where the arc's caps rest when nothing is selected.
  (double, double) _restCapAngles() {
    if (widget.radialActivatorPositions.isEmpty) return (0, 0);
    return (
      _rectifiedAngleAt(0),
      _rectifiedAngleAt(widget.radialActivatorPositions.length - 1),
    );
  }

  /// index-space span of the hint pills that are currently on-screen, as
  /// (lowestVisible, highestVisible), or null when none show. Used to stop each
  /// arc cap from retracting past the outermost hint still visible on its side.
  (int, int)? _visibleHintExtent() {
    int? lo, hi;
    for (int i = 0; i < labelAnimations.length; i++) {
      if (_labelShowFor(i) <= _hintVisibleThreshold) continue;
      lo ??= i;
      hi = i;
    }
    return lo == null ? null : (lo, hi!);
  }

  /// retarget the cap springs based on [numberSelected]: both onto the chosen
  /// item, or back to rest if nothing's selected — but never letting a side
  /// retract inward past the outermost hint pill still visible on that side, so
  /// the arc keeps spanning its hints until they've fully shrunk away.
  void _retargetArcSprings() {
    if (widget.radialActivatorPositions.isEmpty) {
      _arcStartSpring.target = 0;
      _arcEndSpring.target = 0;
      _retargetFocal();
      return;
    }
    final last = widget.radialActivatorPositions.length - 1;
    int startIdx = numberSelected == -1 ? 0 : numberSelected;
    int endIdx = numberSelected == -1 ? last : numberSelected;
    final extent = _visibleHintExtent();
    if (extent != null) {
      startIdx = min(startIdx, extent.$1);
      endIdx = max(endIdx, extent.$2);
    }
    _arcStartSpring.target = _rectifiedAngleAt(startIdx);
    _arcEndSpring.target = _rectifiedAngleAt(endIdx);
    _retargetFocal();
  }

  /// once a hint's reveal falls to this it stops holding its cap out, so the cap
  /// eases on toward the next still-visible hint a little before the pill fully
  /// vanishes (the fluid clip only bottoms out at 0.06) — the cap anticipates the
  /// fade rather than waiting for it to finish.
  static const double _hintVisibleThreshold = 0.2;

  /// last extent [_reevaluateHintExtent] retargeted for, so it only fires the
  /// retarget when a hint crosses [_hintVisibleThreshold], not every frame.
  (int, int)? _lastHintExtent;

  /// Hints hold their caps out while visible, but the caps are only retargeted on
  /// discrete events (selection changes, hint settle). That's too late for a fade:
  /// the cap would wait pinned until the hint reaches 0. Called from the per-frame
  /// build, this re-checks the visible extent as hints animate and retargets the
  /// moment one drops below [_hintVisibleThreshold]. The retarget is deferred to
  /// after the frame so springs aren't moved mid-build.
  void _reevaluateHintExtent() {
    final extent = _visibleHintExtent();
    if (extent == _lastHintExtent) return;
    _lastHintExtent = extent;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _retargetArcSprings();
    });
  }

  /// how revealed item [i]'s hint pill currently is: its own label spring, or the
  /// tutorial splay once the ring has grown enough for the icon to have faded in.
  /// Mirrors the `labelShowFor` used while building the pills.
  double _labelShowFor(int i) {
    final growp = _expansionGrowth;
    final baseGrow = widget.useSpringExpansion
        ? growp.clamp(0.0, 1.0)
        : Curves.easeOut.transform(unlerpUnit(0, 0.6, growp));
    final iconFade =
        unlerpUnit(0.6, 1, baseGrow) *
        lerp(1, 0.7, unlerpUnit(0, 0.36, completionAnimation.value));
    final tutorialShow = tutorialShowLabelsAnimation?.value ?? 0.0;
    return max(labelAnimations[i].value, iconFade > 0 ? tutorialShow : 0.0);
  }

  /// kick the 2D focal spring toward the chosen item's slot (unit vector at its
  /// rectified angle), or back to the center when nothing is selected.
  void _retargetFocal() {
    final Offset targetPoint;
    if (numberSelected == -1) {
      targetPoint = Offset.zero;
    } else {
      final isRightHanded =
          Mobj.getAlreadyLoaded(isRightHandedID, BoolType()).peek() ?? true;
      final a = conditionallyApplyIf<double>(
        !isRightHanded,
        flipAngleHorizontally,
        widget.radialActivatorPositions[numberSelected],
      );
      targetPoint = Offset.fromDirection(a, 1);
    }
    // Kick the 2D spring along its true direction of travel so only the on-axis
    // (radial) spring is driven — splitting a single kickSpeed across x/y rather
    // than letting each axis kick at full speed (which would aim the kick at the
    // 45° quadrant corner and add a spurious off-axis component).
    final current = Offset(_focalXSpring.value, _focalYSpring.value);
    final delta = targetPoint - current;
    final dist = delta.distance;
    final kick = dist == 0
        ? Offset.zero
        : delta / dist * _focalXSpring.kickSpeed;
    _focalXSpring.retargetWithKick(targetPoint.dx, kick.dx);
    _focalYSpring.retargetWithKick(targetPoint.dy, kick.dy);
  }

  /// the raw selection-animation value at which a freshly chosen item's
  /// highlight disc exactly matches the unselected dot it grows out of, so the
  /// first selection grows continuously from the still-visible dot. Mirrors the
  /// dot/disc radius math in the numeral ring's blob building.
  double _firstSelectionStartValue() {
    final growth = widget.useSpringExpansion
        ? _expansionGrowth.clamp(0.0, 1.0)
        : Curves.easeOut.transform(unlerpUnit(0, 0.6, _expansionGrowth));
    return unlerpUnit(0.7, 1, Curves.easeOut.transform(growth));
    // return (leafp).clamp(0.0, 1.0);
  }

  static const int nonGlassBlobRise = 500;

  @override
  void initState() {
    super.initState();
    if (widget.useSpringExpansion) {
      _spring = SpringExpansionController(vsync: this);
    } else {
      // rise duration differs by glass, so rebuild the controller when the glass
      // setting is toggled (re-wiring any registered closed listeners onto it).
      _upDownCell = ComputedWithDisposer<UpDownAnimationController>(
        (controller) => controller.dispose(),
        () {
          final glassOn =
              Mobj.getAlreadyLoaded(liquidGlassOnID, BoolType()).value ??
              (defaultTargetPlatform == TargetPlatform.iOS);
          final controller = UpDownAnimationController(
            vsync: this,
            riseDuration: Duration(
              milliseconds: glassOn ? 700 : nonGlassBlobRise,
            ),
            fallDuration: Duration(milliseconds: 200),
          );
          for (final listener in _expansionClosedListeners) {
            _wireUpDownClosed(controller, listener);
          }
          return controller;
        },
      );
    }
    // kick/stiffness differ by glass, so rebuild the hint springs (disposing the
    // old ones) when the glass setting is toggled.
    _labelAnimationsCell = ComputedWithDisposer<List<LabelSpring>>(
      (springs) {
        for (final c in springs) {
          c.dispose();
        }
      },
      () {
        final glassOn =
            Mobj.getAlreadyLoaded(liquidGlassOnID, BoolType()).value ??
            (defaultTargetPlatform == TargetPlatform.iOS);
        return List.generate(
          widget.radialActivatorPositions.length,
          (_) => LabelSpring(
            vsync: this,
            // glass mode wants it luxurious
            kickSpeed: glassOn ? 0 : 18,
            delay: Duration(milliseconds: 300),
            spring: SpringDescription.withDampingRatio(
              mass: 1,
              // glass mode actually wants this faster because it's so much slower the beginning due to the use of a cubic easein
              stiffness: glassOn ? 260 : 330,
            ),
          ),
        );
      },
    );
    selectionAnimations = List.generate(
      widget.radialActivatorPositions.length,
      (_) => AnimationController(
        vsync: this,
        duration: Duration(milliseconds: 220),
      ),
    );
    final (restStart, restEnd) = _restCapAngles();
    _arcStartSpring = TargetSpring(vsync: this, initial: restStart);
    _arcEndSpring = TargetSpring(vsync: this, initial: restEnd);
    _focalXSpring = TargetSpring(vsync: this, initial: 0);
    _focalYSpring = TargetSpring(vsync: this, initial: 0);
    widget.suppressionBus?.addListener(_onOtherRingOpens);
    if (!widget.persistent) {
      _expansionForward();
    }
    completionAnimation.addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onRetireComplete?.call();
    });
    growInAnimation.forward();
    if (widget.persistent) {
      // once fully closed, clear selection state for the next interaction.
      _addExpansionClosedListener(_silentReset);
    } else {
      optionActivationAnimation.addStatusListener((status) {
        if (!mounted) {
          return;
        }
        if (status == AnimationStatus.completed) {
          context.findAncestorStateOfType<SelfRemovalHostState>()?.remove(
            widget,
          );
        }
      });
      _addExpansionClosedListener(() {
        // wait for option activation if it's going
        if (optionActivationAnimation.isAnimating) return;
        if (!mounted) return;
        context.findAncestorStateOfType<SelfRemovalHostState>()?.remove(widget);
      });
    }
    dragEventsSubscription = widget.dragEvents.subscribe((v) {
      if (v == null) {
        if (numberSelected != -1) {
          if (widget.persistent) {
            // hand off: the host retires this ring (it'll thin away while its selection finishes sliding home) and stands up a fresh live ring.
            widget.onRetire?.call();
          } else {
            optionActivationAnimation.forward();
          }
        } else {
          _expansionReverse();
        }
        if (!widget.persistent) dragEventsSubscription?.call();
      } else if (v != -1) {
        // moving onto a real item ends the tutorial label splay.
        if (v != initialSelectedItem) {
          tutorialShowLabelsAnimation?.reverse();
        }
        if (v != numberSelected) {
          HapticFeedback.heavyImpact();
          final wasNothingSelected = numberSelected == -1;
          if (numberSelected != -1) {
            labelAnimations[numberSelected].reverse();
            selectionAnimations[numberSelected].reverse();
          }
          labelAnimations[v].forward();
          if (wasNothingSelected) {
            // first selection: the unselected dot is still visible, so grow the
            // highlight continuously out of it (from the selection value whose
            // disc matches the dot's current radius).
            selectionAnimations[v].forward(from: _firstSelectionStartValue());
          } else {
            // a choice was already held, so the sweep has hidden the dots —
            // starting from the (now-invisible) dot's width would pop. Grow from
            // wherever this item's animation already sits (usually 0).
            selectionAnimations[v].forward();
          }
          setState(() {
            numberSelected = v;
            centeredNumber = v;
            optionConsiderationAnimation.forward();
          });
          _retargetArcSprings();
        } else {
          setState(() {
            optionConsiderationAnimation.forward();
          });
        }
      } else {
        if (numberSelected != -1) {
          labelAnimations[numberSelected].reverse();
          selectionAnimations[numberSelected].reverse();
        }
        setState(() {
          numberSelected = -1;
          optionConsiderationAnimation.reverse();
          _expansionForward();
        });
        _retargetArcSprings();
      }
    });
  }

  @override
  void didUpdateWidget(DragActionRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.retiring && !oldWidget.retiring) {
      // freeze input but let the selection animation keep running; just thin the arc out to nothing, then ask the host to drop us.
      dragEventsSubscription?.call();
      dragEventsSubscription = null;
      widget.suppressionBus?.removeListener(_onOtherRingOpens);
      for (final c in labelAnimations) {
        c.reverse();
      }
      completionAnimation.forward();
    }
  }

  @override
  void dispose() {
    // the cell's disposer disposes each spring.
    _labelAnimationsCell.dispose();
    for (final c in selectionAnimations) {
      c.dispose();
    }
    optionActivationAnimation.dispose();
    optionConsiderationAnimation.dispose();
    completionAnimation.dispose();
    growInAnimation.dispose();
    _arcStartSpring.dispose();
    _arcEndSpring.dispose();
    _focalXSpring.dispose();
    _focalYSpring.dispose();
    _upDownCell?.dispose(); // its disposer disposes the current controller.
    _spring?.dispose();
    dragEventsSubscription?.call();
    widget.suppressionBus?.removeListener(_onOtherRingOpens);
    super.dispose();
  }

  Widget buildWithGivenAnimationParameters(
    double growp,
    double swipep,
    double releasep,
  ) {
    // as hints fade, let a cap ease inward as soon as one drops below the hold
    // threshold instead of waiting for it to settle at 0.
    _reevaluateHintExtent();
    final glassOn = Mobj.getAlreadyLoaded(liquidGlassOnID, BoolType()).value!;
    final theme = Theme.of(context);
    final thumbSpan = Thumbspan.of(context);
    final isRightHanded = Mobj.getAlreadyLoaded(
      isRightHandedID,
      BoolType(),
    ).value!;
    final buttonSpan = Mobj.getAlreadyLoaded(buttonSpanID, DoubleType()).value!;

    final radialRadiusMax = thumbSpan * (0.5 + 0.17);
    // how grown the ring is overall (grow-in, fall-out). selection collapse is handled by the blob builder via swipep / selections, not here.
    // When bouncy animations are on the spring path overshoots on its own (its
    // expansion spring runs underdamped), so this can sit a little above 1 —
    // the geometry lerps below then extrapolate past their targets and settle
    // back, which is the bounce.
    final baseGrow = widget.useSpringExpansion
        ? growp
        : Curves.easeOut.transform(unlerpUnit(0, 0.6, growp));
    // baseGrow with any overshoot taken back off, for the readings of it that
    // are a fraction of the way in rather than a distance travelled (a color
    // mix, the glass-to-flat blend) and have nowhere sensible to go past 1.
    final settledGrow = baseGrow.clamp(0.0, 1.0);
    final completion = Curves.easeInCubic.transform(completionAnimation.value);
    final iconFade =
        unlerpUnit(0.6, 1, baseGrow) *
        // fades a bit immediately on completion, but doesn't fade all the way out
        lerp(1, 0.7, unlerpUnit(0, 0.36, completionAnimation.value));
    final mt = OurThemeData.fromTheme(theme);
    final glassFill = mt.glassFill(glassOn);
    final onGlassFill = mt.onGlassFill(glassOn);

    // raw per-item selection growth; the blob builder owns any release recede
    // (it keeps the chosen item's highlight crisp while the sweep collapses onto
    // it, only shrinking it away at the very end of the dismissal).
    final selections = [for (final c in selectionAnimations) c.value];

    final actionRadiusMax = thumbSpan * DragActionRing.actionRadiusFraction;
    Widget dragChoiceWidget(Widget child) {
      return SizedBox(
        width: actionRadiusMax,
        height: actionRadiusMax,
        child: Padding(
          padding: EdgeInsets.all(8),
          child: Opacity(
            opacity: iconFade,
            child: IconTheme(
              data: IconThemeData(color: onGlassFill),
              child: DefaultTextStyle(
                style: controlPadTextStyle.merge(TextStyle(color: onGlassFill)),
                // Center loosens the SizedBox's tight constraints so each icon
                // can size itself (its Container/CustomPaint size: etc.) rather
                // than being forced to fill the box.
                child: Center(child: child),
              ),
            ),
          ),
        ),
      );
    }

    Offset positionFor(int actionIndex) {
      final angle = conditionallyApplyIf<double>(
        !isRightHanded,
        flipAngleHorizontally,
        widget.radialActivatorPositions[actionIndex],
      );
      return Offset.fromDirection(angle, radialRadiusMax);
    }

    final List<Widget> radialActivatorIcons = List.generate(
      widget.radialActivatorPositions.length,
      (i) {
        Offset o = positionFor(i);
        return Positioned(
          left: o.dx,
          top: o.dy,
          child: FractionalTranslation(
            translation: (-0.5).offset,
            child: dragChoiceWidget(widget.radialActivatorIcons[i]),
          ),
        );
      },
    );

    final bool hasLabels = widget.radialActivatorLabels != null;

    // Pill (hint popup) geometry relative to the ring centre, matching
    // labelWidgetAt's anchor math, so the glass path can place both a pill blob
    // and its (unclipped) text. The text is measured directly since a GlassBlob
    // needs the pill's size up front, before layout.
    final pillStyle = controlPadTextStyle.copyWith(
      color: onGlassFill,
      fontWeight: FontWeight.w700,
      leadingDistribution: .even,
      // height: 0.83,
      height: 1.0,
      fontSize: 30,
    );
    // has to be kept away from the border in glass mode because the glass border is thick chaos
    double paddingAddition = glassOn ? 6 : 3;
    final pillPadding = EdgeInsets.symmetric(
      horizontal: 12 + paddingAddition,
      vertical: 4 + paddingAddition,
    );
    ({Offset relTopLeft, Size size, Alignment anchor, Offset iconOffset})
    pillLayout(int index) {
      final angle = conditionallyApplyIf<double>(
        !isRightHanded,
        flipAngleHorizontally,
        widget.radialActivatorPositions[index],
      );
      final labelPos = Offset.fromDirection(
        angle,
        radialRadiusMax + actionRadiusMax * 0.27,
      );
      var rawTx = cos(angle);
      final rawTy = sin(angle);
      if (widget.shuntRight != null) {
        if (rawTx.abs() < 0.07) {
          rawTx = (widget.shuntRight! == isRightHanded) ? 1 : -1;
        } else {
          rawTx = rawTx.sign;
        }
      }
      final m = max(rawTx.abs(), rawTy.abs());
      final anchor = Alignment(-rawTx / m, -rawTy / m);
      final iconOffset = Offset.fromDirection(angle, -actionRadiusMax * 0.27);
      final tp = TextPainter(
        text: TextSpan(
          text: widget.radialActivatorLabels![index],
          style: pillStyle,
        ),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final size = Size(
        tp.width + pillPadding.horizontal,
        tp.height + pillPadding.vertical,
      );
      // FractionalTranslation pins the box's inner corner at labelPos; recover
      // the box top-left in the ring-centred frame.
      final frac = (Offset(rawTx / m, rawTy / m) - 1.0.offset) / 2;
      final relTopLeft =
          labelPos + Offset(frac.dx * size.width, frac.dy * size.height);
      return (
        relTopLeft: relTopLeft,
        size: size,
        anchor: anchor,
        iconOffset: iconOffset,
      );
    }

    // Every pill's geometry (in the ring-centred frame), computed once here and
    // reused below to size the box and to place the glass blobs/text.
    final pillLayouts = [
      if (hasLabels)
        for (int i = 0; i < widget.radialActivatorLabels!.length; i++)
          pillLayout(i),
    ];

    // The box the ring lives in. It must symmetrically contain the arc/icons and
    // any label pills (which splay past the ring), otherwise the glass layer clips
    // the longer ones. Pills are measured at full size so the box (and thus the
    // ring's centre) stays put as they animate in and out.
    double halfSpan = radialRadiusMax + actionRadiusMax;
    for (final lay in pillLayouts) {
      final r = lay.relTopLeft & lay.size;
      halfSpan = max(
        halfSpan,
        max(max(r.left.abs(), r.right.abs()), max(r.top.abs(), r.bottom.abs())),
      );
    }
    final double totalSpan = 2 * halfSpan;
    final center = halfSpan.offset;

    // the icons sitting on the ring surface.
    final Widget ringIcons = Transform.translate(
      offset: center,
      child: Stack(clipBehavior: Clip.none, children: radialActivatorIcons),
    );

    final Color pillTint = glassFill;
    // may be altered by arc logic
    Color ringTint = glassFill;

    final double blendRadius =
        actionRadiusMax *
        (widget.arcModeNotBlobMode
            ? glassOn
                  ? 0.33
                  : 0.26
            : glassOn
            ? 0.22
            : 0.16);

    final List<GlassBlob> pillBlobs = [];
    final List<Widget> pillTexts = [];
    for (int i = 0; i < pillLayouts.length; i++) {
      final showFor = _labelShowFor(i);
      if (showFor <= 0) continue;
      final lay = pillLayouts[i];
      final topLeft = center + lay.relTopLeft;
      final double appearance = unlerpUnit(0.06, 1, showFor) * (1 - completion);
      final (rect, radius) = pillFluidGeometry(
        lay.size,
        Curves.easeInCubic.transform(appearance),
        iconOffset: lay.iconOffset,
        anchor: lay.anchor,
      );
      // blobs have to go a bit negative to fully cease to influence their neighbors
      final double exitCompletion =
          (1 - unlerpUnit(0.0, 0.06, showFor)) * (blendRadius + 2);
      pillBlobs.add(
        GlassBlob(
          center: topLeft + rect.center,
          radii: Size(
            rect.width / 2 - exitCompletion,
            rect.height / 2 - exitCompletion,
          ),
          cornerRadius: radius,
          tint: pillTint,
        ),
      );
      pillTexts.add(
        Positioned(
          left: topLeft.dx,
          top: topLeft.dy,
          child: SizedBox(
            width: lay.size.width,
            height: lay.size.height,
            child: DefaultTextStyle(
              style: pillStyle,
              // shrink the text along with the pill's final collapse, so no
              // lingering glyph pokes past the (nearly gone) clip. Mostly
              // hidden by that clip anyway.
              child: Transform.scale(
                scale: lerp(
                  0.4,
                  1.0,
                  Curves.easeOut.transform(unlerpUnit(0, 0.2, appearance)),
                ),
                child: Padding(
                  padding: pillPadding,
                  child: BandCenteredText(widget.radialActivatorLabels![i]),
                ),
              ),
            ),
          ),
        ),
      );
    }

    // the ring graphic itself: the special-timer menu's sliding arc band, or the
    // numeral ring's per-item circles. Both respond to selection via swipep /
    // releasep / the selection springs.
    final List<double> angles = widget.radialActivatorPositions
        .map(
          (a) => conditionallyApplyIf<double>(
            !isRightHanded,
            flipAngleHorizontally,
            a,
          ),
        )
        .toList();
    // at full growth this is the arc's half-thickness / an item disc's radius, so
    // playing completion up to 1 thins the retiring ring away in place.
    final double actionRadius = (actionRadiusMax / 2) * (1 - completion);

    final List<GlassBlob> ringBlobs;
    if (widget.arcModeNotBlobMode) {
      // --- special-timer arc band: a single rounded ring-segment GlassBlob ---
      // centerline geometry: grows out of the button (radius 0 -> radius) and, on
      // selection, slides its spring-tracked caps together onto the chosen item,
      // collapsing to a disc that becomes the highlight.
      final g = baseGrow;
      final growIn = Curves.easeOutCubic.transform(growInAnimation.value);
      final fullStart = angles.first;
      final fullEnd = angles.last;
      final restArc = lerp(2 * pi, pi, Curves.easeOutCubic.transform(growIn));
      final restFocus = (fullStart + fullEnd) / 2;
      final fullArc = fullEnd - fullStart;
      final appearanceSpin = -(1 - growIn) * pi * 1.6;
      final restStart = restFocus - fullArc.sign * restArc / 2 + appearanceSpin;
      final restEnd = restFocus + fullArc.sign * restArc / 2 + appearanceSpin;
      // at rest, a thin half-arc whose radial profile matches the old icon
      // (centerline radius and thickness), opening out to straddle the icon ring.
      final restOuterR = 0.2 * buttonSpan;
      final restHalfThickness = buttonSpan * 0.08 * unlerpUnit(0, 0.4, growIn);
      final restRadius = restOuterR - restHalfThickness;
      final handednessSign = isRightHanded ? 1 : -1;
      final bandCenter =
          center + Offset(handednessSign * restRadius * 0.34, 0) * (1 - g);
      final bandRadius = lerp(restRadius, radialRadiusMax, g);
      final startAngle = lerp(restStart, _arcStartSpring.value, g);
      final endAngle = lerp(restEnd, _arcEndSpring.value, g);
      final togetherp = fullArc.abs() < 1e-6
          ? 1.0
          : unlerpUnit(fullArc.abs(), 0, (endAngle - startAngle).abs());
      double halfThickness =
          lerp(restHalfThickness, actionRadius, g) *
          (glassOn ? lerp(1, 1.12, Curves.easeIn.transform(togetherp)) : 1);
      ringTint = lerpColorThunks(
        () => mt.collapsedSpecialDragRingColor,
        () => glassOn
            ? tensionedGlassColor(context, togetherp)
            : mt.nonGlassColor,
        settledGrow,
      );

      if (halfThickness < 0.5) {
        // thinned away to nothing while retiring (completion -> 1).
        ringBlobs = const [];
      } else if ((endAngle - startAngle).abs() < 1e-3) {
        // caps slid together on a committed choice: a single highlight disc.
        ringBlobs = [
          GlassBlob(
            center: bandCenter + Offset.fromDirection(startAngle, bandRadius),
            radii: Size.square(halfThickness),
            tint: ringTint,
          ),
        ];
      } else {
        // GlassBlob wants an increasing sweep; the segment between the two bounds
        // is the same set either way (extent stays < tau), so just order them.
        var s = startAngle;
        var e = endAngle;
        if (e < s) {
          final t = s;
          s = e;
          e = t;
        }
        ringBlobs = [
          GlassBlob(
            center: bandCenter,
            radii: Size.square(bandRadius + halfThickness),
            // <= 0 (the brief radius < halfThickness grow-in) reads as "no hole"
            // -> a filled sector, an acceptable stand-in for that transient.
            holeRadius: bandRadius - halfThickness,
            startAngle: s,
            endAngle: e,
            tint: ringTint,
          ),
        ];
      }
    } else {
      // --- numeral ring: per-item circles hanging off a single focal point ---
      // The focal is a 2D spring resting at the ring center, kicked out to the
      // chosen item's slot on selection. The central blob sits on it at
      // centerRadius (grows in with the ring, collapses to nothing as a choice
      // commits); each item circle grows out of the focal toward its ring slot,
      // riding home / shrinking away as the focal lands on the choice.
      final focal =
          center +
          Offset(_focalXSpring.value, _focalYSpring.value) * radialRadiusMax;
      final growthp = Curves.easeOut.transform(baseGrow);
      // ensure the rise of the radius is always as fast as it is for non-glass (this also accidentally accelerates fall for glass, but that's okay)
      final double adjustedBlobRiseEndp =
          nonGlassBlobRise *
          timeDilation /
          _upDownCell!.peek().riseDuration.inMilliseconds;
      final leafp = unlerpUnit(adjustedBlobRiseEndp * 0.65, 1, growthp);
      final selectedRadius = actionRadius;
      final selectp = max(
        Curves.easeOut.transform(swipep),
        Curves.easeOut.transform(releasep),
      );
      final centerRadius =
          radialRadiusMax *
          Curves.easeOut.transform(
            (unlerpUnit(0, adjustedBlobRiseEndp, growthp)) * (1 - selectp),
          );
      final circleBlobs = <GlassBlob>[
        if (centerRadius > 0.5)
          GlassBlob(
            center: focal,
            radii: Size.square(centerRadius),
            tint: ringTint,
          ),
      ];
      final allShowingp =
          Curves.easeOut.transform(leafp) *
          Curves.easeOut.transform(1 - selectp);
      for (int i = 0; i < angles.length; i++) {
        // protrudes if all leaves are showing or if this one is showing.
        final protrusion = lerp(
          0.4,
          1,
          // disappearance animation is expedited if the action was fully revealed already
          1 - (1 - allShowingp) * (1 - selections[i]),
        );
        // release recede applied to the highlight the same way the discs do it.
        final sel =
            selections[i] *
            (1 - Curves.easeOut.transform(unlerpUnit(0.76, 1, releasep)));
        final r = lerp(actionRadius * allShowingp, selectedRadius, sel);
        // grow out of the focal toward this item's ring slot, at distance
        // centerRadius (or sitting right on the slot when it's within reach).
        final slot = center + Offset.fromDirection(angles[i], radialRadiusMax);
        final toSlot = slot - focal;
        final d = toSlot.distance;
        final c = (d == 0)
            ? slot
            : focal + toSlot * (centerRadius / d * protrusion);
        circleBlobs.add(
          GlassBlob(center: c, radii: Size.square(r), tint: ringTint),
        );
      }
      ringBlobs = circleBlobs;
    }

    final List<GlassBlob> blobs = [...ringBlobs, ...pillBlobs];
    final double glassiness = widget.persistent ? settledGrow : 1;
    final Widget clippedRing = blobs.isEmpty
        ? const SizedBox.shrink()
        : GlassLayer(
            backdropGroupKey: ourGlassBackdropKey,
            options: glassLerpedToFlat(
              ourGlassOptions(
                context,
                blendRadius: blendRadius,
                // refraction looks terrible on the blobmode rings
                childRefractionIntensity: widget.arcModeNotBlobMode
                    ? openingChildRefraction(baseGrow)
                    : 0,
              ),
              glassiness,
            ),
            blobs: blobs,
            child: SizedBox(
              width: totalSpan,
              height: totalSpan,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(child: ringIcons),
                  ...pillTexts,
                ],
              ),
            ),
          );

    // label pills are folded into the GlassLayer above (as blobs + text), so
    // there's nothing more to stack here.
    return IgnorePointer(
      child: FractionalTranslation(
        translation: (-0.5).offset,
        child: clippedRing,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Read the glass setting here — in the SignalStatefulElement's own build — so
    // the ring re-renders when it's toggled. The AnimatedBuilder below builds in
    // its own element, where a signal read wouldn't be tracked, so we thread the
    // value in rather than reading it there.
    return Positioned(
      left: widget.visualPosition.dx,
      top: widget.visualPosition.dy,
      child: AnimatedBuilder(
        animation: Listenable.merge([
          _expansionListenable,
          optionConsiderationAnimation,
          optionActivationAnimation,
          completionAnimation,
          growInAnimation,
          ...labelAnimations,
          ...selectionAnimations,
          _arcStartSpring,
          _arcEndSpring,
          _focalXSpring,
          _focalYSpring,
          // null until TimerScreenState wires it up; Listenable.merge skips nulls.
          tutorialShowLabelsAnimation,
        ]),
        builder: (context, child) {
          // the build function calls on some theme signals as well
          return SignalBuilder(
            builder: (context) => buildWithGivenAnimationParameters(
              _expansionGrowth,
              optionConsiderationAnimation.value,
              optionActivationAnimation.value,
            ),
          );
        },
      ),
    );
  }
}

TimerBase getOrCreateTimerWidget(
  Map<MobjID<TimerData>, TimerBase>? timerWidgetCache,
  MobjID<TimerData> id, {
  bool animateIn = false,
}) {
  if (timerWidgetCache != null && timerWidgetCache.containsKey(id)) {
    return timerWidgetCache[id]!;
  }
  final mobj = Mobj.getAlreadyLoaded(id, TimerDataType());
  final widget = mobj.peek()!.isComposite
      ? Timercule(
          key: GlobalKey<TimerculeState>(),
          mobj: mobj,
          animateIn: animateIn,
        )
      : Timer(key: GlobalKey<TimerState>(), mobj: mobj, animateIn: animateIn);
  if (timerWidgetCache != null) {
    timerWidgetCache[id] = widget;
  }
  return widget;
}

/// stuff controlling how timers bud out of the numeral pad
class PadBud({
  required final MobjID<TimerData> timer,
  required final GlobalKey face,
  required final Animation<double> progress,
}) {
  double faceRadius = 0;

  Offset? offsetFromFace;
  Offset? root;

  /// Everywhere the blob has been or is going, which the pad's layer has to
  /// cover — it clips its own shading, and the timer the blob is headed for is
  /// generally clear across the screen from the pad. Only ever grows, so the
  /// layer doesn't resize every frame while the tray settles.
  Rect? bounds;

  void reach(Rect face) {
    final r = Rect.fromPoints(
      root!,
      face.center,
    ).inflate(faceRadius + blend + 8);
    bounds = bounds?.expandToInclude(r) ?? r;
  }

  RoundRectPerimeter? _rim;
  double _rimFrom = 0;

  void traceRim(Rect rect, double cornerRadius, Offset from) {
    final rim = RoundRectPerimeter(rect, cornerRadius);
    _rim = rim;
    _rimFrom = rim.nearest(from);
  }

  /// The pair of swells running opposite ways around the pad's rim from where
  /// the blob left it, sinking back inside the panel as they go.
  List<GlassBlob> ripple(Offset origin, Color tint) {
    final rim = _rim;
    if (rim == null) return const [];
    final p = ripplePhase(progress.value);
    final radius = lerp(-lift, rippleRadius, easeOut(unlerpUnit(0, 0.2, p)));
    final sink = (rippleRadius + lift) * unlerpUnit(0.12, 1, p);
    final travelled = rippleTravel * easeOut(unlerpUnit(_rippleRunsFrom, 1, p));
    GlassBlob forDirection(double travel) {
      final (position, outward) = rim.at(_rimFrom + travel);
      return GlassBlob(
        center: position - outward * sink - origin,
        radii: Size.square(radius),
        tint: tint,
      );
    }

    return [forDirection(-travelled), forDirection(travelled)];
  }

  /// How long each part of the arrival runs for. They all start together and
  /// the controller runs for the longest, so each part takes its own slice off
  /// the front of [progress] — see [budPhase] and [ripplePhase].
  static const Duration budDuration = Duration(milliseconds: 500);
  static const Duration rippleDuration = Duration(milliseconds: 1500);
  static final Duration duration = [
    budDuration,
    rippleDuration,
  ].reduce((a, b) => a > b ? a : b);

  static double _phase(Duration part, double p) =>
      unlerpUnit(0, part.inMicroseconds / duration.inMicroseconds, p);

  /// [progress] through the blob's own journey, and through the ripple's.
  static double budPhase(double p) => _phase(budDuration, p);
  static double ripplePhase(double p) => _phase(rippleDuration, p);

  /// Where in [budPhase] the blob has broken clear of the pad's rim, which is
  /// what the ripple is a reaction to.
  static const double budBreachCompletep = 0.4;

  /// The same moment in [ripplePhase]: the parts start together, so crossing
  /// from one to the other is just the ratio of their durations.
  static final double _rippleRunsFrom =
      budBreachCompletep *
      budDuration.inMicroseconds /
      rippleDuration.inMicroseconds;

  /// The pad layer's blend radius, and how far past zero a blob's radius is
  /// carried at either end of its life: lifted past the blend it has exactly no
  /// influence, so it can appear and be dropped without the pad's silhouette
  /// twitching. See GlassBlob's "animating a blob out".
  static const double blend = 20;
  static const double lift = blend + 2;

  /// How big each of the two rim swells gets, and how far around the rim it
  /// runs before sinking back into the panel.
  static const double rippleRadius = 7;
  static const double rippleTravel = 50;

  static double travel(double p) =>
      Curves.easeOutCubic.transform(unlerpUnit(0.1, 0.8, budPhase(p)));
}

class TimerScreenState extends State<TimerScreen>
    with TickerProviderStateMixin, EffectsMixin {
  late final Signal<MobjID?> selectedTimer = Signal(null);
  late final EffectCleanup watchingForUnselection;
  late final Computed<TimerWidgets> timerWidgets;

  /// Builds the screen-owned tutorial label-splay spring, rebuilt (with the old
  /// one disposed) when the glass setting toggles so its kick/stiffness match.
  /// The global [tutorialShowLabelsAnimation] mirrors its current value.
  late final ComputedWithDisposer<LabelSpring> _tutorialShowLabelsCell;
  final Map<MobjID<TimerData>, TimerBase> timerWidgetCache = {};

  TimerBase timerScreenGetOrCreateTimerWidget(
    MobjID<TimerData> id, {
    bool animateIn = false,
  }) {
    return getOrCreateTimerWidget(timerWidgetCache, id, animateIn: animateIn);
  }

  late final Mobj<bool> isRightHandedMobj = Mobj.getAlreadyLoaded(
    isRightHandedID,
    BoolType(),
  );

  Rect numPadBounds = Rect.zero;
  double numPadCorner = 0;
  final List<PadBud> padBuds = [];
  MobjID<TimerData>? _pendingPadBud;
  late final JukeBox jukeBox = JukeBox.create();
  late final TimerHolm timerHolm;
  // note this subscribes to the mobj
  List<MobjID<TimerData>> timers() => timerListMobj.value!;
  List<MobjID<TimerData>> peekTimers() => timerListMobj.peek()!;

  GlobalKey<TimerTrayState> timerTrayKey = GlobalKey<TimerTrayState>();
  GlobalKey pinButtonKey = GlobalKey();
  GlobalKey deleteButtonKey = GlobalKey();
  GlobalKey<SelfRemovalHostState> foregroundEphemeralAnimationLayer =
      GlobalKey();
  GlobalKey<SelfRemovalHostState> backgroundEphemeralAnimationLayer =
      GlobalKey();
  final Mobj<List<MobjID<TimerData>>> timerListMobj = Mobj.getAlreadyLoaded(
    timerListID,
    timerListType,
  );
  final Mobj<List<MobjID<TimerData>>> binListMobj = Mobj.getAlreadyLoaded(
    binListID,
    timerListType,
  );
  // final Mobj<List<MobjID<TimerData>>> transientTimerListMobj =
  //     Mobj.getAlreadyLoaded(transientTimerListID, timerListType);
  late final Mobj<bool> buttonScaleDialOn = Mobj.getAlreadyLoaded(
    buttonScaleDialOnID,
    BoolType(),
  );
  late final Mobj<double> buttonSpanMobj = Mobj.getAlreadyLoaded(
    buttonSpanID,
    DoubleType(),
  );
  final List<GlobalKey<TimersButtonState>> numeralKeys =
      List<GlobalKey<TimersButtonState>>.generate(10, (i) => GlobalKey());
  final GlobalKey modeHighlightAnimoveKey = GlobalKey();
  final Signal<Offset> modeHighlightAnchor = Signal(Offset.zero);
  late AnimationController modeLivenessAnimation = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 200),
  );
  // emits whenever a drag action ring is created, so that older ones can disable themselves
  late final ChangeNotifier onNewNumeralDragActionRing = ChangeNotifier();
  late final Signal<int> hintSequence = Signal(0);
  late final Computed<bool> hasntDoneFourDragCreationsHint;
  late final Computed<bool> hasntUsedMenuTwiceHint;
  late final Computed<bool> shouldShowPaymentHint = Computed(() {
    final uses = Mobj.getAlreadyLoaded(realishTimerUsesID, IntType()).value!;
    final paymentNotRequired =
        Mobj.getAlreadyLoaded(paymentNotRequiredID, BoolType()).value ?? false;
    return !paymentNotRequired &&
        uses >= maxFreeTimerUses &&
        uses < maxFreeTimerUsersCritical;
  }, options: ComputedOptions(autoDispose: true));
  late final Computed<bool> timerculeCurrentlyDeployed = Computed(
    () => timerListMobj.value!.any(
      // we peek, because the type of a timer never changes, so this shouldn't recompute every time a root timerdata changes
      (id) => Mobj.getAlreadyLoaded(id, TimerDataType()).peek()!.isComposite,
    ),
  );
  late final Computed<bool> hasntDoneFourDragCreations = Computed(() {
    final dagc = Mobj.getAlreadyLoaded(usedDragActionRecordID, IntType());
    return dagc.value! < 4;
  }, options: ComputedOptions(autoDispose: true));
  late final Computed<bool> hasntUsedMenuTwice = Computed(() {
    return Mobj.getAlreadyLoaded(usedMenuCountID, IntType()).value! < 2;
  }, options: ComputedOptions(autoDispose: true));
  late final Computed<bool> hintDoesntGetCompositeTimersCondition = Computed(
    () =>
        timerculeCurrentlyDeployed.value &&
        !(Mobj.getAlreadyLoaded(hintGetsCompositeTimersID, BoolType()).value ??
            false),
    options: ComputedOptions(autoDispose: true),
  );
  // long enough for the staged reveal (glass, then the close/grip blobs budding
  // off it, then the controls fading up) to be legible; the dismissal doesn't
  // need the stages, so it's quicker. An UpDownAnimationController for the
  // [_buttonScaleDialRiseDelay] it can hold before rising.
  late final UpDownAnimationController buttonScaleDialAnimation =
      UpDownAnimationController(
        vsync: this,
        riseDuration: Duration(milliseconds: 340),
        fallDuration: Duration(milliseconds: 230),
      );

  /// The dial is switched on from elsewhere (the settings screen); hold off
  /// rising until that's out of the way, so it isn't revealing itself behind
  /// something else.
  static const Duration _buttonScaleDialRiseDelay = Duration(milliseconds: 400);
  late final Signal<Offset?> buttonScaleDialCenter = Signal(Offset.zero);
  final GlobalKey specialTimerCreateButtonKey = GlobalKey();
  late final Signal<double> buttonScaleDialAngle = Signal(0.0);
  final Map<MobjID, Function()> _timerDeletionSubs = {};
  final List<Function()> cleanups = [];
  late final Signal<int> currentlyPressingKey = Signal(0);
  // whether the edit popover (and its pip icons) should be popped up: a plain
  // timer is selected and the user has released the key at least once. Hoisted
  // to a Computed so consumers can Watch it directly — synchronous flips (e.g. a
  // numeral drag that starts a timer) coalesce into a single frame-time rebuild
  // instead of flashing an eagerly-driven animation.
  late final Computed<bool> editPopoversUp = Computed(() {
    final sv = selectedTimer.value;
    final timerData = sv != null
        ? Mobj.getAlreadyLoaded(sv, TimerDataType()).value
        : null;
    return timerData != null &&
        timerData.kind == TimerKind.timer &&
        (!isFirstPressForSelectedTimer.value ||
            currentlyPressingKey.value == 0);
  });
  late final Computed<bool> playButtonUp = Computed(
    () =>
        timerListMobj.value!.isNotEmpty &&
        (!isFirstPressForSelectedTimer.value ||
            currentlyPressingKey.value == 0),
  );
  late final Computed<bool> lastTimerPlaying = Computed(() {
    final id = timerListMobj.value!.lastOrNull;
    if (id == null) return false;
    return Mobj.getAlreadyLoaded(id, TimerDataType()).value?.isRunning ?? false;
  });
  late final ScrollController timersScroller = ScrollController();

  /// Rises while the timer tray is scrolled down (content slid under the pad),
  /// giving the numeral pad backing depth: a subtle shadow beneath it, or — in
  /// glass mode, where a shadow would be wrong — the pad turning to glass.
  late final UpDownAnimationController numeralBackshadowController =
      UpDownAnimationController(
        vsync: this,
        riseDuration: const Duration(milliseconds: 700),
        fallDuration: const Duration(milliseconds: 300),
      );
  late final AnimationController squishPanelController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 16000),
  );
  late final Signal<bool> isFirstPressForSelectedTimer = Signal(true);

  /// which mode is currently selected. Can be 'pin', 'delete', or 'play', any other value will be treated as 'play'
  /// we should probably persist this... but it doesn't matter much.
  late Signal<String> actionMode = Signal('play');
  double decAngleFor(int i) {
    // position for when there were only 4
    // // with an epsilon on the first one to make sure the label goes to the left
    // final lumpNudge = pi / 3 * 0.24;
    // final lumpBase = -(pi / 2 + pi / 3 + lumpNudge);
    // final lumpEnd = -pi / 2 - pi;
    // double splay(int i) => lumpBase + (i - 1) * (lumpEnd - lumpBase) / 2;
    // switch (i) {
    //   case 0:
    //     return -pi / 2 - 0.001;
    //   case 1:
    //     return splay(1);
    //   case 2:
    //     return splay(2);
    //   case 3:
    //     return splay(3);
    //   default:
    //     throw Exception('Invalid index $i');
    // }
    final base = -pi / 2;
    final s = pi / 4;
    return base - s * i;
  }

  static const Size dragActionRingIconSize = Size.square(26);

  /// Scopes a single [Builder] around [build] so it can pull the current
  /// [OurThemeData.onGlassFill] color — one lookup point shared by every
  /// special-timer drag-ring icon below, instead of each repeating its own
  /// context/theme boilerplate.
  Widget _specialTimerIcon(Widget Function(Color color) build) {
    return SignalBuilder(
      builder: (context) {
        final glassOn =
            Mobj.getAlreadyLoaded(liquidGlassOnID, BoolType()).value ??
            (defaultTargetPlatform == TargetPlatform.iOS);
        return build(OurThemeData.fromContext(context).onGlassFill(glassOn));
      },
    );
  }

  late final specialTimerCreateDragRingController = DragActionRingController(
    shuntRight: false,
    persistent: true,
    useSpringExpansion: true,
    arcModeNotBlobMode: true,
    radialActivatorFunctions: [
      addNewStopwatch,
      () => addNewCompositeTimer(TimerKind.loop),
      () => addNewCompositeTimer(TimerKind.series),
      () => addNewCompositeTimer(TimerKind.parallelStartJustified),
      () => addNewCompositeTimer(TimerKind.parallelEndJustified),
    ],
    radialActivatorPositions: List.generate(5, decAngleFor),
    radialActivatorIcons: [
      _specialTimerIcon(
        (color) => Container(
          width: dragActionRingIconSize.width * 0.95,
          height: dragActionRingIconSize.height * 0.95,
          decoration: ShapeDecoration(
            shape: StarBorder.polygon(
              sides: 8,
              pointRounding: 0.3,
              rotation: 45 / 2,
              // side: BorderSide(color: color, width: 5.75),
            ),
            color: color,
          ),
        ),
      ),
      _specialTimerIcon(
        (color) => CustomPaint(
          size: dragActionRingIconSize,
          painter: TimerculeFlatterCyclePainter(color: color),
        ),
      ),
      _specialTimerIcon(
        (color) => CustomPaint(
          size: dragActionRingIconSize,
          painter: TimerculeSerialPainter(color: color),
        ),
      ),
      _specialTimerIcon(
        (color) => CustomPaint(
          size: dragActionRingIconSize,
          painter: TimerculeParallelPainter(
            color: color,
            rightJustified: false,
          ),
        ),
      ),
      _specialTimerIcon(
        (color) => CustomPaint(
          size: dragActionRingIconSize,
          painter: TimerculeParallelPainter(color: color, rightJustified: true),
        ),
      ),
    ],
    radialActivatorLabels: const [
      'stopwatch',
      'cycle',
      'series',
      'simultaneous start',
      'simultaneous end',
    ],
  );
  late final StreamController<void> modeActivationPulse =
      StreamController<void>.broadcast();

  /// Called each time the special-timer menu is opened. While we're still in the
  /// tutorial window (the counter sits in `[0, specialTimerMenuMaxRequired)`),
  /// splay out every label and advance the counter — pinning it to -1 once it
  /// reaches the max so the tutorial never shows again.
  void _onSpecialTimerMenuOpened() {
    final m = Mobj.getAlreadyLoaded(openedSpecialTimerMenuID, IntType());
    final v = m.value ?? -1;
    if (v < 0) {
      return;
    }
    if (v >= specialTimerMenuMaxRequired) {
      m.value = -1;
    } else {
      tutorialShowLabelsAnimation?.reset();
      tutorialShowLabelsAnimation?.forward();
      final next = v + 1;
      m.value = next;
    }
  }

  void _updateNumeralBackshadow() {
    final scrolledDown = timersScroller.hasClients && timersScroller.offset > 0;
    numeralBackshadowController.towards(scrolledDown);
  }

  bool _snappingTimersScroll = false;

  /// If the tray comes to rest less than one timer up from the bottom, roll it back down to the bottom, to make sure numeral backing transparency isn't activated unwantedly
  void _settleTimersScroll() {
    if (_snappingTimersScroll || !timersScroller.hasClients) return;
    final position = timersScroller.position;
    final double span = Timer.usualHeight();
    if (position.pixels <= 0 || position.pixels >= span) return;
    _snappingTimersScroll = true;
    // the scroll end notification is dispatched from within beginActivity,
    // before it has installed the idle activity, so an animation started here
    // would be clobbered the moment we return. Wait for the stack to unwind.
    scheduleMicrotask(() {
      if (!mounted || !timersScroller.hasClients) {
        _snappingTimersScroll = false;
        return;
      }
      timersScroller
          .animateTo(
            0,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() => _snappingTimersScroll = false);
    });
  }

  @override
  void initState() {
    super.initState();

    _tutorialShowLabelsCell = ComputedWithDisposer<LabelSpring>(
      (spring) => spring.dispose(),
      () {
        final glassOn =
            Mobj.getAlreadyLoaded(liquidGlassOnID, BoolType()).value ??
            (defaultTargetPlatform == TargetPlatform.iOS);
        return LabelSpring(
          vsync: this,
          // see the matching hint-pill LabelSprings in _DragActionRingState.initState.
          kickSpeed: glassOn ? 0 : 18,
          delay: const Duration(milliseconds: 300),
          spring: SpringDescription.withDampingRatio(
            mass: 1,
            stiffness: glassOn ? 200 : 330,
          ),
        );
      },
    );
    // mirror the cell into the screen-owned global, rebuilding it on a glass toggle.
    createEffect(
      () => tutorialShowLabelsAnimation = _tutorialShowLabelsCell.value,
    );

    timersScroller.addListener(_updateNumeralBackshadow);

    hasntDoneFourDragCreationsHint = addToSequence(
      hintSequence,
      cleanups,
      0,
      hasntDoneFourDragCreations,
    );
    hasntUsedMenuTwiceHint = addToSequence(
      hintSequence,
      cleanups,
      1,
      hasntUsedMenuTwice,
    );

    // we're in charge of timer selection, so make sure nothing is selected
    if (selectedTimer.peek() == null) {
      for (final id in peekTimers()) {
        final m = Mobj.getAlreadyLoaded(id, TimerDataType());
        if (m.peek()?.selected == true) {
          m.value = m.peek()!.withChanges(selected: false);
        }
      }
    }

    timerHolm = globalTimerHolm = TimerHolm(
      list: timerListMobj,
      jukeBox: jukeBox,
      fastForwardTo: DateTime.now(),
    );

    // my impression so far is that apple forbid you from running stuff in the background on iOS (unless you're an application for which it would create bad PR for them to kill you), so you can't really make the best timer apps there. On iOS, we're going to have to approach this in a very hacky way.
    // android will support repeat timers via the foreground service
    // assuming that all permissions are granted by now.
    // Open/close the foreground service (and its persistent notification)
    // reactively: it should exist whenever the app is in the foreground or a
    // timer is active, and otherwise go away. graspForegroundService is async
    // but we don't await it — all interaction with the service is async/buffered
    // — and both calls are idempotent so re-running this effect is harmless.
    createEffect(() {
      if (foregroundServiceOpen.value) {
        graspForegroundService();
      } else {
        stopForegroundService();
      }
    });

    // While the app is backgrounded but still alive, THIS isolate is the timer
    // tracker (the service stays in app-active mode as long as heartbeats flow),
    // so it must drive the persistent notification's countdowns. When the app is
    // foregrounded the notification goes idle (the user is looking at the app);
    // when the app is killed the service isolate takes these updates over.
    createEffect(() {
      // Only drive updates when backgrounded AND there's something to show — when
      // backgrounded with no timers the service is stopped anyway, so ticking would
      // be pointless.
      if (isBackgrounded.value && someTimerActive.value) {
        _mainBgNotificationTimer ??= async.Timer.periodic(
          const Duration(seconds: 1),
          (_) => _updateBackgroundedNotification(),
        );
        _updateBackgroundedNotification();
      } else {
        _mainBgNotificationTimer?.cancel();
        _mainBgNotificationTimer = null;
        // On foreground the notification goes idle (user's in the app). When
        // backgrounded with no timers the service is stopped, so this is a no-op.
        if (!isBackgrounded.value) {
          ForegroundControl.update(title: null, text: null);
        }
      }
    });

    // make sure the mode indicator follows the current mode
    createEffect(() {
      void moveTo(GlobalKey target) {
        modeHighlightAnchor.value = boxRect(target)!.center;
        modeLivenessAnimation.forward();
      }

      if (actionMode.value == 'pin') {
        moveTo(pinButtonKey);
      } else if (actionMode.value == 'delete') {
        moveTo(deleteButtonKey);
      } else {
        modeLivenessAnimation.reverse();
      }
    });
    // resetting the button scale dial
    createEffect(() {
      if (buttonScaleDialOn.value!) {
        buttonScaleDialAnimation.forward(delay: _buttonScaleDialRiseDelay);
        buttonScaleDialCenter.value = null;
        buttonScaleDialAngle.value = 0.0;
      } else {
        buttonScaleDialAnimation.reverse();
      }
    });
    timerWidgets = Computed(() {
      TimerWidgets next = {};
      for (final t in timerListMobj.value!) {
        next[t] = timerScreenGetOrCreateTimerWidget(t, animateIn: true);
      }
      return next;
    });
    _timerIntentDrain = _drainTimerIntents;
    _drainTimerIntents();

    // watching the selected timer
    createEffect(() {
      final sv = selectedTimer.value;
      // clear selectedTimer if the selected timer is no longer selected
      if (sv != null) {
        final svm = Mobj.getAlreadyLoaded(sv, TimerDataType()).value;
        if (svm == null || svm.selected == false) {
          selectedTimer.value = null; // note, this will recurse on this effect handler, we don't want that, but it's harmless
        }
      }
    });
  }

  /// Acts on whatever android's timer intents have asked for. Deferred until the
  /// list is laid out, because [addNewTimer] scrolls it and a cold start from an
  /// intent gets here before there's anything to scroll.
  void _drainTimerIntents() {
    if (!mounted) return;
    if (!timersScroller.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _drainTimerIntents());
      return;
    }
    final requests = pendingTimerIntents.toList();
    pendingTimerIntents.clear();
    for (final request in requests) {
      switch (request.action) {
        case 'setTimer':
          final duration = request.duration;
          // Lengthless, so the ask was only for the numpad, which is already here.
          if (duration == null) break;
          final id = addNewTimer(
            digits: durationToDigits(duration.inSeconds.toDouble()),
            title: request.message,
          );
          startTimer(Mobj.getAlreadyLoaded(id, TimerDataType()), reset: true);
        case 'showTimers':
          break;
        case 'dismissTimer':
          timerHolm.dismissAlarms();
      }
    }
  }

  @override
  void dispose() {
    if (_timerIntentDrain == _drainTimerIntents) _timerIntentDrain = null;
    squishPanelController.dispose();
    timersScroller.removeListener(_updateNumeralBackshadow);
    numeralBackshadowController.dispose();
    timersScroller.dispose();
    selectedTimer.dispose();
    timerWidgets.dispose();
    buttonScaleDialCenter.dispose();
    buttonScaleDialAngle.dispose();
    actionMode.dispose();
    onNewNumeralDragActionRing.dispose();
    padBuds.clear();
    selectedTimer.dispose();
    actionMode.dispose();
    isFirstPressForSelectedTimer.dispose();
    currentlyPressingKey.dispose();
    modeLivenessAnimation.dispose();
    modeActivationPulse.close();
    for (final unsub in _timerDeletionSubs.values) {
      unsub();
    }
    for (final c in cleanups) {
      c();
    }
    timerHolm._backgroundedReaction();
    timerHolm._newTimerReaction?.cancel();
    timerHolm._newTimerReaction = null;
    // the cell's disposer disposes the current spring.
    _tutorialShowLabelsCell.dispose();
    tutorialShowLabelsAnimation = null;
    super.dispose();
  }

  void openTimerMenu(
    BuildContext context,
    GlobalKey<TimerBaseState> timerKey,
    MobjID<TimerData> timerID,
  ) {
    final menuCountMobj = Mobj.getAlreadyLoaded(usedMenuCountID, IntType());
    if ((menuCountMobj.peek() ?? 0) < 2) {
      menuCountMobj.value = (menuCountMobj.peek() ?? 0) + 1;
    }
    Rect p = boxRect(timerKey)!;
    final arrowHeight = TimerMenu.buttonHeight * 0.36;
    final theme = Theme.of(context);
    final mt = OurThemeData.fromTheme(theme);
    final glassOn =
        Mobj.getAlreadyLoaded(liquidGlassOnID, BoolType()).value ??
        (defaultTargetPlatform == TargetPlatform.iOS);
    final foregroundColor = mt.onPopupMenuFill(glassOn);
    const double menuItemPadding = TimerMenu.itemPadding;
    TimerData td = Mobj.getAlreadyLoaded(timerID, TimerDataType()).peek()!;
    // per-timer highlight colors tend to clash with materialYou menu color
    Color inkColor = td.isComposite || materialYouOn()
        ? foregroundColor
        : TimerBaseState.backgroundColor(theme.brightness, td.hue);
    // Items inject their press highlight into the menu body's glass, so they
    // need its layer; it's made here rather than in TimerMenu because both
    // sides of that split need it. —Opus 5
    final glassLayerKey = GlobalKey<GlassLayerState>();
    Widget menuItem(
      BuildContext context,
      bool isRightHanded,
      Widget icon,
      String label,
      Function(Offset?) action, {
      TextStyle? labelStyle,
      double extraBottom = 0,
      double extraTop = 0,
    }) {
      // The padding is resolved here rather than left to an EvenPadding inside,
      // because the swell blob has to be inset by the same amount to land on
      // the row the eye sees — the tap target runs to the column's edges, and
      // the leading item's also covers the nub's headroom. —Opus 5
      return EvenPadBuilder((context, extraPadding) {
        final insets =
            extraPadding.resolve(top: menuItemPadding + arrowHeight) +
            EdgeInsets.only(top: extraTop, bottom: extraBottom);
        // in glass mode the swelling glass blob *is* the press feedback, so the
        // ink well stands down rather than the two of them stacking up.
        final Widget button = InkButton(
          backgroundColor: Colors.transparent,
          inkColor: glassOn
              ? Colors.transparent
              : inkColor.withValues(alpha: 0.6),
          inkColorFaded: glassOn
              ? Colors.transparent
              : inkColor.withValues(alpha: 0.3),
          onTapUpGlobalPosition: action,
          onTap: () {
            Navigator.of(context).pop();
          },
          child: Padding(
            padding: insets,
            child: Row(
              mainAxisSize: MainAxisSize.max,
              mainAxisAlignment: isRightHanded
                  ? MainAxisAlignment.start
                  : MainAxisAlignment.end,
              children: reverseIfNot(isRightHanded, [
                SizedBox(
                  width: TimerMenu.buttonHeight,
                  height: TimerMenu.buttonHeight,
                  child: Center(child: icon),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 3, right: 3),
                    child: Text(
                      label,
                      style:
                          labelStyle ??
                          theme.textTheme.bodyMedium!.copyWith(
                            color: foregroundColor,
                          ),
                    ),
                  ),
                ),
                SizedBox(width: TimerMenu.buttonHeight * 0.2),
              ]),
            ),
          ),
        );
        return glassOn
            ? GlassMenuButton(glassLayerKey, button, insets: insets)
            : button;
      });
    }

    double separatorHeight = 14;
    int numberOfItems = 5;
    double totalVisibleMenuItemHeight =
        TimerMenu.buttonHeight * numberOfItems +
        separatorHeight +
        menuItemPadding * 2;

    _showMenuDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Timer menu',
      barrierColor: mt.lowestBackColor.withAlpha(0),
      // glass mode reveals the menu body a touch slower.
      // transitionDuration: Duration(milliseconds: glassOn ? 320 : 280),
      transitionDuration: Duration(milliseconds: 280),
      // The downward swing is a quick shrink; keep the dialog (and its barrier)
      // alive exactly that long so it unmounts as the shrink finishes.
      reverseTransitionDuration: _kMenuDownDuration,
      transitionBuilder: (context, animation, secondaryAnimation, child) =>
          child,
      pageBuilder: (context, animation, secondaryAnimation) {
        return SignalBuilder(
          builder: (context) {
            bool isRightHanded = isRightHandedMobj.value!;
            return TimerMenu(
              timerID: timerID,
              glassLayerKey: glassLayerKey,
              arrowHeight: arrowHeight,
              centerOn: p,
              // we're making it square :3 it was initially as wide as the screen, but it occurred to me that all of the crispest menus aren't, and then I thought about whether it really needed to be wide, and the answer is no, because to open a menu your thumb has to already be over there above it
              estimatedWidth: totalVisibleMenuItemHeight,
              animation: animation,
              revealDuration: Duration(milliseconds: glassOn ? 500 : 370),
              items: [
                menuItem(
                  context,
                  isRightHanded,
                  Icon(Icons.delete, color: foregroundColor),
                  'Delete',
                  (_) {
                    deleteTimer(timerID);
                  },
                  extraBottom: separatorHeight / 2,
                ),
                // although dividing delete from the other actions which imply an absense of intention to delete is important, we're going to not have an unclickable separator. Two reasons. 1) it's hard to make it compatible with the inkwell effect, it doesn't look good. 2) Expanding a button and so making it harder to miss and hit a neighbor is almost equivalent to adding a separation. If you were to expand each neighbor by the separator width, it would be equivalent (but the menu would take up more space).
                // SeparatorGradient(color: indentColor, height: separatorHeight),
                menuItem(
                  context,
                  isRightHanded,
                  extraTop: separatorHeight / 2,
                  Transform.rotate(
                    angle: -pi / 2,
                    child: Icon(
                      Icons.rotate_90_degrees_cw_rounded,
                      color: foregroundColor,
                    ),
                  ),
                  'Reset',
                  (_) {
                    resetTimer(timerID);
                  },
                ),
                menuItem(
                  context,
                  isRightHanded,
                  Icon(Icons.push_pin, color: foregroundColor),
                  'Pin',
                  (_) {
                    togglePin(timerID);
                  },
                ),
                Builder(
                  builder: (context) {
                    return menuItem(
                      context,
                      isRightHanded,
                      Icon(Icons.music_note, color: foregroundColor),
                      td.soundEffect?.name ?? 'default',
                      (tapPoint) {
                        WidgetsBinding.instance.addPostFrameCallback((_) async {
                          final result = await Navigator.push<AudioInfo?>(
                            this.context,
                            OurPageRoute(
                              builder: (context) => AlarmSoundPickerScreen(
                                perTimerMode: true,
                                initialPerTimerSelection: td.soundEffect,
                              ),
                            ),
                          );
                          final mobj = Mobj.getAlreadyLoaded(
                            timerID,
                            TimerDataType(),
                          );
                          mobj.value = mobj.peek()!.withChanges(
                            soundEffect: result,
                            soundEffectNull: result == null,
                          );
                        });
                      },
                      labelStyle: td.soundEffect == null
                          ? theme.textTheme.bodyMedium!.copyWith(
                              color: foregroundColor.withValues(alpha: 0.5),
                            )
                          : null,
                    );
                  },
                ),
                menuItem(
                  context,
                  isRightHanded,
                  Icon(Icons.label_outline, color: foregroundColor),
                  'Title',
                  (_) {
                    final wk =
                        timerWidgetCache[timerID]?.key
                            as GlobalKey<TimerBaseState>?;
                    wk?.currentState?.enterTitleEditMode();
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  void takeActionOn(MobjID<TimerData> timerID) {
    String mode = actionMode.peek();
    if (mode == 'pin') {
      togglePin(timerID);
    } else if (mode == 'delete') {
      deleteTimer(timerID);
    } else {
      mode = 'play';
      toggleRunning(
        Mobj.getAlreadyLoaded(timerID, TimerDataType()),
        reset: false,
      );
    }
    modeActivationPulse.add(null);
    _selectTimer(null);
  }

  void numeralPressed(List<int> number) {
    if (selectedTimer.peek() == null) {
      isFirstPressForSelectedTimer.value = true;
      addNewTimer(selected: true, digits: stripZeroes(number));
    } else {
      isFirstPressForSelectedTimer.value = false;
      final mt = Mobj.getAlreadyLoaded(selectedTimer.peek()!, TimerDataType());
      List<int> ct = List.from(mt.peek()!.digits);
      for (int n in number) {
        ct.add(n);
      }
      mt.value = mt.peek()!.withChanges(digits: ct);
    }
  }

  void togglePin(MobjID<TimerData> timerID) {
    Mobj.fetch(timerID, type: TimerDataType()).then((mt) {
      bool pp = mt.peek()!.pinned;
      // this feature is benign but behaviorally maximalist to the point of being ugly and confusing
      // if (pp && !mt.peek()!.isRunning) {
      //   deleteTimer(timerID);
      // } else {
      //   mt.value = mt.peek()!.withChanges(pinned: !pp);
      // }
      mt.value = mt.peek()!.withChanges(pinned: !pp);
    });
  }

  // Add new method to handle key events
  void _handleKeyPress(KeyEvent event) {
    if (event is! KeyDownEvent) {
      return;
    }
    // Handle number keys 0-9
    int? kn = recognizeDigitPress(event.logicalKey);
    if (kn != null) {
      numeralPressed([kn]);
    } else {
      switch (event.logicalKey) {
        case LogicalKeyboardKey.backspace:
          _backspace();
          break;
        case LogicalKeyboardKey.keyP:
        case LogicalKeyboardKey.space:
        case LogicalKeyboardKey.enter:
          pausePlaySelected();
          break;
        case LogicalKeyboardKey.keyN:
          addNewTimer(selected: true);
          break;
      }
    }
  }

  void _openThankAuthorScreen() {
    Navigator.push(
      context,
      OurPageRoute(builder: (context) => ThankAuthorScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    // print('TimerScreenState build');
    ThemeData theme = Theme.of(context);
    Size screenSize = MediaQuery.sizeOf(context);
    OurThemeData mt = OurThemeData.fromTheme(theme);
    final thumbSpan = Thumbspan.of(context);

    final buttonSpan = buttonSpanMobj.value!;
    final bottomGutter = max(
      thumbSpan * 0.53,
      MediaQuery.of(context).padding.bottom,
    );
    final bool padLandscape =
        Mobj.getAlreadyLoaded(padLandscapeID, BoolType()).value ?? false;
    final int padWidth = padLandscape ? 4 : 3;
    double backingInflation = buttonSpan * 0.14;
    // double backingInflation = timerGap / 2;
    final controlsh =
        bottomGutter + 4 * buttonSpan + backingInflation - backingInflation;
    // Calculate the vertical space generally taken by Timer widgets (tallest, including padding).
    final timerHeight = Timer.usualHeight();
    bool isRightHanded = isRightHandedMobj.value!;
    // Color editActionColor = theme.colorScheme.onSurfaceVariant;
    Color editActionColor = mt.veryLowProminenceColor;

    Widget iconScaledToPip(Widget icon, {ReadonlySignal<bool>? upSignal}) {
      return SignalBuilder(
        builder: (context) {
          final up = (upSignal ?? editPopoversUp).value;
          return TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0.0, end: up ? 1.0 : 0.0),
            duration: up
                ? const Duration(milliseconds: 125) // rise
                : const Duration(milliseconds: 125), // fall
            builder: (context, t, child) {
              final p = (up ? Curves.easeInOut : Curves.easeInOut).transform(t);
              // final double p = 1;
              return Opacity(
                // opacity: lerp(0.56, 1, 1),
                opacity: 1,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (p != 1)
                      Container(
                        width: buttonSpan * 0.12,
                        height: buttonSpan * 0.12,
                        decoration: BoxDecoration(
                          color: editActionColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                    Transform.scale(scale: p, child: child),
                  ],
                ),
              );
            },
            child: Center(child: icon),
          );
        },
      );
    }

    Widget proportionedIcon(Widget icon) {
      return ScalingAspectRatio(
        child: SizedBox(width: 50, height: 50, child: Center(child: icon)),
      );
    }

    var specialTimerCreateButton = Builder(
      builder: (context) => TimersButton(
        // label: Icon(Icons.select_all),
        // label: Icon(Icons.border_outer_rounded),
        key: specialTimerCreateButtonKey,
        // label: const SpecialTimerShapesLabel(),
        // the ManyIcon is now drawn by the persistent drag ring (its collapsed
        // phase); this keeps the button's footprint for hit testing only.
        label: const ScalingAspectRatio(child: SizedBox(width: 50, height: 50)),
        onPanDown: (Offset p) {
          _onSpecialTimerMenuOpened();
          specialTimerCreateDragRingController.onPanDown(
            context,
            p,
            boxRect(specialTimerCreateButtonKey)!.center,
          );
        },
        onPanUpdate: (Offset p) {
          specialTimerCreateDragRingController.onPanUpdate(context, p);
        },
        onPanEnd: () {
          specialTimerCreateDragRingController.onPanEnd(context);
        },
      ),
    );

    // --- the button-scale dial ---------------------------------------------
    // A knurled knob: turning it scales the control buttons. Hanging off it are
    // a close button (top left) and a drag grip (right), and all three are one
    // fused glass body, so it reads as a single object you can grab anywhere.
    // Deliberately in fixed logical pixels rather than buttonSpan units — this
    // is the thing that *sets* buttonSpan, so it mustn't squirm under the
    // finger while you turn it.
    const double dialDiscR = 70;
    const double dialCloseR = 21;
    const double dialHandleR = 20;
    const double dialHandleCorner = 16;
    const double dialKnobNestlingp = 0.2;
    // the knurled rim is inset from the blob contour: the glass masks its
    // content to the blob, so bumps drawn out at the rim would just be clipped
    // to the circle and the rotation would be invisible.
    const double dialKnurlInset = 13;
    const double dialLineThickness = 3;
    Offset dialClosePos(double p) => Offset.fromDirection(
      -pi * 3 / 4,
      dialDiscR -
          dialCloseR +
          (2 * dialCloseR - dialKnobNestlingp * dialDiscR) * p,
    );
    Offset dialHandlePos(double p) => Offset(
      dialDiscR -
          dialHandleR +
          (2 * dialHandleR - dialKnobNestlingp * dialDiscR) * p,
      0,
    );
    // headroom for the bevel and backdrop blur, which reach outside the contour
    final Rect dialBox = Rect.fromCircle(center: Offset.zero, radius: dialDiscR)
        .expandToInclude(
          Rect.fromCircle(center: dialClosePos(1), radius: dialCloseR),
        )
        .expandToInclude(
          Rect.fromCircle(center: dialHandlePos(1), radius: dialHandleR),
        )
        .inflate(26);
    // the disc's centre in the glass layer's local coordinates

    final buttonScaleDial = SignalBuilder(
      builder: (context) {
        if (buttonScaleDialCenter.value == null) {
          // Offset p = Offset(screenSize.width * 0.23, screenSize.height / 2);
          // if (!isRightHanded) {
          //   p = Offset(screenSize.width - p.dx, p.dy);
          // }
          buttonScaleDialCenter.value = Offset(
            screenSize.width / 2,
            screenSize.height -
                min(screenSize.height / 2, screenSize.width * 0.63),
          );
        }
        final glassOn =
            Mobj.getAlreadyLoaded(liquidGlassOnID, BoolType()).value ??
            (defaultTargetPlatform == TargetPlatform.iOS);
        // the dial's blobs read as a primary-toned accent object rather than
        // a neutral glass one when materialYou, so they pick up the
        // wallpaper tint instead of the usual glass neutral.
        final dialFill = materialYouOn()
            ? theme.colorScheme.primaryContainer
            : mt.glassFill(glassOn);
        final containerColor = materialYouOn()
            ? theme.colorScheme.onPrimaryContainer
            : mt.onGlassFill(glassOn);
        final onDialFill = containerColor;
        // read here, in the SignalBuilder's own build, rather than down in the
        // AnimatedBuilder (whose element wouldn't track the read).
        final dialAngle = buttonScaleDialAngle.value;
        return positionedAt(
          buttonScaleDialCenter.value! + dialBox.topLeft,
          AnimatedBuilder(
            animation: buttonScaleDialAnimation,
            builder: (context, child) {
              final p = buttonScaleDialAnimation.scalarValue;
              // final fallp = Curves.easeOut.transform(
              //   buttonScaleDialAnimation.value.$2,
              // );
              if (p <= 0) return const SizedBox.shrink();
              // Same shape of reveal as the numeral ring: the disc's glass
              // arrives first, the close and grip blobs bud out of it, and only
              // once the body has settled do the controls fade up onto it.
              final budp = Curves.easeOut.transform(unlerpUnit(0.3, 0.9, p));
              final knobp = Curves.easeOutCubic.transform(
                unlerpUnit(0.4, 1, p),
              );
              final Offset dialOrigin = -dialBox.topLeft;

              final blobs = <GlassBlob>[
                GlassBlob(
                  center: dialOrigin,
                  radii: Size.square(dialDiscR * knobp),
                  tint: containerColor,
                ),
                if (budp > 0.01) ...[
                  GlassBlob(
                    center: dialOrigin + dialClosePos(budp) * knobp,
                    radii: Size.square(dialCloseR * knobp),
                    tint: containerColor,
                  ),
                  GlassBlob(
                    center: dialOrigin + dialHandlePos(budp) * knobp,
                    radii: Size.square(dialHandleR * knobp),
                    cornerRadius: dialHandleCorner,
                    cornerContinuity: 0,
                    tint: containerColor,
                  ),
                ],
              ];

              // places a child box centred on [c], in disc-centred coordinates
              Positioned atDial(Offset c, double halfSpan, Widget child) =>
                  Positioned(
                    left: dialOrigin.dx + c.dx - halfSpan,
                    top: dialOrigin.dy + c.dy - halfSpan,
                    width: halfSpan * 2,
                    height: halfSpan * 2,
                    child: child,
                  );

              return GlassLayer(
                backdropGroupKey: ourGlassBackdropKey,
                options: ourGlassOptions(
                  context,
                  // a fat bridge while the satellites are still budding off,
                  // tightening as they arrive.
                  blendRadius: lerp(34, 26, budp),
                  // knurl and controls bend with the disc as it forms, flat
                  // once it has settled.
                  childRefractionIntensity: openingChildRefraction(p),
                ),
                blobs: blobs,
                child: SizedBox(
                  width: dialBox.width,
                  height: dialBox.height,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // the knob: turning it anywhere on the disc scales the
                      // buttons. Its square hit box overlaps the satellites'
                      // boxes at the corners, so they come after it here and
                      // win those taps.
                      atDial(
                        Offset.zero,
                        dialDiscR,
                        // the clip keeps the grab area to the disc proper —
                        // without it the opaque box would also claim the
                        // empty corners of its square.
                        ClipOval(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onPanUpdate: (details) {
                              final aa = angleFrom(
                                buttonScaleDialCenter.peek()!,
                                details.globalPosition - details.delta,
                              );
                              final ab = angleFrom(
                                buttonScaleDialCenter.peek()!,
                                details.globalPosition,
                              );
                              final a = shortestAngleDistance(aa, ab);
                              buttonScaleDialAngle.value += a;
                              buttonSpanMobj.value = clampDouble(
                                buttonSpanMobj.value! + a * 1.2,
                                12,
                                screenSize.width / 5,
                              );
                            },
                            // the scalloped disc, which is the whole point: a
                            // plain disc turning under your finger gives no
                            // feedback that anything is happening. The label
                            // rides around with it for the same reason.
                            child: Padding(
                              padding: const EdgeInsets.all(dialKnurlInset),
                              child: Transform.scale(
                                scale: Curves.easeOut.transform(
                                  unlerpUnit(0.2, 1, p),
                                ),
                                child: Transform.rotate(
                                  angle: dialAngle,
                                  child: Container(
                                    alignment: Alignment.center,
                                    decoration: ShapeDecoration(
                                      color: dialFill,
                                      shape: const StarBorder(
                                        points: 18,
                                        innerRadiusRatio: 0.9,
                                        pointRounding: 0.5,
                                        valleyRounding: 0.5,
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(6),
                                      child: Text(
                                        "turn me",
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: onDialFill,
                                          fontSize: 30,
                                          fontFamily: 'Dongle',
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      atDial(
                        dialClosePos(1),
                        dialCloseR,
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            buttonScaleDialOn.value = false;
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(6.0),
                            child: CrossIcon(
                              lineWidth: dialLineThickness,
                              color: dialFill,
                            ),
                          ),
                        ),
                      ),
                      atDial(
                        dialHandlePos(1),
                        dialHandleR,
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanUpdate: (details) {
                            buttonScaleDialCenter.value =
                                buttonScaleDialCenter.value! + details.delta;
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(6.0),
                            child: GripBarsIcon(
                              lineWidth: dialLineThickness,
                              color: dialFill,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );

    // the lower part of the screen
    final buttonSize = Size(buttonSpan, buttonSpan);
    // this code is supposed to nudge things over a little to be perfectly centered if stuff is very close to being centered.
    // makes it much easier to keep gaps between timers and gap between bottom timer and control pad backing equal
    // double backingDeflation = timerGap / 2;
    double tentativeRightPos =
        screenSize.width -
        max(buttonSpan / 2, DragActionRing.nubReach(thumbSpan) + timerGap);
    // distance from the anchor (inner-palette column) to the horizontal center of the numeral pad
    final double padCenterOffset = (padWidth + 1) / 2.0 * buttonSpan;
    final imperfection =
        ((tentativeRightPos - padCenterOffset) - screenSize.width / 2) /
        screenSize.width;
    if (imperfection.abs() < 0.034) {
      tentativeRightPos = screenSize.width / 2 + padCenterOffset;
    }
    final topRightControlAnchor = Offset(
      tentativeRightPos,
      screenSize.height - controlsh + buttonSpan / 2 + backingInflation,
    );

    // final topLeftPos = topRightPos + Offset(-buttonSpan * 5, 0);
    /// pi and spani are in buttonSpan units
    Rect controlGridBound(Offset pi, Size spani) {
      Offset point = (topRightControlAnchor + pi * buttonSpan);
      if (!isRightHanded) {
        point = Offset(
          screenSize.width - point.dx - (spani.width - 1) * buttonSpan,
          point.dy,
        );
      }
      return ((point - sizeToOffset(buttonSize / 2)) & (spani * buttonSpan));
    }

    final configButton = TimersButton(
      key: configButtonKey,
      label: SizedBox(
        width: buttonSpan * 0.43,
        height: buttonSpan * 0.43,
        child: Hero(
          tag: 'configButton',
          child: HamburgerIcon(color: mt.reducedProminenceColor),
          // child: HamburgerIcon(color: theme.colorScheme.onSurfaceVariant),
        ),
      ),
      // onPanDown feels more responsive of course, but it's inconsistent with usual behavior of touch interfaces, so I'm not sure which is better
      // onPanDown: (_) {
      onPanEnd: () {
        Navigator.push(
          context,
          OurPageRoute(builder: (context) => SettingsScreen()),
        );
      },
    );

    final Rect numeralBackingRect = controlGridBound(
      padLandscape ? Offset(-4, 0) : Offset(-3, 0),
      padLandscape ? Size(4, 3) : Size(3, 4),
    ).inflate(backingInflation);
    final double numeralBackingRadius = buttonSpan / 2 + backingInflation;
    // Transparent headroom around the pad: a GlassLayer clips its shading to
    // its own bounds, so the bevel and rim shine of a blob flush with the edge
    // would be cut off. The flat path pads back in by the same amount, so the
    // pad lands in the same place either way.
    const double numeralBackingPadding = 26.0;
    final Rect numeralBackingBox = numeralBackingRect.inflate(
      numeralBackingPadding,
    );
    numPadBounds = numeralBackingRect;
    numPadCorner = numeralBackingRadius;
    Widget numeralBacking = Positioned.fromRect(
      rect: numeralBackingBox,
      child: SignalBuilder(
        builder: (context) {
          final continuous = continuousCornersOn();
          final glassOn = Mobj.getAlreadyLoaded(
            liquidGlassOnID,
            BoolType(),
          ).value!;
          return AnimatedBuilder(
            animation: Listenable.merge([
              numeralBackshadowController,
              for (final bud in padBuds) bud.progress,
            ]),
            builder: (context, child) {
              final shadowp = Curves.easeInOut.transform(
                numeralBackshadowController.scalarValue,
              );
              final double glassiness = glassOn ? shadowp : 0;
              final Color padTint = mt.foreBackColor.withValues(
                // deliberately not mt.glassColor: the pad keeps its own
                // surface color and only picks up a little transparency,
                // so going to glass barely disturbs the layout's colors.
                alpha: lerp(1, 0.65, glassiness),
              );
              Widget flatPad() => Padding(
                padding: const EdgeInsets.all(numeralBackingPadding),
                child: Container(
                  constraints: BoxConstraints.expand(),
                  decoration: BoxDecoration(
                    color: mt.foreBackColor,
                    borderRadius: BorderRadius.circular(numeralBackingRadius),
                    boxShadow: shadowp <= 0
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: standardShadowOpacity * shadowp,
                              ),
                              blurRadius: standardShadowRadius,
                              spreadRadius: 1,
                            ),
                          ],
                  ).cornerStyledWith(continuous),
                ),
              );
              if (padBuds.isEmpty && glassiness <= 0) return flatPad();
              var layerRect = numeralBackingBox;
              for (final bud in padBuds) {
                final b = bud.bounds;
                if (b != null) layerRect = layerRect.expandToInclude(b);
              }
              final Offset origin = layerRect.topLeft;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  if (glassiness <= 0) flatPad(),
                  Positioned.fromRect(
                    rect: layerRect.shift(-numeralBackingBox.topLeft),
                    child: GlassLayer(
                      backdropGroupKey: ourGlassBackdropKey,
                      options: glassLerpedToFlat(
                        ourGlassOptions(
                          context,
                          mode: GlassMode.glass,
                          blendRadius: PadBud.blend,
                          // the backing has no child (the numerals sit above
                          // it), so keep it on the plain-mask path throughout.
                          childRefractionIntensity: 0,
                        ),
                        glassiness,
                      ),
                      blobs: [
                        GlassBlob(
                          center: numeralBackingRect.center - origin,
                          radii: numeralBackingRect.size / 2,
                          cornerRadius: numeralBackingRadius,
                          cornerContinuity: continuous ? 1 : 0,
                          tint: padTint,
                        ),
                      ],
                      blobBuilder: padBuds.isEmpty
                          ? null
                          : (size) {
                              // this.context: the buds are measured against the
                              // screen, like everything else here, not against
                              // the pad box the builder's context sits in
                              final screenBox =
                                  this.context.findRenderObject() as RenderBox?;
                              final blobs = <GlassBlob>[];
                              for (final bud in padBuds) {
                                final offset = bud.offsetFromFace;
                                final face = boxRectRelativeTo(
                                  boring.renderBox(bud.face),
                                  screenBox,
                                );
                                // final h = lerp(
                                //   -PadBud.lift,
                                //   bud.faceRadius,
                                //   PadBud.radius(bud.progress.value),
                                // );
                                if (offset == null ||
                                    face == null ||
                                    bud.faceRadius <= -PadBud.lift) {
                                  continue;
                                }
                                blobs.add(
                                  GlassBlob(
                                    center: face.center + offset - origin,
                                    radii: Size.square(bud.faceRadius),
                                    holeRadius: bud.faceRadius,
                                    blendRadius:
                                        PadBud.blend *
                                        (1 -
                                            Curves.easeOut.transform(
                                              unlerpUnit(
                                                0.7,
                                                1,
                                                PadBud.budPhase(
                                                  bud.progress.value,
                                                ),
                                              ),
                                            )),
                                    tint: padTint,
                                  ),
                                );
                                blobs.addAll(bud.ripple(origin, padTint));
                              }
                              return blobs;
                            },
                      child: const SizedBox.expand(),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );

    final numeralPartAnchor = Offset(-3, 0);
    final innerPaletteAnchor = Offset(0, 0);
    final controls = [
      numeralBacking,
      ...List.generate(9, (i) {
        int ix = i % 3;
        int iy = i ~/ 3;
        if (Mobj.getAlreadyLoaded(
          padVerticallyAscendingID,
          BoolType(),
        ).value!) {
          iy = 2 - iy;
        }
        if (!isRightHanded) {
          ix = 2 - ix;
        }
        final ii = i + 1;
        return Positioned.fromRect(
          rect: controlGridBound(
            numeralPartAnchor + Offset(ix.toDouble(), iy.toDouble()),
            Size(1, 1),
          ),
          child: NumeralButton(
            digits: [ii],
            timerButtonKey: numeralKeys[ii],
            otherDragActionRingStarted: onNewNumeralDragActionRing,
          ),
        );
      }),
      Positioned.fromRect(
        rect: controlGridBound(
          numeralPartAnchor + (padLandscape ? Offset(-1, 2) : Offset(0, 3)),
          Size(1, 1),
        ),
        child: NumeralButton(
          digits: [0],
          timerButtonKey: numeralKeys[0],
          otherDragActionRingStarted: onNewNumeralDragActionRing,
        ),
      ),
      Positioned.fromRect(
        rect: controlGridBound(innerPaletteAnchor + Offset(0, 0), Size(1, 1)),
        child: specialTimerCreateButton,
      ),
      Positioned.fromRect(
        rect: controlGridBound(innerPaletteAnchor + Offset(0, 1), Size(1, 1)),
        child: configButton,
      ),
      // // squish button
      // Positioned.fromRect(
      //   rect: controlGridBound(innerPaletteAnchor + Offset(0, 2), Size(1, 1)),
      //   child: TimersButton(
      //     label: proportionedIcon(Icons.view_sidebar_outlined),
      //     onPanEnd: () {

      //       // if (squishPanelController.status == AnimationStatus.forward ||
      //       //     squishPanelController.status == AnimationStatus.completed) {
      //       //   squishPanelController.reverse();
      //       // } else {
      //       //   squishPanelController.forward();
      //       // }
      //     },
      //   ),
      // ),
    ];

    Widget editFadeButton(
      Offset gridPos,
      Widget button,
      int i, {
      ReadonlySignal<bool>? upSignal,
    }) {
      final up = upSignal ?? editPopoversUp;
      return Positioned.fromRect(
        rect: controlGridBound(gridPos, Size(1, 1)),
        child: SignalBuilder(
          builder: (context) =>
              IgnorePointer(ignoring: !up.value, child: button),
        ),
      );
    }

    final editBackspaceButton = editFadeButton(
      padLandscape ? Offset(-4, 0) : Offset(-2, 3),
      TimersButton(
        label: proportionedIcon(
          iconScaledToPip(
            PaintedBackspaceIcon(size: 12, color: editActionColor),
          ),
        ),
        onPanDown: (_) {
          // without this, currentlyPressingKey going to 1 would briefly close the buttons (and ignore the press) while isFirstPressForSelectedTimer is still true
          isFirstPressForSelectedTimer.value = false;
          _backspace();
        },
      ),
      0,
    );
    final editPlayButton = editFadeButton(
      padLandscape ? Offset(-4, 1) : Offset(-1, 3),
      TimersButton(
        label: proportionedIcon(
          iconScaledToPip(
            SignalBuilder(
              builder: (context) => PausePlayIcon(
                playing: lastTimerPlaying.value,
                size: 12,
                color: editActionColor,
              ),
            ),
            upSignal: playButtonUp,
          ),
        ),
        onPanEnd: () {
          pausePlayLast();
        },
      ),
      1,
      upSignal: playButtonUp,
    );

    // I considered adding another hint text (suggesting that the user go into settings and choose a preferred audio) but to do this properly we should have like a toast behavior, and it was such a bizarre feature and not worth it yet.

    final hintMargin = thumbSpan * 0.2;
    final hintTray = Positioned(
      left: hintMargin,
      top: MediaQuery.of(context).padding.top + hintMargin,
      // width: screenSize.width * 0.71 - hintMargin,
      right: hintMargin,
      child: Column(
        spacing: 8,
        children: [
          Builder(
            builder: (context) {
              final dir = isRightHanded ? "left" : "right";
              return HintToast(
                showCondition: hasntDoneFourDragCreationsHint,
                message:
                    """when you press a number, you can drag up or to the $dir. this will activate the new timer. (dragging $dir adds a pair of zeroes to it before activating it.)""",
              );
            },
          ),
          HintToast(
            showCondition: hasntUsedMenuTwiceHint,
            message: "you can press and hold (and release) a timer to bring open a menu that allows additional actions (such as deleting or editing it)",
          ),
          HintToast(
            showCondition: hintDoesntGetCompositeTimersCondition,
            message: "'Timercules' like 'cycle' and 'series' allow you to drag other timers into them. You can use those to create pomodoro timers, which some people find useful for productivity and focus, or multi-stage sequence timers, which are useful for carrying out complex recipes with precise timings.",
          ),
          HintToast(
            showCondition: shouldShowPaymentHint,
            child: GestureDetector(
              onTap: _openThankAuthorScreen,
              child: SignalBuilder(
                builder: (context) {
                  final count = Mobj.getAlreadyLoaded(
                    realishTimerUsesID,
                    IntType(),
                  ).value!;
                  final hintColor = OurThemeData.fromContext(context)
                      .hintTextColor;
                  return RichText(
                    text: TextSpan(
                      children: [
                        WidgetSpan(
                          child: Icon(
                            Icons.info_rounded,
                            size: 16,
                            color: hintColor,
                          ),
                        ),
                        const WidgetSpan(child: SizedBox(width: 4)),
                        TextSpan(
                          text:
                              "You've used $count timers. Please pay for the app soon",
                          style: theme.textTheme.bodyMedium!.copyWith(
                            color: hintColor,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );

    final timersWidget = TimerTray(
      key: timerTrayKey,
      timerWidgets: timerWidgets,
      mobj: timerListMobj,
      backgroundColor: mt.lowestBackColor,
      icon: Icon(Icons.push_pin), // You can customize this icon
      useScrollView: true,
    );

    return nesting(
      [
        (child) => AnimoveFrame(child: child),
        (child) {
          final dark = theme.brightness == Brightness.dark;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              systemNavigationBarContrastEnforced: false,
              systemNavigationBarDividerColor: mt.lowestBackColor.withAlpha(0),
              systemNavigationBarColor: mt.lowestBackColor.withAlpha(0),
              systemNavigationBarIconBrightness: dark
                  ? Brightness.light
                  : Brightness.dark,
            ),
            child: child,
          );
        },
        (child) => Scaffold(
          backgroundColor: mt.lowestBackColor,
          resizeToAvoidBottomInset: false,
          body: child,
        ),
        // Scrim behind a transparent status bar — rarely visible since the
        // timer UI sits below it, but keeps contrast if content reaches the top.
        (child) => Stack(
          children: [
            child,
            StatusBarBackdrop(background: mt.lowestBackColor),
          ],
        ),
        (child) => Focus(
          autofocus: true,
          onKeyEvent: (node, event) {
            if (FocusManager.instance.primaryFocus != node) {
              return KeyEventResult.ignored;
            }
            _handleKeyPress(event);
            return KeyEventResult.handled;
          },
          child: child,
        ),
        // the dragtarget for the timer tray encompasses the entire TimerScreen so that you can drop above or below the widget to get above or below the top or bottom row. Otherwise, this can be difficult or impossible, which is a problem when you consider timercules, which unlike timers, can't be dragged after by dragging onto the second half
        (child) => DragTarget<GlobalKey<TimerBaseState>>(
          builder: (context, candidateData, rejectedData) => child,
          onMove: (DragTargetDetails<GlobalKey<TimerBaseState>> details) {},
          onAcceptWithDetails: (details) {
            final wrapKey = timerTrayKey.currentState!.wrapKey;
            final p = timerListMobj.peek()!;
            final insertion = insertionOf(wrapKey, details.offset);
            final timerId = (details.data.currentWidget! as TimerBase).mobj.id;
            final currentIndex = p.indexWhere((t) => t == timerId);
            final Mobj<TimerData> cm =
                (details.data.currentWidget! as TimerBase).mobj;
            doInsertion(int at) {
              writeBackChildren(timerListMobj, p.toList()..insert(at, timerId));
            }

            //transaction start
            if (cm.peek()!.parentId == null) {
              doInsertion(insertion.midwayInsertionIndex());
            } else {
              final oldList = Mobj.seekTypedsAlreadyLoaded(
                cm.peek()!.parentId!,
                [TimerDataType(), ListType(StringType())],
              )!;
              final oldChildren = childrenOf(oldList);
              final oldIndex = oldChildren.indexOf(timerId);
              simpleRemove() {
                writeBackChildren(
                  oldList,
                  oldChildren.toList()..removeAt(oldIndex),
                );
              }

              if (cm.peek()!.parentId == timerListMobj.id) {
                assert(
                  currentIndex != -1,
                  "item wasn't found inside of its owningList",
                );
                if (insertion.index != currentIndex) {
                  final (operative, at) = insertion.cleverInsertionIndexFor(
                    currentIndex,
                    p.length,
                  );
                  if (operative) {
                    timerListMobj.value = p.toList()
                      ..insert(at, timerId)
                      ..removeAt(
                        currentIndex > at ? currentIndex + 1 : currentIndex,
                      );
                  }
                }
              } else {
                doInsertion(insertion.midwayInsertionIndex());
                simpleRemove();
              }
            }
            cm.value = cm.peek()!.withChanges(parentId: timerListMobj.id);

            bool noDuplicates<T>(List<T> v) {
              for (int i = 0; i < v.length; ++i) {
                for (int j = i + 1; j < v.length; ++j) {
                  if (v[i] == v[j]) return false;
                }
              }
              return true;
            }

            assert(noDuplicates(p));
            //transaction end
          },
        ),
      ],
      SelfRemovalHost(
        key: backgroundEphemeralAnimationLayer,
        builder: (children, context) {
          return Stack(
            children: [
              ...children,
              SelfRemovalHost(
                key: foregroundEphemeralAnimationLayer,
                builder: (children, context) => ConstrainedBox(
                  constraints: BoxConstraints.expand(),
                  child: Stack(
                    children:
                        [
                          Positioned.fill(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                AnimatedBuilder(
                                  animation: squishPanelController,
                                  builder: (context, child) {
                                    final w =
                                        screenSize.width *
                                        0.7 *
                                        squishPanelController.value;
                                    return SizedBox(
                                      width: w,
                                      child: w <= 0
                                          ? null
                                          : SquishBoundaryPlane(
                                              theme: theme,
                                              mt: mt,
                                            ),
                                    );
                                  },
                                ),
                                Expanded(
                                  child:
                                      NotificationListener<
                                        ScrollEndNotification
                                      >(
                                        onNotification: (notification) {
                                          if (notification.depth == 0) {
                                            _settleTimersScroll();
                                          }
                                          return false;
                                        },
                                        child: SingleChildScrollView(
                                          controller: timersScroller,
                                          reverse: true,
                                          child: Padding(
                                            padding: EdgeInsets.only(
                                              top:
                                                  screenSize.height -
                                                  controlsh -
                                                  timerHeight -
                                                  timerGap / 2,
                                              bottom: controlsh + timerGap / 2,
                                            ),
                                            child: timersWidget,
                                          ),
                                        ),
                                      ),
                                ),
                              ],
                            ),
                          ),
                          ...controls,
                          editBackspaceButton,
                          editPlayButton,
                          specialTimerCreateDragRingController
                              .buildPersistentRing(
                                key: const ValueKey('specialTimerRing'),
                                visualCenter: controlGridBound(
                                  innerPaletteAnchor + Offset(0, 0),
                                  Size(1, 1),
                                ).center,
                              ),
                          buttonScaleDial,
                          hintTray,
                          SignalBuilder(
                            builder: (context) {
                              final uses = Mobj.getAlreadyLoaded(
                                realishTimerUsesID,
                                IntType(),
                              ).value!;
                              final paymentNotRequired =
                                  Mobj.getAlreadyLoaded(
                                    paymentNotRequiredID,
                                    BoolType(),
                                  ).value ??
                                  false;
                              if (uses < maxFreeTimerUsersCritical ||
                                  paymentNotRequired) {
                                return const SizedBox.shrink();
                              }
                              return Positioned(
                                left: isRightHanded ? 0 : null,
                                right: isRightHanded ? null : 0,
                                bottom:
                                    screenSize.height -
                                    numeralBackingRect.top +
                                    timerHeight * 0.45,
                                child: IconButton(
                                  onPressed: _openThankAuthorScreen,
                                  tooltip: 'Pay for the app',
                                  iconSize: 120,
                                  color: Color(0xffff0026),
                                  icon: const Icon(Icons.warning_sharp),
                                ),
                              );
                            },
                          ),
                        ] +
                        children,
                  ),
                ),
                // we stack a bunch of stuff here that's not ephemeral because that's allowed
              ),
            ],
          );
        },
      ),
    );
  }

  void pausePlaySelected({bool reset = false}) {
    final id = selectedTimer.peek();
    if (id != null) {
      if (toggleRunning(
        Mobj.getAlreadyLoaded(id, TimerDataType()),
        reset: reset,
      )) {
        _selectTimer(null);
      }
    }
  }

  // toggles the lowest timer (the one at the end of the list), regardless of
  // what's selected. Drives the always-available pause/play popover button.
  void pausePlayLast({bool reset = false}) {
    final id = peekTimers().lastOrNull;
    if (id != null) {
      if (toggleRunning(
            Mobj.getAlreadyLoaded(id, TimerDataType()),
            reset: reset,
          ) &&
          selectedTimer.peek() == id) {
        _selectTimer(null);
      }
    }
  }

  PadBud? claimPadBud(
    MobjID<TimerData> id, {
    required GlobalKey face,
    required Animation<double> progress,
  }) {
    if (_pendingPadBud != id) return null;
    _pendingPadBud = null;
    if (!(Mobj.getAlreadyLoaded(liquidBirthAnimationID, BoolType()).peek() ??
        false)) {
      return null;
    }
    final bud = PadBud(timer: id, face: face, progress: progress);
    padBuds.add(bud);
    _padBudsChanged();
    void whenDone(AnimationStatus status) {
      if (status != AnimationStatus.completed) return;
      progress.removeStatusListener(whenDone);
      endPadBud(bud);
    }

    progress.addStatusListener(whenDone);
    return bud;
  }

  void endPadBud(PadBud bud) {
    if (!padBuds.remove(bud)) return;
    _padBudsChanged();
  }

  void _padBudsChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  Offset? padBudOffset(PadBud bud, Rect face) {
    if (numPadBounds.isEmpty) return null;
    bud.faceRadius = face.shortestSide / 2;
    if (bud.root == null) {
      bud.root = rectEdgeArrow(
        numPadBounds.deflate(
          min(face.shortestSide, numPadBounds.shortestSide / 2),
        ),
        face.center,
      ).$1;
      bud.traceRim(numPadBounds, numPadCorner, face.center);
    }
    bud.reach(face);
    return (bud.root! - face.center) * (1 - PadBud.travel(bud.progress.value));
  }

  MobjID<TimerData> addNewTimer({
    int? runningState,
    bool? selected,
    List<int>? digits,
    String? title,
  }) {
    bool selecting = selected ?? false;

    final ntid = createTimerMobj(
      runningState: runningState ?? TimerData.completed,
      selected: selecting,
      digits: digits ?? const [],
      title: title,
    );
    _pendingPadBud = ntid;
    ensureNotificationPermission();

    if (selecting) {
      _selectTimer(ntid);
    }

    cleanOldTimers(except: ntid);

    timersScroller.animateTo(
      0,
      duration: Duration(milliseconds: 180),
      curve: Curves.easeInOutCubic,
    );
    return ntid;
  }

  void addNewStopwatch() {
    final ntid = UuidV4().generate();
    _pendingPadBud = ntid;

    // we leak this. By not deleting it, it will stay in the db and registry as a root object
    Mobj<TimerData>.clobberCreate(
      ntid,
      type: TimerDataType(),
      initial: TimerData(
        startTime: DateTime.now(),
        runningState: TimerData.running,
        hue: nextRandomHue(),
        selected: false,
        digits: const [],
        ranTime: Duration.zero,
        isGoingOff: false,
        parentId: timerListMobj.id,
        kind: TimerKind.stopwatch,
      ),
    );
    Mobj.getAlreadyLoaded(hasCreatedTimerID, BoolType()).value = true;
    ensureNotificationPermission();
    final n = Mobj.getAlreadyLoaded(numberOfTimersCreatedID, IntType());
    n.value = n.peek()! + 1;

    timerListMobj.value = peekTimers().toList()..add(ntid);

    cleanOldTimers(except: ntid);

    timersScroller.animateTo(
      0,
      duration: Duration(milliseconds: 180),
      curve: Curves.easeInOutCubic,
    );
  }

  void addNewCompositeTimer(TimerKind kind) {
    final ntid = UuidV4().generate();
    Mobj<TimerData>.clobberCreate(
      ntid,
      type: TimerDataType(),
      // pinned starts true for composite timers because they're not so often faster to recreate than to reuse, so it's going to be very rare that the user wants them autodeleted
      initial: TimerData(
        kind: kind,
        hue: nextRandomHue(),
        selected: false,
        parentId: timerListMobj.id,
      ),
    );
    timerListMobj.value = peekTimers().toList()..add(ntid);
    final n = Mobj.getAlreadyLoaded(numberOfTimersCreatedID, IntType());
    n.value = n.peek()! + 1;

    cleanOldTimers(except: ntid);
    timersScroller.animateTo(
      0,
      duration: Duration(milliseconds: 180),
      curve: Curves.easeInOutCubic,
    );
  }

  /// The cap honoured by [AutodeleteMode.retain60].
  static const int autoCleanRetentionCap = 60;

  void cleanOldTimers({MobjID<TimerData>? except}) {
    switch (autoDeleteMode(
      Mobj.getAlreadyLoaded(autodeleteModeID, IntType()).peek(),
    )) {
      case AutodeleteMode.bin:
        // bin every (previous) unpinned nonplaying timer
        for (final tid in peekTimers().toList()) {
          if (tid == except) continue;
          final t = Mobj.getAlreadyLoaded(tid, TimerDataType());
          if (trivialAndClearable(t, null)) {
            deleteTimer(tid);
          }
        }
      case AutodeleteMode.retain60:
        // bin the oldest clearable ones (from the beginning (top) of the list) until at most [retainModeCap] remain
        var overflow = peekTimers().length - autoCleanRetentionCap;
        if (overflow <= 0) break;
        final toDelete = [];
        for (final tid in peekTimers().toList()) {
          if (overflow <= 0) break;
          if (tid == except) continue;
          final t = Mobj.getAlreadyLoaded(tid, TimerDataType());
          if (trivialAndClearable(t, null)) {
            toDelete.add(t);
          }
          --overflow;
        }
        for (final t in toDelete) {
          deleteTimer(t.id);
        }
      case AutodeleteMode.off:
        break;
    }
  }

  void _selectTimer(MobjID<TimerData>? timerID) {
    if (selectedTimer.peek() != null) {
      final oldMobj = Mobj.getAlreadyLoaded(
        selectedTimer.peek()!,
        TimerDataType(),
      );
      oldMobj.value = oldMobj.peek()!.withChanges(selected: false);
    }
    selectedTimer.value = timerID;
    if (timerID != null) {
      final newMobj = Mobj.getAlreadyLoaded(timerID, TimerDataType());
      newMobj.value = newMobj.peek()!.withChanges(selected: true);
    }
  }

  void _backspace() {
    if (selectedTimer.peek() != null) {
      final mobj = Mobj.getAlreadyLoaded(
        selectedTimer.peek()!,
        TimerDataType(),
      );
      List<int> digits = List.from(mobj.peek()!.digits);

      if (digits.isEmpty) {
        deleteTimer(selectedTimer.peek()!);
      } else {
        digits.removeLast();
        if (digits.isEmpty) {
          deleteTimer(selectedTimer.peek()!);
        } else {
          mobj.value = mobj.peek()!.withChanges(digits: digits);
        }
      }
    } else {
      // _selectAction('delete');
      if (timers().isNotEmpty) {
        deleteTimer(timers().last);
      }
    }
  }

  void deleteTimer(MobjID ki) {
    // everything the user deletes goes to the trash bin so it can be restored;
    // it's only truly destroyed later by the bin's pruning. (The cascade that
    // really nulls a composite's children on final deletion lives in
    // enlivenTimer, not here.)
    binTimer(ki);
  }

  /// Shelves a timer into the trash bin: keeps its Mobj (and, for a composite,
  /// its children) alive but inactive, pulls it off the screen with the usual
  /// disappearance animation, detaches it from its parent (the timer list, or
  /// the composite it lived in), and remembers it in [binListMobj] so it can be
  /// restored. Also prunes anything that's overstayed its welcome.
  void binTimer(MobjID<TimerData> ki) {
    final mobj = Mobj.getAlreadyLoaded(ki, TimerDataType());
    final d = mobj.peek();
    if (d == null) return;
    // stop it running so it doesn't keep ticking / fire an alarm while shelved
    if (d.isRunning) {
      pauseTimer(mobj, reset: false);
    }
    // play the slide-up exit animation on the live widget before it leaves its
    // tray (it gets lifted into the ephemeral overlay, so detaching it from the
    // list below won't collide with it)
    final exiting = timerWidgetCache[ki];
    final exitingState = (exiting?.key as GlobalKey?)?.currentState;
    if (exitingState is TimerBaseState) {
      exitingState.playExitAnimation();
    }
    if (selectedTimer.peek() == ki) {
      _selectTimer(null);
    }
    // detach from whatever was holding it — the root timer list or a composite
    final parent = Mobj.seekTypedsAlreadyLoaded(d.parentId!, [
      TimerDataType(),
      ListType(StringType()),
    ]);
    if (parent != null && parent.peek() != null) {
      writeBackChildren(parent, childrenOf(parent).toList()..remove(ki));
    }
    mobj.value = mobj.peek()!.withChanges(parentId: binListID);
    // shelve the whole subtree: kept in the db but not preloaded next launch,
    // and append to the bin (newest last, matching how the timer list appends
    // new timers so the tray lays them out the same way)
    setTimerSubtreeActive(mobj, false);
    binListMobj.value = [...binListMobj.peek()!, ki];
    cleanBin();
  }

  static const Duration binRetention = Duration(days: 12);
  static const int binMaxRetained = 60;

  /// Destroys binned timers that have either been in bin for longer than [binRetention] or fallen outside the [binMaxRetained] most recently deleted. Gets run each time something is binned. Age is estimated from last modification time, which can be messed with if the user drags one timer into another while it's in the bin, but it doesn't really matter.
  Future<void> cleanBin() async {
    final now = DateTime.now();
    final List<Future<Mobj<TimerData>>> futureEntries = binListMobj
        .peek()!
        .map((id) => Mobj.fetch(id, type: TimerDataType()))
        .toList();
    List<Mobj<TimerData>> nextEntries = [];
    List<Mobj<TimerData>> removedEntries = [];
    for (final f in futureEntries) {
      try {
        final Mobj<TimerData> e = await f;
        if ((now.difference(e.lastTimestamp).compareTo(binRetention)) < 0) {
          nextEntries.add(e);
        } else {
          removedEntries.add(e);
        }
      } catch (_) {
        // it got deleted somehow already, we'll drop it from the list
      }
    }
    if (nextEntries.length > binMaxRetained) {
      final overflow = nextEntries.length - binMaxRetained;
      removedEntries.addAll(nextEntries.slice(0, overflow));
      nextEntries = nextEntries.slice(overflow);
    }
    // no update if nothing was dropped
    if (nextEntries.length != binListMobj.peek()!.length) {
      binListMobj.value = nextEntries.map((m) => m.id).toList();
    }
    // complete the deletion
    for (Mobj<TimerData> dt in removedEntries) {
      dt.value = null;
    }
  }

  void removeTimer(MobjID ki) {
    // Check if timer exists in the list
    if (!peekTimers().contains(ki)) {
      return;
    }

    timerListMobj.value = peekTimers().toList()
      ..removeWhere((timer) => timer == ki);

    if (selectedTimer.peek() == ki) {
      _selectTimer(null);
    }
  }

  Mobj<TimerData>? selectedOrLastTimerState() {
    if (selectedTimer.peek() != null) {
      return Mobj.getAlreadyLoaded(selectedTimer.peek()!, TimerDataType());
    } else {
      final lt = peekTimers().lastOrNull;
      if (lt != null) {
        return Mobj.getAlreadyLoaded(lt, TimerDataType());
      }
      return null;
    }
  }
}

/// manages a drag action ring. Use by calling the onPanDown, onPanUpdate, and onPanEnd methods from yours. Assumes that there's a SelfRemovalHostState above the given context, for the DragActionRing to live in.
/// dispose when you're done with it
class DragActionRingController({
  /// just visually closes the ring on trigger. Doesn't really need to be in controller but whatever.
  final ChangeNotifier? suppressingNotifier,
  required final List<Function()> radialActivatorFunctions,
  required final List<double> radialActivatorPositions,
  final List<String>? radialActivatorLabels,
  required final List<Widget> radialActivatorIcons,

  /// forwarded to [DragActionRing.arcModeNotBlobMode]: the sliding arc band
  /// (true) versus the numeral ring's per-item circles (false).
  required final bool arcModeNotBlobMode,

  /// when true, the ring is rendered permanently by [buildPersistentRing]
  /// instead of being added to a SelfRemovalHost on pan-down.
  final bool persistent = false,

  /// whether to shunt text to the right or to the left, when the angle is close to a vertical position. Important for radial menus that're closer to the side of the screen. It's with respect to handedness, the meaning flips when the handedness flips.
  final bool? shuntRight,
  final bool useSpringExpansion = false,
}) {
  this
    : assert(
        radialActivatorIcons.length == radialActivatorPositions.length,
        'DragActionRingController: radialActivatorIcons and radialActivatorPositions should have the same length',
      ),
      assert(
        radialActivatorFunctions.length == radialActivatorIcons.length,
        'DragActionRingController: radialActivatorFunctions and radialActivatorIcons should have the same length',
      );
  static const dragActionActivationThresholdThumbs = 0.165;

  /// -1 means nothing is selected, number means item has been selected, null means dismissed
  late final Signal<int?> _dragEvents = Signal(
    null,
    options: SignalOptions(name: 'dragEvents'),
  );
  ReadonlySignal<int?> get dragEvents => _dragEvents;
  // UpDownAnimationController? get numeralDragIndicator =>
  //     numeralDragActionRing?.currentState?.widget.upDownAnimation;
  // AnimationController? get numeralDragIndicatorSelect =>
  //     numeralDragActionRing?.currentState?.widget.optionActivationAnimation;
  // GlobalKey<NumeralDragActionRingState>? numeralDragActionRing;
  Offset _startDrag = Offset.zero;
  bool dragActionRingDisabled = false;

  void disable() {
    dragActionRingDisabled = true;
  }

  void dispose() {
    _dragEvents.dispose();
    suppressingNotifier?.removeListener(disable);
  }

  SelfRemovalHostState getSelfRemovalHostState(BuildContext context) {
    final srh = context.findAncestorStateOfType<SelfRemovalHostState>();
    if (srh == null) {
      throw Exception(
        'DragActionRingController: We require a SelfRemovalHostState as an ancestor of the context given to onPanDown, so that the DragActionRing we create can live in.',
      );
    }
    return srh;
  }

  /// builds the always-rendered ring for [persistent] controllers; place it in
  /// the same Stack as the rest of the controls, centered on [visualCenter]. The
  /// host keeps one live ring plus any rings that are retiring after a commit.
  Widget buildPersistentRing({required Offset visualCenter, Key? key}) {
    return _PersistentDragRingHost(
      key: key,
      controller: this,
      visualCenter: visualCenter,
    );
  }

  /// builds one ring for the [_PersistentDragRingHost]: a live one (which calls
  /// [onRetire] when its selection lands) or a retiring one (which thins itself
  /// out, then calls [onRetireComplete]).
  Widget buildPersistentRingInstance({
    required Key key,
    required Offset visualCenter,
    required bool retiring,
    VoidCallback? onRetire,
    VoidCallback? onRetireComplete,
  }) {
    return DragActionRing(
      key: key,
      persistent: true,
      retiring: retiring,
      onRetire: onRetire,
      onRetireComplete: onRetireComplete,
      position: visualCenter,
      visualPosition: visualCenter,
      suppressionBus: suppressingNotifier,
      dragEvents: _dragEvents,
      shuntRight: shuntRight,
      radialActivatorIcons: radialActivatorIcons,
      radialActivatorLabels: radialActivatorLabels,
      radialActivatorPositions: radialActivatorPositions,
      arcModeNotBlobMode: arcModeNotBlobMode,
      useSpringExpansion: useSpringExpansion,
    );
  }

  void onPanDown(
    BuildContext context,
    Offset touchOrigin,
    Offset visualCenter,
  ) {
    dragActionRingDisabled = false;
    _startDrag = touchOrigin;

    // setting -1 opens the ring (the persistent one is already mounted).
    _dragEvents.value = -1;
    if (persistent) return;

    // it's a void listenable, so we can't just set the value (it'll be equivalent to the previous value and wont notify listeners)
    // ignore: invalid_use_of_protected_member
    final numeralDragActionRing = DragActionRing(
      key: UniqueKey(),
      position: touchOrigin,
      visualPosition: visualCenter,
      suppressionBus: suppressingNotifier,
      dragEvents: _dragEvents,
      shuntRight: shuntRight,
      radialActivatorIcons: radialActivatorIcons,
      radialActivatorLabels: radialActivatorLabels,
      radialActivatorPositions: radialActivatorPositions,
      arcModeNotBlobMode: arcModeNotBlobMode,
      useSpringExpansion: useSpringExpansion,
    );
    getSelfRemovalHostState(context).add(numeralDragActionRing);
  }

  void onPanUpdate(BuildContext context, Offset p) {
    Offset dp = p - _startDrag;
    if (!dragActionRingDisabled) {
      if (dp.distance >
          Thumbspan.of(context) * dragActionActivationThresholdThumbs) {
        bool isRightHanded = Mobj.getAlreadyLoaded(
          isRightHandedID,
          BoolType(),
        ).peek()!;
        final rectifiedActivatorPositions = isRightHanded
            ? radialActivatorPositions
            : radialActivatorPositions.map(flipAngleHorizontally).toList();
        _dragEvents.value = radialDragResult(
          rectifiedActivatorPositions,
          offsetAngle(dp),
          hitSpan: pi,
        );
      } else {
        _dragEvents.value = -1;
      }
    }
  }

  void onPanEnd(BuildContext context) {
    if (_dragEvents.peek() != -1 && _dragEvents.peek() != null) {
      radialActivatorFunctions[_dragEvents.peek()!]();
    }
    _dragEvents.value = null;
    suppressingNotifier?.removeListener(disable);
  }
}

/// hosts a persistent drag ring: one live ring (rebuilt each frame so it tracks [visualCenter]) plus any rings that committed and are now thinning themselves away. On a commit the live ring keeps its element/state (matched by key) and slides into the retiring list, while a fresh live ring is stood up in its place.
class const _PersistentDragRingHost({
  super.key,
  required final DragActionRingController controller,
  required final Offset visualCenter,
}) extends StatefulWidget {
  @override
  State<_PersistentDragRingHost> createState() =>
      _PersistentDragRingHostState();
}

class _PersistentDragRingHostState extends State<_PersistentDragRingHost> {
  Key _liveKey = UniqueKey();

  /// rings that have committed and are playing down. Their center is frozen at commit time; the live ring keeps tracking [_PersistentDragRingHost.visualCenter].
  final List<({Key key, Offset center})> _retiring = [];

  void _retireLive() {
    setState(() {
      _retiring.add((key: _liveKey, center: widget.visualCenter));
      _liveKey = UniqueKey();
    });
  }

  void _onRetireComplete(Key key) {
    if (!mounted) return;
    setState(() => _retiring.removeWhere((r) => r.key == key));
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final r in _retiring)
          widget.controller.buildPersistentRingInstance(
            key: r.key,
            visualCenter: r.center,
            retiring: true,
            onRetireComplete: () => _onRetireComplete(r.key),
          ),
        widget.controller.buildPersistentRingInstance(
          key: _liveKey,
          visualCenter: widget.visualCenter,
          retiring: false,
          onRetire: _retireLive,
        ),
      ],
    );
  }
}

class const NumeralButton({
  super.key,
  required final List<int> digits,
  final GlobalKey<TimersButtonState>? timerButtonKey,
  required final ChangeNotifier otherDragActionRingStarted,
}) extends StatefulWidget {
  @override
  State<NumeralButton> createState() => _NumeralButtonState();
}

class _NumeralButtonState extends State<NumeralButton> {
  late final DragActionRingController dragActionRingController;

  @override
  void initState() {
    super.initState();
    dragActionRingController = DragActionRingController(
      suppressingNotifier: widget.otherDragActionRingStarted,
      arcModeNotBlobMode: false,
      radialActivatorFunctions: List.generate(
        numericRadialActivatorFunctions.length,
        (i) => () {
          final tss = context.findAncestorStateOfType<TimerScreenState>();
          if (tss == null) {
            return;
          }
          numericRadialActivatorFunctions[i](tss);
          // cause the affected timer to bounce
          final isRightHanded = tss.isRightHandedMobj.peek()!;
          final rectifiedActivatorPositions = isRightHanded
              ? numericRadialActivatorPositions
              : numericRadialActivatorPositions
                    .map(flipAngleHorizontally)
                    .toList();
          final lti = tss.timerListMobj.peek()!.lastOrNull;
          if (lti != null) {
            final ts =
                (tss.timerWidgetCache[lti]?.key as GlobalKey<TimerState>?)
                    ?.currentState;
            ts?._slideActivateBounceAnimation.forward(from: 0);
            ts?._slideBounceDirection = Offset.fromDirection(
              rectifiedActivatorPositions[i],
              1,
            );
          }
        },
      ),
      radialActivatorPositions: numericRadialActivatorPositions,
      radialActivatorIcons: [
        PaintedPlayIcon(size: 16),
        Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            PaintedPlayIcon(size: 14),
            // SizedBox(height: 3),
            Text(
              '+00',
              style: TextStyle(
                fontSize: 22,
                height: 0.5,
                leadingDistribution: TextLeadingDistribution.even,
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  void dispose() {
    dragActionRingController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TimersButton(
      key: widget.timerButtonKey,
      label: widget.digits.join(),
      onPanDown: (Offset p) {
        final tss = context.findAncestorStateOfType<TimerScreenState>()!;
        tss.numeralPressed(widget.digits);
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        widget.otherDragActionRingStarted.notifyListeners();
        widget.otherDragActionRingStarted.addListener(
          dragActionRingController.disable,
        );
        dragActionRingController.onPanDown(
          context,
          p,
          boxRect(widget.timerButtonKey! as GlobalKey)!.center,
        );
      },
      onPanUpdate: (Offset p) {
        dragActionRingController.onPanUpdate(context, p);
      },
      onPanEnd: () {
        dragActionRingController.onPanEnd(context);
      },
    );
  }
}

const controlPadTextStyle = TextStyle(
  fontSize: 40,
  fontWeight: FontWeight.bold,
  fontFamily: 'Dongle',
);

final TextStyle controlPadNumeralTextStyle = controlPadTextStyle.copyWith(
  height: 1.32,
  leadingDistribution: TextLeadingDistribution.even,
);

class const TimersButton({
  super.key,

  /// either a String or a Widget
  required final Object label,
  final VoidCallback? onTap,
  final bool solidColor = false,
  final Function(Offset globalPosition)? onPanDown,
  final Function(Offset globalPosition)? onPanUpdate,
  final Function()? onPanEnd,
  final Animation<double>? dialBloomAnimation,
}) extends SignalStatefulWidget {
  @override
  State<TimersButton> createState() => TimersButtonState();
}

class TimersButtonState extends State<TimersButton> {
  @override
  Widget build(BuildContext context) {
    ThemeData theme = Theme.of(context);
    final buttonSpan = 0.7 * Thumbspan.of(context);
    final systemFont =
        Mobj.getAlreadyLoaded(systemTimerFontID, BoolType()).value ?? false;
    final numeralStyle = controlPadNumeralTextStyle.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontFamily: systemFont
          ? theme.textTheme.bodyMedium!.fontFamily
          : 'Dongle',
      fontSize: systemFont ? 22 : 40,
    );

    return nesting(
      [
        // we make sure to pass null if they're null because having a non-null value massively lowers the slopping radius
        (child) => GestureDetector(
          onPanDown: (details) {
            final tss = context.findAncestorStateOfType<TimerScreenState>();
            tss?.currentlyPressingKey.value += 1;
            widget.onPanDown?.call(details.globalPosition);
          },
          onPanUpdate: widget.onPanUpdate != null
              ? (details) => widget.onPanUpdate?.call(details.globalPosition)
              : null,
          onPanCancel: () {
            final tss = context.findAncestorStateOfType<TimerScreenState>();
            tss?.currentlyPressingKey.value -= 1;
            widget.onPanEnd?.call();
          },
          onPanEnd: (details) {
            final tss = context.findAncestorStateOfType<TimerScreenState>();
            tss?.currentlyPressingKey.value -= 1;
            widget.onPanEnd?.call();
          },
          child: child,
        ),
        // todo: this is wrong, we shouldn't be setting the size here, unfortunately there's a layout overflow behavior with rows that I don't understand
        (child) => Container(
          constraints: BoxConstraints(
            maxWidth: buttonSpan,
            maxHeight: buttonSpan,
          ),
          child: child,
        ),
      ],
      Builder(
        builder: (context) {
          final backingColor = widget.solidColor
              ? theme.colorScheme.surfaceContainerLowest
              : Colors.white.withAlpha(0);
          final backing = Container(
            decoration: BoxDecoration(
              color: backingColor,
              border: Border.all(
                width: standardLineWidth,
                color: Colors.transparent,
              ),
              // borderRadius: BorderRadius.circular(9)
            ),
          );
          final Widget labelWidget;
          if (widget.label is String) {
            labelWidget = Center(
              // FittedBox.scaleDown keeps the numeral at its natural size until
              // the button shrinks below it, then scales the glyph down to fit.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: systemFont
                    ? Text(widget.label as String, style: numeralStyle)
                    : BandCenteredText(
                        widget.label as String,
                        band: InkBand.digits,
                        style: numeralStyle,
                      ),
              ),
            );
          } else {
            labelWidget = widget.label as Widget;
          }
          return Center(
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [backing, labelWidget],
            ),
          );
        },
      ),
    );
  }
}

class const NumpadTypeIndicator({
  super.key,
  required final bool isAscending,
  final Color? color,
  final double width = 100.0,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cellSpan = width / 3;
    final fontSize = 14.0;
    final fontScale = cellSpan / 10;
    final color = this.color ?? theme.colorScheme.onSurface;
    return SizedBox(
      width: width,
      height: width,
      child: Stack(
        clipBehavior: Clip.none,
        children: List.generate(9, (index) {
          final widg = Text(
            (index + 1).toString(),
            style: TextStyle(
              fontSize: fontSize,
              color: color,
              fontWeight: index == 0 ? FontWeight.w900 : FontWeight.w400,
              fontFamily: 'Dongle',
            ),
          );
          // : Icon(Icons.circle, size: 3.0, color: theme.colorScheme.primary);
          final x = index % 3;
          int y = index ~/ 3;
          int py = isAscending ? 2 - y : y;
          return AnimatedPositioned(
            key: ValueKey((x, y)),
            duration: Duration(milliseconds: 300),
            curve: Curves.easeInOut,
            left: cellSpan / 2 + x * cellSpan,
            top: cellSpan / 2 + py * cellSpan,
            child: FractionalTranslation(
              translation: (-0.5).offset,
              child: Transform.scale(scale: fontScale, child: widg),
            ),
          );
        }),
      ),
    );
  }
}

double halfScreenHeight(BuildContext context) {
  final mq = MediaQuery.of(context);
  final screenHeight = mq.size.height;
  return screenHeight / 2 - mq.viewPadding.top;
}

const headingTitleBottomPadding = 6.0;

TextStyle headingTextStyle(ThemeData theme, {bool fade = false}) => TextStyle(
  color: fade
      // ? MakoThemeData.fromTheme(theme).reducedProminenceColor
      ? theme.colorScheme.onSurface
      // lerpColor(
      //     theme.colorScheme.onSurfaceVariant,
      //     theme.colorScheme.surface,
      //     0.3,
      //   )
      // : theme.colorScheme.onSurfaceVariant,
      : theme.colorScheme.onSurfaceVariant,
  // fontWeight: FontWeight.w800,
  // fontSize: 24,
);

/// [sectionRadius] for a section that isn't rounded the standard amount, so the
/// title stays lined up with whichever card it heads.
Widget headingBand({
  required ThemeData theme,
  Widget? label,
  required double height,
  required Color background,
  bool fade = false,
  double? sectionRadius,
  EdgeInsets? padding,
}) => SignalBuilder(
  builder: (context) {
    // A title sitting within the horizontal span of the section's corner reads
    // as misaligned against the straight edge below it, so it clears the curve.
    // Inside a SignalBuilder because the screen's radius, which the curve is
    // sized from, arrives after launch. — Opus 5
    final r =
        sectionRadius ??
        RoundedSectionSliver.radiusFor(
          context,
          const EdgeInsets.symmetric(
            horizontal: RoundedSectionSliver.defaultMargin,
          ),
        );
    return Container(
      width: double.infinity,
      height: height,
      color: background,
      alignment: Alignment.bottomLeft,
      padding:
          padding ??
          EdgeInsets.only(
            left:
                RoundedSectionSliver.defaultMargin +
                max(MenuTile.defaultPaddingTotal, r),
            bottom: headingTitleBottomPadding,
          ),
      child: label != null
          ? DefaultTextStyle(
              style: headingTextStyle(theme, fade: fade),
              child: label,
            )
          : null,
    );
  },
);

/// Height of the [BottomGutter] band, above the bottom safe-area inset.
const bottomGutterHeight = 72.0;

/// Bottom-of-scroll spacer: dead space below the last item in a scroll view, so
/// the content the thumb is reaching for never sits in the awkward strip right
/// at the bottom of the screen (where the system gesture/nav bar also lives).
/// Sits above the bottom safe-area inset, which it also reserves room for. Pass
/// [background] to tint the band so it reads as part of the page's frame rather
/// than as more content.
class const BottomGutter({super.key, final Color? background})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: double.infinity,
        height: bottomGutterHeight,
        color: background,
      ),
      SizedBox(height: MediaQuery.of(context).padding.bottom),
    ],
  );
}

/// Translucent gradient for contrast
class const StatusBarBackdrop({super.key, required final Color background})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    double topInset = MediaQuery.of(context).viewPadding.top;
    if (topInset <= 0) return const SizedBox.shrink();
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: topInset + 34,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [background, background.withValues(alpha: 0.0)],
            ),
          ),
        ),
      ),
    );
  }
}

/// Mirror of [StatusBarBackdrop] for the bottom edge: content scrolls under the
/// transparent system nav bar (contrast enforcement is off), so this fades the
/// page [background] up from the bottom to keep the gesture pill / nav icons
/// legible. Renders nothing when there's no bottom inset.
class const NavBarBackdrop({super.key, required final Color background})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    double bottomInset = MediaQuery.of(context).viewPadding.bottom;
    if (bottomInset <= 0) return const SizedBox.shrink();
    return Positioned(
      // effectively both lowers and fades for a narrower than average action bar, since that tends to be the gesture drag handle, which needs less contrast due to being visually simpler
      bottom: min(bottomInset - 40, 0),
      left: 0,
      right: 0,
      height: bottomInset + 34,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [background, background.withValues(alpha: 0.0)],
            ),
          ),
        ),
      ),
    );
  }
}

/// Heading-band label with a [Hero]'d icon to the left of the [title] text,
/// matching the info tiles in Settings. [heroTag] pairs with the originating
/// list tile so the icon flies between them.
Widget headingBandLabel({
  required ThemeData theme,
  required IconData icon,
  required String heroTag,
  required String title,
  double iconSize = 32,
  CreateRectTween? createRectTween,
}) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    SizedBox(
      width: iconSize,
      height: iconSize,
      child: Hero(
        tag: heroTag,
        createRectTween: createRectTween,
        child: ScalingAspectRatio(
          child: Icon(icon, color: theme.colorScheme.onSurface),
        ),
      ),
    ),
    const SizedBox(width: 9),
    Text(title),
  ],
);

Widget markdownBody(
  ThemeData theme,
  String md, {
  MarkdownImageBuilder? imageBuilder,
}) {
  final linkStyle = TextStyle(
    color: theme.colorScheme.primary,
    decoration: TextDecoration.underline,
  );
  // Not `selectable: true`: that gives every block its own SelectableText, and
  // so its own EditableText and RenderEditable, which costs about five times as
  // much to build as the rest of the page put together (measured on how_made.md
  // — parsing the markdown itself is a rounding error next to it). The
  // SelectionArea in [markdownPageSliver] provides selection instead, and does
  // it better: selection runs across the whole document rather than stopping at
  // each block.
  return MarkdownBody(
    data: md,
    imageBuilder: imageBuilder,
    builders: {
      'a': LinkElementBuilder(
        baseStyle: theme.textTheme.bodyMedium ?? const TextStyle(),
        linkStyle: linkStyle,
      ),
    },
    styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
      h1: theme.textTheme.titleLarge,
      h1Padding: const EdgeInsets.only(top: 6.0, bottom: 4.0),
      h2: theme.textTheme.titleMedium,
      h2Padding: const EdgeInsets.only(top: 6.0, bottom: 4.0),
      p: theme.textTheme.bodyMedium,
      pPadding: const EdgeInsets.only(bottom: 12.0),
      a: linkStyle,
    ),
  );
}

Widget markdownPageSliver(
  ThemeData theme,
  String? md, {
  MarkdownImageBuilder? imageBuilder,
  bool selectable = true,
}) => SliverPadding(
  padding: const EdgeInsets.fromLTRB(24.0, 24.0, 24.0, 24.0),
  sliver: SliverToBoxAdapter(
    child: md == null
        ? const SizedBox.shrink()
        : TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.0, end: 1.0),
            duration: const Duration(milliseconds: 200),
            builder: (context, value, child) =>
                Opacity(opacity: value, child: child),
            child: selectable
                ? SelectionArea(
                    child: markdownBody(theme, md, imageBuilder: imageBuilder),
                  )
                : markdownBody(theme, md, imageBuilder: imageBuilder),
          ),
  ),
);

/// Resolves the `qr_code` image reference in about.md to the QR svg, tinted
/// to match body text so it works across themes.
Widget aboutImageBuilder(ThemeData theme, Uri uri, String? title, String? alt) {
  if (uri.toString() == 'qr_code') {
    return SvgPicture.asset(
      'assets/qr_code.svg',
      width: 160.0,
      colorFilter: ColorFilter.mode(
        theme.textTheme.bodyMedium?.color ?? theme.colorScheme.onSurface,
        BlendMode.srcIn,
      ),
    );
  }
  return const SizedBox.shrink();
}

/// Standard chrome for a scrollable info/content page: a scrolling [headingBand]
/// title (instead of a flickery SliverAppBar), a [BottomGutter], and a
/// [StatusBarBackdrop]. The page's own content [slivers] sit between the title band
/// and the bottom gutter. Back navigation is the system's (and Escape, via
/// [EscapeToPop]).
class const InfoScaffold({
  super.key,

  /// Heading-band label — usually [headingBandLabel] or a plain [Text].
  required final Widget title,
  required final List<Widget> slivers,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Page / heading band / gutter use the section-header colour (so short
    // pages never reveal a mismatched colour below the gutter); the content
    // sits on the contrasting content colour so it stands out against them.
    final mako = OurThemeData.fromTheme(theme);
    final backgroundColorA = mako.menuSurfaceFore;
    final backgroundColorB = mako.menuSurfaceBack;
    return EscapeToPop(
      child: Scaffold(
        backgroundColor: backgroundColorB,
        body: Stack(
          children: [
            CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: headingBand(
                    theme: theme,
                    label: title,
                    padding: const EdgeInsets.only(
                      left: 24,
                      right: 24,
                      bottom: 24,
                    ),
                    height:
                        halfScreenHeight(context) +
                        MediaQuery.of(context).viewPadding.top,
                    background: backgroundColorB,
                  ),
                ),
                DecoratedSliver(
                  decoration: BoxDecoration(color: backgroundColorA),
                  sliver: SliverMainAxisGroup(slivers: slivers),
                ),
                SliverToBoxAdapter(
                  child: BottomGutter(background: backgroundColorB),
                ),
              ],
            ),
            NavBarBackdrop(background: backgroundColorB),
            StatusBarBackdrop(background: backgroundColorB),
          ],
        ),
      ),
    );
  }
}

class const SettingsScreen({super.key}) extends StatefulWidget {
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late ScrollController _scrollController;
  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController(initialScrollOffset: 0);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mako = OurThemeData.fromTheme(theme);
    final contentBackground = mako.menuSurfaceFore;
    final headingBackground = mako.menuSurfaceBack;
    // final listItemPadding = const EdgeInsets.symmetric(
    //   horizontal: 16.0,
    //   vertical: 8.0,
    // );
    final EdgeInsetsGeometry? listItemPadding = null;

    const sectionHeadingHeight = 38.0;

    // Shared text styles so every settings tile is consistent: titles ("tops")
    // are onSurface/bodyLarge, subtitles are onSurfaceVariant/bodyMedium.
    final settingTitleStyle = theme.textTheme.bodyLarge!.copyWith(
      color: theme.colorScheme.onSurface,
    );
    final settingSubtitleStyle = theme.textTheme.bodyMedium!.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Text settingTitle(String text) => Text(text, style: settingTitleStyle);
    Text settingSubtitle(String text) =>
        Text(text, style: settingSubtitleStyle);

    Widget setupTile = MenuTile(
      title: settingTitle('Setup'),
      subtitle: settingSubtitle('Revisit the onboarding flow'),
      onTap: () {
        Navigator.push(
          context,
          OurPageRoute(builder: (context) => OnboardScreen()),
        );
      },
    );

    // (bound to EscapeToPop at the end of the build; it's a separate local only
    // to keep this long build method from gaining another level of indent)
    final scaffold = Scaffold(
      // Page background is the section-header colour (so short content / the
      // area below the bottom gutter never reveals a mismatched colour); the
      // rounded section cards carry the contrasting content colour instead.
      backgroundColor: headingBackground,
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          CustomScrollView(
            controller: _scrollController,
            slivers: [
              // Title band. Scrolls away with the content (it is not pinned)
              // and shares its structure with the section headings below.
              SliverToBoxAdapter(
                child: headingBand(
                  theme: theme,
                  label: Text('Settings'),
                  height:
                      halfScreenHeight(context) +
                      MediaQuery.of(context).viewPadding.top,
                  background: headingBackground,
                  fade: true,
                ),
              ),
              RoundedSectionSliver(
                color: contentBackground,
                padding: EdgeInsets.zero,
                child: EvenPadColumn(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Builder(
                      builder: (context) {
                        final padLandscapeMobj = Mobj.getAlreadyLoaded(
                          padLandscapeID,
                          BoolType(),
                        );
                        final padLandscapeNonNull = computed(
                          () => padLandscapeMobj.value ?? false,
                          options: ComputedOptions<bool>(autoDispose: true),
                        );
                        return MenuTile(
                          title: settingTitle('Numpad orientation'),
                          subtitle: SignalBuilder(
                            builder: (context) => settingSubtitle(
                              padLandscapeNonNull.value
                                  ? 'landscape'
                                  : 'portrait',
                            ),
                          ),
                          trailing: PadStateIcon(signal: padLandscapeNonNull),
                          onTap: () {
                            padLandscapeMobj.value = !padLandscapeMobj.value!;
                          },
                          contentPadding: listItemPadding,
                        );
                      },
                    ),
                    // Alarm sound setting
                    Builder(
                      builder: (context) {
                        final GlobalKey iconKey = GlobalKey();
                        final hereIconKey = GlobalKey();
                        return MenuTile(
                          title: settingTitle('Alarm sound'),
                          subtitle: SignalBuilder(
                            builder: (context) {
                              return settingSubtitle(
                                Mobj.getAlreadyLoaded(
                                  selectedAudioID,
                                  AudioInfoType(),
                                ).value!.name,
                              );
                            },
                          ),
                          trailing: SizedBox(
                            width: 26,
                            height: 26,
                            child: Hero(
                              tag: 'alarm-sound-icon',
                              child: ScalingAspectRatio(
                                child: Icon(
                                  Icons.music_note,
                                  key: hereIconKey,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ),
                          onTap: () {
                            Navigator.push(
                              context,
                              OurPageRoute(
                                builder: (context) =>
                                    AlarmSoundPickerScreen(iconKey: iconKey),
                              ),
                            );
                          },
                          contentPadding: listItemPadding,
                        );
                      },
                    ),
                    // Persistent alarm mode setting
                    SignalBuilder(
                      builder: (context) {
                        final persistentAlarmModeMobj = Mobj.getAlreadyLoaded(
                          persistentAlarmModeID,
                          BoolType(),
                        );
                        final persistentAlarmMode =
                            persistentAlarmModeMobj.value ?? false;
                        return RoundedCheckboxListTile(
                          title: settingTitle('Persistent alarm'),
                          subtitle: settingSubtitle(
                            persistentAlarmMode
                                ? 'On: Alarm loops until you open the app'
                                : 'Off: Alarm plays once',
                          ),
                          value: persistentAlarmMode,
                          onChanged: (value) {
                            persistentAlarmModeMobj.value = value;
                          },
                          contentPadding: listItemPadding,
                        );
                      },
                    ),
                    SignalBuilder(
                      builder: (context) {
                        final buttonScaleDialOnOn = Mobj.getAlreadyLoaded(
                          buttonScaleDialOnID,
                          BoolType(),
                        );
                        return MenuTile(
                          title: settingTitle('Button size'),
                          subtitle: settingSubtitle(
                            'Introduce a dial by which you can adjust UI scale',
                          ),
                          onTap: () {
                            buttonScaleDialOnOn.value =
                                !buttonScaleDialOnOn.value!;
                            if (buttonScaleDialOnOn.value!) {
                              Navigator.of(context).pop();
                            }
                          },
                        );
                      },
                    ),
                    // Autodelete mode setting
                    SignalBuilder(
                      builder: (context) {
                        final autodeleteModeMobj = Mobj.getAlreadyLoaded(
                          autodeleteModeID,
                          IntType(),
                        );
                        // read .value (not .peek) so this Watch rebuilds on change
                        final mode = autoDeleteMode(autodeleteModeMobj.value);
                        final (fill, subtitle) = switch (mode) {
                          AutodeleteMode.bin => (
                            CheckboxFill.bottomHalf,
                            'On: Send timers to Trash when appropriate',
                          ),
                          AutodeleteMode.retain60 => (
                            CheckboxFill.topHalf,
                            'Retain ${TimerScreenState.autoCleanRetentionCap} timers',
                          ),
                          AutodeleteMode.off => (
                            CheckboxFill.none,
                            'Off: Never auto-delete completed timers',
                          ),
                        };
                        void cycle() {
                          final next =
                              AutodeleteMode.values[(mode.index + 1) %
                                  AutodeleteMode.values.length];
                          autodeleteModeMobj.value = next.index;
                        }

                        return MenuTile(
                          title: settingTitle('Auto-Clean'),
                          subtitle: settingSubtitle(subtitle),
                          trailing: ManyStateCheckbox(
                            fill: fill,
                            onTap: cycle,
                            size: 24,
                          ),
                          onTap: cycle,
                          contentPadding: listItemPadding,
                        );
                      },
                    ),
                    // Right-handed mode setting
                    SignalBuilder(
                      builder: (context) {
                        final isRightHandedMobj = Mobj.getAlreadyLoaded(
                          isRightHandedID,
                          BoolType(),
                        );
                        final isRightHanded = isRightHandedMobj.value ?? true;
                        return MenuTile(
                          title: settingTitle(
                            '${isRightHanded ? 'Right' : 'Left'}-handed mode',
                          ),
                          subtitle: settingSubtitle(
                            'optimize for ${isRightHanded ? 'right' : 'left'}-handed use',
                          ),

                          // splashColor: Colors.black,

                          // aaargh I can't fix the awful white-grey aspect of the highlight and the splash
                          // focusColor: Colors.red,
                          // selectedColor: Colors.red,
                          // // tileColor: Colors.red,
                          // selectedTileColor: Colors.red,
                          // textColor: Colors.red,
                          // hoverColor: Colors.red,
                          // splashColor: Colors.black,
                          trailing: TweenAnimationBuilder<double>(
                            tween: Tween(
                              begin: isRightHanded ? -1.0 : 1.0,
                              end: isRightHanded ? -1.0 : 1.0,
                            ),
                            duration: Duration(milliseconds: 300),
                            curve: Curves.easeInOut,
                            builder: (context, scaleX, child) {
                              return Transform.scale(
                                scaleX: scaleX,
                                child: child,
                              );
                            },
                            child: Transform.rotate(
                              angle: 45 * pi / 180, // 45 degrees clockwise
                              child: Icon(
                                Icons.back_hand_rounded,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ),
                          onTap: () {
                            isRightHandedMobj.value = !isRightHanded;
                          },
                          contentPadding: listItemPadding,
                        );
                      },
                    ),
                    SignalBuilder(
                      builder: (context) {
                        final padVerticallyAscendingMobj =
                            Mobj.getAlreadyLoaded(
                              padVerticallyAscendingID,
                              BoolType(),
                            );
                        final padVerticallyAscending =
                            padVerticallyAscendingMobj.value ?? false;
                        return MenuTile(
                          title: settingTitle('Numpad type'),
                          subtitle: settingSubtitle(
                            padVerticallyAscending
                                ? 'calculator/keyboard style'
                                : 'phone style',
                          ),
                          trailing: NumpadTypeIndicator(
                            isAscending: padVerticallyAscending,
                            color: theme.colorScheme.onSurface,
                            width: 36,
                          ),
                          onTap: () {
                            padVerticallyAscendingMobj.value =
                                !padVerticallyAscending;
                          },
                          contentPadding: listItemPadding,
                        );
                      },
                    ),
                  ],
                ),
              ),
              SliverToBoxAdapter(
                child: headingBand(
                  theme: theme,
                  label: Text('Visuals'),
                  height: sectionHeadingHeight,
                  background: headingBackground,
                  fade: true,
                ),
              ),
              RoundedSectionSliver(
                color: contentBackground,
                padding: EdgeInsets.zero,
                child: EvenPadColumn(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SignalBuilder(
                      builder: (context) {
                        final systemTimerFont = Mobj.getAlreadyLoaded(
                          systemTimerFontID,
                          BoolType(),
                        );
                        return RoundedCheckboxListTile(
                          title: settingTitle('Bouncy font'),
                          value: !(systemTimerFont.value ?? false),
                          onChanged: (value) {
                            systemTimerFont.value = !(value ?? false);
                          },
                          contentPadding: listItemPadding,
                        );
                      },
                    ),
                    SignalBuilder(
                      builder: (context) {
                        final liquidGlassOnMobj = Mobj.getAlreadyLoaded(
                          liquidGlassOnID,
                          BoolType(),
                        );
                        final liquidGlassOn =
                            liquidGlassOnMobj.value ??
                            (defaultTargetPlatform == TargetPlatform.iOS);
                        // Glass is the norm on iOS, so there the setting is the
                        // departure from it rather than the thing itself.
                        // — Opus 5
                        final asFlat =
                            defaultTargetPlatform == TargetPlatform.iOS;
                        return RoundedCheckboxListTile(
                          title: settingTitle(
                            asFlat ? 'Material Flat' : 'Liquid glass',
                          ),
                          // subtitle: settingSubtitle(
                          //   asFlat
                          //       ? 'use bold, flat, high contrast styling instead of liquid glass'
                          //       : liquidGlassOn
                          //       ? 'On: Liquid glass'
                          //       : 'Off: Flat style',
                          // ),
                          value: asFlat ? !liquidGlassOn : liquidGlassOn,
                          onChanged: (value) {
                            liquidGlassOnMobj.value = asFlat && value != null
                                ? !value
                                : value;
                          },
                          contentPadding: listItemPadding,
                        );
                      },
                    ),
                    SignalBuilder(
                      builder: (context) {
                        final bouncyAnimationsMobj = Mobj.getAlreadyLoaded(
                          bouncyAnimationsID,
                          BoolType(),
                        );
                        final on = bouncyAnimationsMobj.value ?? false;
                        return RoundedCheckboxListTile(
                          title: settingTitle('Bouncy animations'),
                          value: on,
                          onChanged: (value) {
                            bouncyAnimationsMobj.value = value;
                          },
                          contentPadding: listItemPadding,
                        );
                      },
                    ),
                    SignalBuilder(
                      builder: (context) {
                        final liquidBirthAnimationMobj = Mobj.getAlreadyLoaded(
                          liquidBirthAnimationID,
                          BoolType(),
                        );
                        return RoundedCheckboxListTile(
                          title: settingTitle('Liquid Birth'),
                          // subtitle: settingSubtitle(
                          //   'new timers emerge from the numeral pad (goofy, excessive)',
                          // ),
                          value: liquidBirthAnimationMobj.value ?? false,
                          onChanged: (value) {
                            liquidBirthAnimationMobj.value = value;
                          },
                          contentPadding: listItemPadding,
                        );
                      },
                    ),
                    // continuousCornersDefault is already true on ios, and
                    // circular corners there would just look wrong, so the
                    // choice is only offered where it's a real one. — Opus 5
                    if (!Platform.isIOS)
                      SignalBuilder(
                        builder: (context) {
                          final continuousCornersMobj = Mobj.getAlreadyLoaded(
                            continuousCornersID,
                            BoolType(),
                          );
                          final on =
                              continuousCornersMobj.value ??
                              continuousCornersDefault;
                          return RoundedCheckboxListTile(
                            title: settingTitle('Corner rounding'),
                            subtitle: settingSubtitle(
                              on
                                  ? 'Continuous: corners ease in (as on iOS)'
                                  : 'Circular: corners are circular arcs',
                            ),
                            value: on,
                            onChanged: (value) {
                              continuousCornersMobj.value = value;
                            },
                            contentPadding: listItemPadding,
                          );
                        },
                      ),
                    // only Android hands out a wallpaper palette, so this is
                    // the only place the setting means anything.
                    if (Platform.isAndroid)
                      SignalBuilder(
                        builder: (context) {
                          final materialYouMobj = Mobj.getAlreadyLoaded(
                            materialYouID,
                            BoolType(),
                          );
                          final on = materialYouMobj.value ?? false;
                          return MenuTile(
                            title: settingTitle('Material You'),
                            subtitle: settingSubtitle(
                              on
                                  ? "On: colors follow your wallpaper"
                                  : "Off: a neutral canvas",
                            ),
                            // the wallpaper's own colors, not the app's current
                            // ones, so the disc shows what's on offer even
                            // while the setting is off (the SignalBuilder picks
                            // up the palette arriving).
                            trailing: MaterialYouIcon(
                              on: on,
                              scheme: materialYouScheme(context),
                            ),
                            onTap: () {
                              materialYouMobj.value = !on;
                            },
                            contentPadding: listItemPadding,
                          );
                        },
                      ),
                  ],
                ),
              ),
              SliverToBoxAdapter(
                child: headingBand(
                  theme: theme,
                  label: Text('Info'),
                  height: sectionHeadingHeight,
                  background: headingBackground,
                  fade: true,
                ),
              ),
              RoundedSectionSliver(
                color: contentBackground,
                padding: EdgeInsets.zero,
                child: EvenPadColumn(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Builder(
                      builder: (context) {
                        // Need a Builder to get the correct context for finding the icon's position
                        final GlobalKey iconKey = GlobalKey();
                        final hereIconKey = GlobalKey();
                        return MenuTile(
                          title: settingTitle('This app'),
                          trailing: SizedBox(
                            width: 26,
                            height: 26,
                            child: Hero(
                              tag: 'about-icon',
                              child: ScalingAspectRatio(
                                child: Icon(
                                  Icons.info_outline,
                                  key: hereIconKey,
                                  size: 10,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ),
                          onTap: () {
                            Navigator.push(
                              context,
                              OurPageRoute(
                                builder: (context) =>
                                    AboutScreen(iconKey: iconKey),
                              ),
                            );
                          },
                          contentPadding: listItemPadding,
                        );
                      },
                    ),
                    Builder(
                      builder: (context) {
                        final GlobalKey iconKey = GlobalKey();
                        final hereIconKey = GlobalKey();
                        return MenuTile(
                          title: settingTitle('Thank the author'),
                          trailing: SizedBox(
                            width: 26,
                            height: 26,
                            child: Hero(
                              tag: 'thank-author-icon',
                              child: ScalingAspectRatio(
                                child: Icon(
                                  Icons.heart_broken,
                                  key: hereIconKey,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ),
                          onTap: () {
                            Navigator.push(
                              context,
                              OurPageRoute(
                                builder: (context) =>
                                    ThankAuthorScreen(iconKey: iconKey),
                              ),
                            );
                          },
                          contentPadding: listItemPadding,
                        );
                      },
                    ),
                  ],
                ),
              ),
              SliverToBoxAdapter(
                child: headingBand(
                  theme: theme,
                  label: Text('Extra'),
                  height: sectionHeadingHeight,
                  background: headingBackground,
                  fade: true,
                ),
              ),
              RoundedSectionSliver(
                color: contentBackground,
                padding: EdgeInsets.zero,
                child: EvenPadColumn(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Builder(
                      builder: (context) {
                        final GlobalKey iconKey = GlobalKey();
                        return MenuTile(
                          title: settingTitle('Crank game'),
                          subtitle: settingSubtitle(
                            "This is a game that came to me in a dream while I was making this timer app. I kind of hate it. It's about time, though, it's about the virtues of clocks.",
                          ),
                          trailing: SizedBox(
                            width: 26,
                            height: 26,
                            child: Hero(
                              tag: 'crank-game-icon',
                              child: ScalingAspectRatio(
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Icon(
                                      Icons.rotate_right_rounded,
                                      color: theme.colorScheme.onSurface,
                                      size: 24,
                                    ),
                                    Positioned(
                                      right: 0,
                                      bottom: 0,
                                      child: Icon(
                                        Icons.sports_esports,
                                        color: theme.colorScheme.onSurface,
                                        size: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          onTap: () {
                            Navigator.push(
                              context,
                              OurPageRoute(
                                builder: (context) =>
                                    CrankGameScreen(iconKey: iconKey),
                              ),
                            );
                          },
                          contentPadding: listItemPadding,
                        );
                      },
                    ),
                    Builder(
                      builder: (context) {
                        return MenuTile(
                          title: settingTitle('$trainscapeName: Thrival'),
                          subtitle: settingSubtitle(
                            "A game about navigating complexity and arranging things in time. Still very raw.",
                          ),
                          trailing: SizedBox(
                            width: 26,
                            height: 26,
                            child: ScalingAspectRatio(
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Icon(
                                    Icons.train,
                                    color: theme.colorScheme.onSurface,
                                    size: 24,
                                  ),
                                  Positioned(
                                    right: 0,
                                    bottom: 0,
                                    child: Icon(
                                      Icons.sports_esports,
                                      color: theme.colorScheme.onSurface,
                                      size: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          onTap: () {
                            Navigator.push(
                              context,
                              OurPageRoute(
                                builder: (context) =>
                                    const TrainscapeLevelScreen(),
                              ),
                            );
                          },
                          contentPadding: listItemPadding,
                        );
                      },
                    ),
                    Builder(
                      builder: (context) {
                        final GlobalKey iconKey = GlobalKey();
                        final hereIconKey = GlobalKey();
                        return MenuTile(
                          title: settingTitle('Trash'),
                          subtitle: settingSubtitle(
                            'Restore recently deleted timers',
                          ),
                          trailing: SizedBox(
                            width: 26,
                            height: 26,
                            child: Hero(
                              tag: 'trash-bin-icon',
                              child: ScalingAspectRatio(
                                child: Icon(
                                  Icons.delete_outline,
                                  key: hereIconKey,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ),
                          onTap: () {
                            Navigator.push(
                              context,
                              OurPageRoute(
                                builder: (context) =>
                                    BinScreen(iconKey: iconKey),
                              ),
                            );
                          },
                          contentPadding: listItemPadding,
                        );
                      },
                    ),

                    if (debugging) ...[
                      setupTile,
                      SignalBuilder(
                        builder: (context) => RoundedCheckboxListTile(
                          title: settingTitle('Unlock all Trainscape suites'),
                          value: unlockAllTrainscapeMenus.value,
                          onChanged: (value) {
                            unlockAllTrainscapeMenus.value = value ?? false;
                          },
                          contentPadding: listItemPadding,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              SliverToBoxAdapter(
                child: BottomGutter(background: headingBackground),
              ),
            ],
          ),
          NavBarBackdrop(background: headingBackground),
          StatusBarBackdrop(background: headingBackground),
        ],
      ),
    );
    return EscapeToPop(child: scaffold);
  }
}

/// The trash bin: timers the user has deleted, kept around for [binRetention]
/// so they can be restored. Lays them out the same bottom-cornered wrap the
/// TimerScreen uses (inlined here rather than via [TimerTray], which assumes a
/// synchronously-complete widget map and brings drag machinery the bin doesn't
/// want). Tapping a timer here restores it to the timer list rather than
/// playing it, because the timers are inactive (see the tap handler in
/// [TimerBaseState.buildShell] and the restore-vs-play split keyed on
/// [Mobj.isActive]).
class const BinScreen({super.key, final GlobalKey? iconKey})
    extends StatefulWidget {
  @override
  State<BinScreen> createState() => BinScreenState();
}

class BinScreenState extends State<BinScreen> {
  final Map<MobjID<TimerData>, TimerBase> timerWidgetCache = {};

  /// overlay layer that exiting (restored) timers are lifted into so they can
  /// play their disappearance animation, mirroring the TimerScreen's
  /// backgroundEphemeralAnimationLayer.
  final GlobalKey<SelfRemovalHostState> ephemeralAnimationLayer = GlobalKey();
  late final Mobj<List<MobjID<TimerData>>> binListMobj = Mobj.getAlreadyLoaded(
    binListID,
    timerListType,
  );
  late final Mobj<List<MobjID<TimerData>>> timerListMobj =
      Mobj.getAlreadyLoaded(timerListID, timerListType);

  /// flips once the (inactive) binned timers have been loaded from disk; the
  /// build reads it so the tray rebuilds once they're available.
  final Signal<bool> _loaded = Signal(false);

  @override
  void initState() {
    super.initState();
    // binned timers (and, for a binned timercule, its descendants) are inactive,
    // so on a fresh launch they aren't preloaded; pull them in before render
    Future.wait(binListMobj.peek()!.map(_loadBinned)).then((_) {
      if (mounted) _loaded.value = true;
    });
  }

  /// Loads a binned timer and, if it's a timercule, its descendants — they're
  /// all inactive now, so none are preloaded. Never throws (a dangling id is
  /// just skipped; cleanBin will drop it).
  Future<void> _loadBinned(MobjID id) async {
    TimerData? d;
    try {
      d = (await Mobj.fetch(id, type: TimerDataType())).peek();
    } catch (_) {
      return;
    }
    if (d != null && d.isComposite) {
      await Future.wait(d.children.map(_loadBinned));
    }
  }

  @override
  void dispose() {
    _loaded.dispose();
    super.dispose();
  }

  void restoreTimer(MobjID<TimerData> tappedId) {
    // tapping a child of a binned timercule restores the whole timercule, so
    // walk up to whichever ancestor is actually the bin entry
    MobjID<TimerData> ki = tappedId;
    while (!binListMobj.peek()!.contains(ki)) {
      final parentId = Mobj.seekTypedAlreadyLoaded(
        ki,
        TimerDataType(),
      )?.peek()?.parentId;
      if (parentId == null) {
        developer.log(
          'restoreTimer: hit a timer with a null parentId before finding its bin entry; '
          'aborting restore for $tappedId',
          name: 'BinScreen',
          level: 1000,
        );
        return;
      }
      ki = parentId;
    }
    final mobj = Mobj.seekTypedAlreadyLoaded(ki, TimerDataType());
    if (mobj == null || mobj.peek() == null) return;
    // animate the bin entry out: lift it into the ephemeral overlay (this also
    // drops it from timerWidgetCache) before it leaves the list, so it plays
    // the slide-up disappearance instead of just vanishing
    final exiting = timerWidgetCache[ki];
    final exitingState = (exiting?.key as GlobalKey?)?.currentState;
    if (exitingState is TimerBaseState) {
      exitingState.playExitAnimation();
    }
    binListMobj.value = binListMobj.peek()!.toList()..remove(ki);
    // unshelve the whole subtree
    setTimerSubtreeActive(mobj, true);
    // re-root it: a binned timer may have been a child of a composite that's
    // since changed or gone, so it always comes back as a top-level timer.
    mobj.value = mobj.peek()!.withChanges(parentId: timerListMobj.id);
    timerListMobj.value = [...timerListMobj.peek()!, ki];
  }

  /// The binned timers laid out the way the TimerScreen lays out its tray —
  /// bottom-cornered toward the dominant hand, wrapping upward — but built only
  /// from the timers that have actually loaded (the bin list can reference ones
  /// still loading from disk, or that failed to load), so there's no force-
  /// unwrap to trip over.
  Widget _buildTray(ThemeData theme) {
    return SignalBuilder(
      builder: (context) {
        _loaded.value; // rebuild once the binned timers finish loading
        final isRightHanded =
            Mobj.getAlreadyLoaded(isRightHandedID, BoolType()).value ?? true;
        final binIds = binListMobj.value!;
        if (binIds.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                'Deleted timers wait here for a couple of days, in case you want them back.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
                // ?.copyWith(
                //   color: MakoThemeData.fromTheme(theme).reducedProminenceColor,
                // ),
              ),
            ),
          );
        }
        final children = <Widget>[
          for (final id in binIds)
            if (Mobj.seekTypedAlreadyLoaded(id, TimerDataType())?.peek() !=
                null)
              getOrCreateTimerWidget(timerWidgetCache, id, animateIn: false),
        ];
        return Align(
          alignment: isRightHanded
              ? const FractionalOffset(0.8, 1)
              : const FractionalOffset(0.2, 1),
          child: IWrap(
            textDirection: isRightHanded
                ? TextDirection.ltr
                : TextDirection.rtl,
            clipBehavior: Clip.none,
            verticalDirection: VerticalDirection.down,
            alignment: WrapAlignment.end,
            children: children,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mako = OurThemeData.fromTheme(theme);
    final contentBackground = mako.menuSurfaceFore;
    final headingBackground = mako.menuSurfaceBack;
    return EscapeToPop(
      child: Scaffold(
        backgroundColor: headingBackground,
        resizeToAvoidBottomInset: false,
        body: ConstrainedBox(
          constraints: BoxConstraints.expand(),
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomScrollView(
                  // reverse:true anchors short content to the bottom of the
                  // viewport (and the tray wraps upward from the bottom), so the
                  // slivers are listed bottom-to-top: gutter, tray, heading.
                  reverse: true,
                  slivers: [
                    SliverToBoxAdapter(
                      child: BottomGutter(background: headingBackground),
                    ),
                    RoundedSectionSliver(
                      color: contentBackground,
                      padding: EdgeInsets.zero,
                      // AnimoveFrame lets the remaining timers slide to fill the
                      // gap when one is restored (their Animove wrappers need a
                      // frame ancestor); SelfRemovalHost is the overlay a restored
                      // timer is lifted into to play its exit animation.
                      child: AnimoveFrame(
                        child: SelfRemovalHost(
                          key: ephemeralAnimationLayer,
                          builder: (overlay, context) => Stack(
                            children: [
                              Padding(
                                // vertical breathing room around the tray, echoing
                                // the space the TimerScreen leaves above/below its
                                // timers
                                padding: const EdgeInsets.symmetric(
                                  vertical: timerGap,
                                ),
                                child: _buildTray(theme),
                              ),
                              ...overlay,
                            ],
                          ),
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: headingBand(
                        theme: theme,
                        label: headingBandLabel(
                          theme: theme,
                          icon: Icons.delete_outline,
                          heroTag: 'trash-bin-icon',
                          title: 'Trash',
                        ),
                        height:
                            halfScreenHeight(context) +
                            MediaQuery.of(context).viewPadding.top,
                        background: headingBackground,
                      ),
                    ),
                  ],
                ),
              ),
              NavBarBackdrop(background: headingBackground),
              StatusBarBackdrop(background: headingBackground),
            ],
          ),
        ),
      ),
    );
  }
}

class const ThankAuthorScreen({super.key, final GlobalKey? iconKey})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SignalBuilder(
      builder: (context) {
        final theme = Theme.of(context);
        final uses = Mobj.getAlreadyLoaded(
          realishTimerUsesID,
          IntType(),
        ).value!;
        final paymentNotRequired =
            Mobj.getAlreadyLoaded(paymentNotRequiredID, BoolType()).value ??
            false;
        final paymentDue = uses >= maxFreeTimerUsersCritical;
        return InfoScaffold(
          title: headingBandLabel(
            theme: theme,
            icon: Icons.heart_broken,
            heroTag: 'thank-author-icon',
            title: 'Thank the author',
          ),
          slivers: [
            SliverList(
              delegate: SliverChildListDelegate([
                Padding(
                  padding: EdgeInsets.all(24.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        "Love leads to action. (you'll be able to pay for the app here at some point. But not you personally. You're a tester, and I wont let testers/early adopters pay. You may only pay through spreading the word.)",
                        style: theme.textTheme.bodyLarge,
                      ),
                      if (paymentDue) ...[
                        const SizedBox(height: 24),
                        Text(
                          "You've used this app $uses times.${paymentNotRequired ? '' : ' You should pay for it now.'}",
                          style: theme.textTheme.bodyLarge,
                        ),
                      ],
                      if (paymentDue && !paymentNotRequired) ...[
                        const SizedBox(height: 24),
                        TextButton(
                          onPressed: () {
                            Mobj.getAlreadyLoaded(
                              paymentNotRequiredID,
                              BoolType(),
                            ).value = true;
                          },
                          child: const Text(
                            "I can't, payment features aren't implemented yet.",
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                SizedBox(height: 24),
              ]),
            ),
          ],
        );
      },
    );
  }
}

class const AboutScreen({super.key, final GlobalKey? iconKey})
    extends StatefulWidget {
  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  String? _md;

  @override
  void initState() {
    super.initState();
    rootBundle.loadString('assets/about.md').then((md) {
      _md = md;
      if (mounted) setState(() {});
    });
  }

  final GlobalKey _howMadeIconKey = GlobalKey();
  final GlobalKey _seeAlsoLinkKey = GlobalKey();
  late final TapGestureRecognizer _howMadeRecognizer = TapGestureRecognizer()
    ..onTap = _openHowMade;

  @override
  void dispose() {
    _howMadeRecognizer.dispose();
    super.dispose();
  }

  void _openHowMade() {
    Navigator.push(
      context,
      OurPageRoute(
        builder: (context) => HowMadeScreen(iconKey: _howMadeIconKey),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InfoScaffold(
      title: headingBandLabel(
        theme: theme,
        icon: Icons.info_outline,
        heroTag: 'about-icon',
        title: "About Mako's Timer",
      ),
      slivers: [
        markdownPageSliver(
          theme,
          _md,
          imageBuilder: (uri, title, alt) =>
              aboutImageBuilder(theme, uri, title, alt),
        ),
        if (_md != null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24.0, 0.0, 24.0, 24.0),
            sliver: SliverToBoxAdapter(
              child: Text.rich(
                key: _seeAlsoLinkKey,
                TextSpan(
                  style: theme.textTheme.bodyMedium,
                  children: [
                    const TextSpan(
                      text: 'Do you want to know more? If so, you may read: ',
                    ),
                    TextSpan(
                      text: 'The Full Story of The Making of This App',
                      style: TextStyle(
                        color: theme.colorScheme.primary,
                        decoration: TextDecoration.underline,
                      ),
                      recognizer: _howMadeRecognizer,
                    ),
                    const TextSpan(text: '.'),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class const HowMadeScreen({super.key, final GlobalKey? iconKey})
    extends StatefulWidget {
  @override
  State<HowMadeScreen> createState() => _HowMadeScreenState();
}

class _HowMadeScreenState extends State<HowMadeScreen> {
  String? _md;

  @override
  void initState() {
    super.initState();
    rootBundle.loadString('assets/how_made.md').then((md) {
      if (mounted) setState(() => _md = md);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InfoScaffold(
      title: headingBandLabel(
        theme: theme,
        icon: Icons.handyman_outlined,
        heroTag: 'how-made-icon',
        title: 'How it was made',
      ),
      slivers: [markdownPageSliver(theme, _md)],
    );
  }
}

class const AlarmSoundPickerScreen({
  super.key,
  final GlobalKey? iconKey,

  /// When true, the picker is choosing a per-timer sound override.
  /// It adds a "Default" entry and pops with the selected AudioInfo?
  /// (null = default). When false, it edits the global selectedAudioID Mobj.
  final bool perTimerMode = false,
  final AudioInfo? initialPerTimerSelection,
}) extends StatefulWidget {
  @override
  State<AlarmSoundPickerScreen> createState() => _AlarmSoundPickerScreenState();
}

class _AlarmSoundPickerScreenState extends State<AlarmSoundPickerScreen>
    with TickerProviderStateMixin {
  List<AudioInfo>? _alarmSounds;
  List<AudioInfo>? _notificationSounds;
  List<AudioInfo>? _ringtoneSounds;
  final List<AudioInfo> _assetSounds = PlatformAudio.assetSounds;
  final List<AudioInfo> _pickedFiles = [];
  late Function() listeningAudioEffectChange;
  bool _loading = true;
  late final Signal<AudioInfo?> _localSelection;
  bool _hasInteracted = false;

  @override
  void initState() {
    super.initState();
    _loadSounds();
    if (widget.perTimerMode) {
      _localSelection = Signal(widget.initialPerTimerSelection);
      listeningAudioEffectChange = () {};
    } else {
      _localSelection = Mobj.getAlreadyLoaded(selectedAudioID, AudioInfoType());
      listeningAudioEffectChange =
          Mobj.getAlreadyLoaded(selectedAudioID, AudioInfoType()).subscribe((
            event,
          ) {
            Mobj.getAlreadyLoaded(hasSelectedAudioID, BoolType()).value = true;
          });
    }
  }

  @override
  void dispose() {
    listeningAudioEffectChange();
    if (widget.perTimerMode) _localSelection.dispose();
    super.dispose();
  }

  Future<void> _loadSounds() async {
    try {
      if (platformIsDesktop()) {
        setState(() {
          _loading = false;
        });
        return;
      } else {
        final alarmsFuture = PlatformAudio.getPlatformAudio(
          PlatformAudioType.alarm,
        );
        final notificationsFuture = PlatformAudio.getPlatformAudio(
          PlatformAudioType.notification,
        );
        final ringtonesFuture = PlatformAudio.getPlatformAudio(
          PlatformAudioType.ringtone,
        );
        final [alarms, notifications, ringtones] = await Future.wait([
          alarmsFuture,
          notificationsFuture,
          ringtonesFuture,
        ]);
        setState(() {
          _alarmSounds = alarms;
          _notificationSounds = notifications;
          _ringtoneSounds = ringtones;
          _loading = false;
          _seedPickedFilesFromSelection();
        });
      }
    } catch (e) {
      debugPrint('Error loading sounds: $e');
      setState(() {
        _loading = false;
      });
    }
  }

  /// If the persisted selection's URL isn't in any loaded section, it must be
  /// a previously picked custom file — show it in the "From Device" section so
  /// the user sees what's currently selected.
  void _seedPickedFilesFromSelection() {
    final current = _localSelection.value;
    if (current?.url == null) return;
    bool existsIn(List<AudioInfo>? list) =>
        list != null && list.any((a) => a.url == current!.url);
    if (existsIn(_assetSounds) ||
        existsIn(_alarmSounds) ||
        existsIn(_notificationSounds) ||
        existsIn(_ringtoneSounds)) {
      return;
    }
    if (_pickedFiles.any((a) => a.url == current!.url)) return;
    _pickedFiles.add(current!);
  }

  void _popWithResult() {
    Navigator.of(context).pop(_localSelection.value);
  }

  Widget _buildPickFileChip(ThemeData theme, Color backgroundColor) {
    final jukeBox = Provider.of<JukeBox>(context, listen: false);
    return InkWell(
      customBorder: cornerStyleBorder(BorderRadius.circular(10)),
      onTap: () async {
        jukeBox.pauseAudio();
        final AudioInfo? picked;
        try {
          picked = await PlatformAudio.pickAudioFile();
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('Could not pick file: $e')));
          }
          return;
        }
        if (picked == null || !mounted) return;
        final chosen = picked;
        setState(() {
          if (widget.perTimerMode && !_hasInteracted) _hasInteracted = true;
          if (!_pickedFiles.any((a) => a.url == chosen.url)) {
            _pickedFiles.add(chosen);
          }
          _localSelection.value = chosen;
        });
        jukeBox.playAudio(chosen);
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(10),
        ).cornerStyled,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.add, size: 16, color: theme.colorScheme.onSurface),
            SizedBox(width: 4),
            Text('Pick file', style: theme.textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Page background matches the heading band / section-header colour so short
    // lists don't reveal a mismatched content colour below the bottom gutter;
    // the sound chips use the contrasting content colour so they stand out.
    final mt = OurThemeData.fromTheme(theme);
    final backgroundColorA = mt.menuSurfaceFore;
    final backgroundColorB = mt.menuSurfaceBack;

    Widget section(
      String title,
      List<AudioInfo?> sounds, {
      Duration? fadeDelay,
      List<Widget> extraChildren = const [],
    }) {
      final animDuration = Duration(milliseconds: 100);
      final totalDuration = fadeDelay != null
          ? fadeDelay + animDuration
          : animDuration;
      final delayFraction = fadeDelay != null
          ? fadeDelay.inMicroseconds / totalDuration.inMicroseconds
          : 0.0;

      final jukeBox = Provider.of<JukeBox>(context, listen: false);

      Widget radioSelector(AudioInfo? audio) {
        bool hasPlayed = false;
        return RadioItem<AudioInfo?>(
          equalityComparison: (AudioInfo? a, AudioInfo? b) => a?.url == b?.url,
          me: audio,
          selection: _localSelection,
          onTap: () {
            if (widget.perTimerMode && !_hasInteracted) {
              setState(() => _hasInteracted = true);
            }
            jukeBox.pauseAudio();
            // First tap on a not-yet-selected sound only selects it; play/pause
            // only kicks in on the second and later taps of the selected sound.
            if (_localSelection.value?.url != audio?.url) {
              hasPlayed = false;
            } else {
              if (!hasPlayed) {
                final toPlay =
                    audio ??
                    Mobj.getAlreadyLoaded(
                      selectedAudioID,
                      AudioInfoType(),
                    ).value;
                if (toPlay != null) jukeBox.playAudio(toPlay);
              }
              hasPlayed = !hasPlayed;
            }
          },
          builder: (context, isOn) {
            final textTheme = isOn
                ? theme.textTheme.bodyMedium!.copyWith(
                    color: theme.colorScheme.onPrimary,
                  )
                : theme.textTheme.bodyMedium!;
            // Chips sit inside the backgroundColorA section container, so they
            // take the opposite (B) colour to stand out against it.
            final backgroundColor = isOn
                ? theme.colorScheme.primary
                : backgroundColorB;
            return Container(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: backgroundColor,
                borderRadius: BorderRadius.circular(10),
              ).cornerStyled,
              child: Text(audio?.name ?? 'Default', style: textTheme),
            );
          },
        );
      }

      return RoundedSectionSliver(
        color: backgroundColorA,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.0, end: 1.0),
          duration: totalDuration,
          curve: Interval(delayFraction, 1.0, curve: Curves.linear),
          builder: (context, value, child) =>
              Opacity(opacity: value, child: child!),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(bottom: 7),
                  child: Text(title, style: headingTextStyle(theme)),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ...sounds.map((audio) => radioSelector(audio)),
                  ...extraChildren,
                ],
              ),
            ],
          ),
        ),
      );
    }

    const bottomBarHeight = 64.0;

    // Escape goes through maybePop, so in perTimerMode the PopScope below turns
    // it into the same result-returning pop the Done/Cancel bar does.
    return EscapeToPop(
      child: PopScope(
        canPop: !widget.perTimerMode,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop && widget.perTimerMode) {
            _popWithResult();
          }
        },
        child: Scaffold(
          backgroundColor: backgroundColorB,
          body: Stack(
            children: [
              CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: headingBand(
                      theme: theme,
                      label: widget.perTimerMode
                          ? Text('Pick a sound')
                          : headingBandLabel(
                              theme: theme,
                              icon: Icons.music_note,
                              heroTag: 'alarm-sound-icon',
                              title: 'Alarm sound',
                              createRectTween: (begin, end) => DelayedRectTween(
                                begin: begin,
                                end: end,
                                delay: 0.14,
                              ),
                            ),
                      height:
                          halfScreenHeight(context) +
                          MediaQuery.of(context).viewPadding.top,
                      background: backgroundColorB,
                    ),
                  ),
                  if (!_loading) ...[
                    // Each sound section is its own rounded card (backgroundColorA)
                    // inset from the screen edges; the page (backgroundColorB) shows
                    // between them, and the chips inside flip to B to contrast.
                    SliverMainAxisGroup(
                      slivers: intersperse(
                        const SliverToBoxAdapter(child: SizedBox(height: 12)),
                        [
                          if (widget.perTimerMode)
                            section('', [
                              null,
                            ], fadeDelay: Duration(milliseconds: 0)),
                          if (_assetSounds.isNotEmpty)
                            section(
                              "Our Sounds",
                              _assetSounds,
                              fadeDelay: Duration(milliseconds: 0),
                            ),
                          if (_notificationSounds != null &&
                              _notificationSounds!.isNotEmpty)
                            section(
                              'Phone Notification Sounds',
                              _notificationSounds!,
                              fadeDelay: Duration(milliseconds: 200),
                            ),
                          if (_alarmSounds != null && _alarmSounds!.isNotEmpty)
                            section(
                              'Device alarm sounds (long duration)',
                              _alarmSounds!,
                              fadeDelay: Duration(milliseconds: 100),
                            ),
                          if (_ringtoneSounds != null &&
                              _ringtoneSounds!.isNotEmpty)
                            section(
                              'Device ringtones',
                              _ringtoneSounds!,
                              fadeDelay: Duration(milliseconds: 300),
                            ),
                          if (Platform.isAndroid)
                            section(
                              'From files',
                              _pickedFiles,
                              fadeDelay: Duration(milliseconds: 400),
                              extraChildren: [
                                _buildPickFileChip(theme, backgroundColorB),
                              ],
                            ),
                        ],
                      ),
                    ),
                    if (widget.perTimerMode)
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height:
                              bottomBarHeight +
                              16 +
                              MediaQuery.of(context).padding.bottom,
                        ),
                      )
                    else
                      SliverToBoxAdapter(
                        child: BottomGutter(background: backgroundColorB),
                      ),
                  ],
                ],
              ),
              // In perTimerMode the opaque Done/Cancel bar below already backs the
              // nav bar, so the gradient would only tint its buttons.
              if (!widget.perTimerMode)
                NavBarBackdrop(background: backgroundColorB),
              if (widget.perTimerMode)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    height:
                        bottomBarHeight + MediaQuery.of(context).padding.bottom,
                    padding: EdgeInsets.only(
                      bottom: MediaQuery.of(context).padding.bottom,
                    ),
                    decoration: BoxDecoration(
                      color: backgroundColorB,
                      border: Border(
                        top: BorderSide(
                          color: theme.colorScheme.outlineVariant.withValues(
                            alpha: 0.3,
                          ),
                        ),
                      ),
                    ),
                    child: Center(
                      child: SizedBox(
                        width: double.infinity,
                        height: bottomBarHeight,
                        child: TextButton(
                          onPressed: _popWithResult,
                          style: TextButton.styleFrom(
                            shape: RoundedRectangleBorder(),
                            backgroundColor: _hasInteracted
                                ? theme.colorScheme.primaryContainer
                                : null,
                            foregroundColor: _hasInteracted
                                ? theme.colorScheme.onPrimaryContainer
                                : theme.colorScheme.onSurface,
                          ),
                          child: Text(
                            _hasInteracted ? 'Done' : 'Cancel',
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: _hasInteracted
                                  ? theme.colorScheme.onPrimaryContainer
                                  : theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              StatusBarBackdrop(background: backgroundColorB),
            ],
          ),
        ),
      ),
    );
  }
}

Future<bool> hasBackgroundPermission() {
  if (Platform.isAndroid) {
    return ForegroundControl.isIgnoringBatteryOptimizations();
  } else if (Platform.isIOS) {
    // iOS does not allow persistent background execution for timers.
    return Future.value(false);
  } else {
    // Other platforms (web, desktop) do not support background execution for this app.
    return Future.value(false);
  }
}

class const OnboardScreen({
  super.key,

  /// whether it's kind of the root screen, which is the case when it's the first run. in this case, it has to do something special before it pops, creating the TimerScreen. If it's not rootal, then a new timer screen would likely be a duplicate and cause problems.
  final bool isRootal = false,
}) extends SignalStatefulWidget {
  @override
  State<OnboardScreen> createState() => _OnboardScreenState();
}

const double standardSpacing = 18;
const spacer = SizedBox(width: standardSpacing, height: standardSpacing);
const double standardButtonHeight = 80;

class _OnboardScreenState extends State<OnboardScreen> with EffectsMixin {
  late ScrollController _scrollController;
  late Signal<bool?> setIsRightHanded = Signal(null);
  final GlobalKey handednessKey = GlobalKey();
  final GlobalKey skipKey = GlobalKey();
  final GlobalKey padKey = GlobalKey();
  final GlobalKey ringModeKey = GlobalKey();
  final GlobalKey ackButtonKey = GlobalKey();
  late List<GlobalKey> allKeys = [
    handednessKey,
    padKey,
    ringModeKey,
    if (Platform.isAndroid) permissionsKey,
    skipKey,
  ];
  late Signal<bool?> numpadOrientation = Signal(null);
  late Signal<bool?> ringMode = Signal(null);
  late List<ReadonlySignal<dynamic>> allChoices = [
    setIsRightHanded,
    numpadOrientation,
    ringMode,
    if (Platform.isAndroid) permissionsGranted,
  ];
  late Signal<bool> allChoicesCompleted = Signal(false);
  async.Timer? autoMoveOn;
  late Signal<bool?> notifGranted = Signal(null);
  bool _notifWasAlreadyGranted = false;
  late Signal<bool?> batteryOptimGranted = Signal(null);
  bool _batteryOptimWasAlreadyGranted = false;
  final GlobalKey permissionsKey = GlobalKey();
  // both permissions must be granted before this onboarding step counts as done
  late final Computed<bool?> permissionsGranted = Computed(
    () => notifGranted.value == true && batteryOptimGranted.value == true
        ? true
        : null,
  );

  @override
  void initState() {
    super.initState();
    final isRightHanded = Mobj.getAlreadyLoaded(isRightHandedID, BoolType());
    createEffect(() {
      if (setIsRightHanded.value != null) {
        isRightHanded.value = setIsRightHanded.value!;
      }
    });
    createEffect(() {
      if (numpadOrientation.value != null) {
        Mobj.getAlreadyLoaded(padVerticallyAscendingID, BoolType()).value =
            numpadOrientation.value!;
      }
    });
    createEffect(() {
      if (ringMode.value != null) {
        Mobj.getAlreadyLoaded(persistentAlarmModeID, BoolType()).value =
            ringMode.value!;
      }
    });
    //when all choices are non-null, navigate away
    createEffect(() {
      if (allChoices.every((signal) => signal.value != null)) {
        // redundant but might as well set it as soon as possible, may change it later to only set exit in moveOn
        Mobj.getAlreadyLoaded(completedSetupID, BoolType()).value = true;
        // final messenger = globalScaffoldMessengerKey.currentState!;
        // tombstone, wanted to have a "setup completed" then "enjoy the app" tweened message, but snackbars can't retain state between route transitions: https://github.com/flutter/flutter/issues/180212
        // final messenger = ScaffoldMessenger.of(context);
        // messenger.showSnackBar(
        //   SnackBar(
        //     content: const Text('Setup completed'),
        //     duration: Duration(seconds: 3),
        //   ),
        // );
        // autoMoveOn = async.Timer(Duration(milliseconds: 1000), () => on());
        allChoicesCompleted.value = true;
      }
    });
    _scrollController = ScrollController();
    if (Platform.isAndroid) {
      _checkNotificationPermission();
      _checkBatteryOptimization();
    }
  }

  Future<void> _checkNotificationPermission() async {
    final granted = await ForegroundControl.checkNotificationPermission();
    _notifWasAlreadyGranted = granted;
    notifGranted.value = granted ? true : null;
  }

  Future<void> _requestNotificationPermission() async {
    final granted = await ForegroundControl.requestNotificationPermission();
    notifGranted.value = granted ? true : null;
    if (granted) {
      inputCompleted(permissionsKey);
    }
  }

  Future<void> _checkBatteryOptimization() async {
    final granted = await ForegroundControl.isIgnoringBatteryOptimizations();
    _batteryOptimWasAlreadyGranted = granted;
    batteryOptimGranted.value = granted ? true : null;
  }

  Future<void> _requestBatteryOptimization() async {
    final granted = await ForegroundControl.requestIgnoreBatteryOptimization();
    batteryOptimGranted.value = granted ? true : null;
    if (granted) {
      inputCompleted(permissionsKey);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    setIsRightHanded.dispose();
    numpadOrientation.dispose();
    ringMode.dispose();
    allChoicesCompleted.dispose();
    notifGranted.dispose();
    batteryOptimGranted.dispose();
    permissionsGranted.dispose();
    super.dispose();
  }

  void _scrollTo(GlobalKey key) {
    // Scrollable.ensureVisible(
    //   key.currentContext!,
    //   duration: const Duration(milliseconds: 700),
    //   alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    //   curve: Interval(0.4, 1.0, curve: Curves.easeInOutCubic),
    // );
    boring.scrollToWithPadding(key.currentContext!, _scrollController);
  }

  void inputCompleted(GlobalKey key) {
    // If all choices are non-null, navigate away
    int idx = allKeys.indexOf(key);
    if (idx != -1) {
      while (idx < allKeys.length - 1) {
        idx += 1;
        if (allChoices.elementAtOrNull(idx)?.value == null) {
          break;
        }
      }
      _scrollTo(allKeys[idx]);
    }
  }

  void moveOn() {
    autoMoveOn?.cancel();
    autoMoveOn = null;
    // time should be the same as the interval delay in _scrollTo
    async.Timer(Duration(milliseconds: (0.4 * 700).round()), () {
      final navigator = Navigator.of(context);
      if (widget.isRootal) {
        final currentRoute = ModalRoute.of(context)!;
        // we're now ready to create timerscreen, replace the blank placeholder below us with it
        navigator.replaceRouteBelow(
          anchorRoute: currentRoute,
          newRoute: OurPageRoute(builder: (context) => TimerScreen()),
        );
      }
      navigator.pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mt = OurThemeData.fromTheme(theme);
    final contentBackground = mt.menuSurfaceFore;
    final headingBackground = mt.menuSurfaceBack;
    final isRightHanded = Mobj.getAlreadyLoaded(isRightHandedID, BoolType());
    const buttonAnimationDuration = Duration(milliseconds: 270);
    const sectionHeadingHeight = 45.0;
    // Cards are flush under their heading band but spaced from each other.
    const sectionMargin = EdgeInsets.fromLTRB(
      RoundedSectionSliver.defaultMargin,
      0,
      RoundedSectionSliver.defaultMargin,
      standardSpacing,
    );
    // Setup's contents are big enough to carry the rounding down into them, so
    // its cards keep the full screen-concentric radius rather than being capped
    // to their contents, and the buttons inside step down by the padding
    // between them and the card's edge — which is what keeps the two curves
    // concentric. — Opus 5
    const sectionPadding = 16.0;
    // ...but not below what a button wants on its own, since the screen radius
    // has a floor of its own and subtracting twice from it leaves nothing.
    // — Opus 5
    const minButtonCornerRadius = 16.0;
    final sectionRadius = RoundedSectionSliver.concentricRadius(
      context,
      sectionMargin,
    );
    final buttonCornerRadius = max(
      minButtonCornerRadius,
      sectionRadius - sectionPadding,
    );
    // Text has no corner of its own to turn up, so in a hard-rounded section it
    // runs into the curve while the buttons, which do round, stay clear of it.
    // Insetting it by a fraction of the radius evens that out; the section's
    // own padding already covers part of the way. — Opus 5
    final textInset = max(0.0, sectionRadius * 0.7 - sectionPadding);
    Widget sectionText(String s) => Padding(
      padding: EdgeInsets.only(
        left: textInset,
        top: textInset,
        right: textInset,
      ),
      child: Text(s, style: theme.textTheme.bodyMedium!),
    );

    Widget handButton({required bool isRight}) {
      return Expanded(
        child: RadioItem<bool?>(
          selection: setIsRightHanded,
          duration: buttonAnimationDuration,
          me: isRight,
          onTap: () => inputCompleted(handednessKey),
          builder: (context, isOn) {
            final leftHand = Transform.rotate(
              angle: 1 / 8 * tau,
              child: Icon(
                Icons.back_hand_rounded,
                size: 36,
                color: foregroundColorFor(theme, isOn),
              ),
            );
            final rightHand = Transform.scale(scaleX: -1, child: leftHand);
            return Container(
              height: standardButtonHeight,
              decoration: BoxDecoration(
                color: backgroundColorFor(theme, isOn),
                borderRadius: BorderRadius.circular(buttonCornerRadius),
              ).cornerStyled,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: isRight
                    ? [
                        Text(
                          'right',
                          style: theme.textTheme.titleMedium!.copyWith(
                            color: foregroundColorFor(theme, isOn),
                          ),
                        ),
                        spacer,
                        rightHand,
                      ]
                    : [
                        leftHand,
                        spacer,
                        Text(
                          'left',
                          style: theme.textTheme.titleMedium!.copyWith(
                            color: foregroundColorFor(theme, isOn),
                          ),
                        ),
                      ],
              ),
            );
          },
        ),
      );
    }

    Widget numpadForSetup(bool isAscending) {
      return RadioItem<bool?>(
        selection: numpadOrientation,
        duration: buttonAnimationDuration,
        onTap: () => inputCompleted(padKey),
        me: isAscending,
        builder: (context, isOn) {
          final theme = Theme.of(context);
          const double gap = 16;
          final double diameter = 132;
          return Container(
            width: diameter,
            height: diameter,
            padding: EdgeInsets.all(gap),
            decoration: BoxDecoration(
              color: backgroundColorFor(theme, isOn),
              borderRadius: BorderRadius.circular(buttonCornerRadius),
            ).cornerStyled,
            child: NumpadTypeIndicator(
              isAscending: isAscending,
              color: foregroundColorFor(theme, isOn),
              width: 132 - 2 * gap,
            ),
          );
        },
      );
    }

    // (bound to EscapeToPop at the end of the build, as in SettingsScreen)
    final scaffold = Scaffold(
      // Page background is the section-header colour; the rounded section cards
      // carry the contrasting content colour instead. Mirrors SettingsScreen.
      backgroundColor: headingBackground,
      body: Stack(
        children: [
          AnimoveSliverFrame(
            controller: _scrollController,
            child: CustomScrollView(
              controller: _scrollController,
              slivers: [
                // First screenful: the "Setup" title fills the space above and
                // the first choice (handedness) rests at the bottom. This keeps
                // the full screen of top space the original full-height
                // handedness section had, so the screen opens already showing
                // the top choice section rather than just a title band.
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: MediaQuery.of(context).size.height,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Expanded gives the title band tight constraints, so its
                        // own height is ignored and it fills the gap above the
                        // first card while keeping "Setup" bottom-left aligned.
                        Expanded(
                          child: headingBand(
                            sectionRadius: sectionRadius,
                            theme: theme,
                            label: Text('Setup'),
                            height: double.infinity,
                            background: headingBackground,
                            fade: true,
                          ),
                        ),
                        // Handedness selection — same rounded card as the sliver
                        // sections below, but laid out in a box so it can sit at
                        // the bottom of this first screen.
                        RoundedSection(
                          key: handednessKey,
                          margin: sectionMargin,
                          radius: sectionRadius,
                          color: contentBackground,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              sectionText('Are you left or right-handed?'),
                              SizedBox(height: standardSpacing),
                              Row(
                                children: [
                                  handButton(isRight: false),
                                  spacer,
                                  handButton(isRight: true),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                RoundedSectionSliver(
                  key: padKey,
                  color: contentBackground,
                  margin: sectionMargin,
                  radius: sectionRadius,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      sectionText(
                        "Which kind of numpad is more familiar to you?",
                      ),
                      spacer,
                      SignalBuilder(
                        builder: (context) {
                          return AnimatedAlign(
                            duration: Duration(milliseconds: 340),
                            curve: Curves.easeInOutCubic,
                            alignment: isRightHanded.value == true
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Column(
                                  children: [
                                    Text(
                                      "phone style",
                                      style: theme.textTheme.bodyMedium!,
                                    ),
                                    spacer,
                                    numpadForSetup(false),
                                  ],
                                ),
                                spacer,
                                Column(
                                  children: [
                                    Text(
                                      "calculator style",
                                      style: theme.textTheme.bodyMedium!,
                                    ),
                                    spacer,
                                    numpadForSetup(true),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                RoundedSectionSliver(
                  key: ringModeKey,
                  color: contentBackground,
                  margin: sectionMargin,
                  radius: sectionRadius,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      sectionText(
                        """Are you generally attentive and responsive to your phone notifications? If so, set this to "ring once," which is far more convenient, as it doesn't require you to interact with your phone every time an alarm goes off. Otherwise, you may need a more insistent notification to make absolutely sure that you're aware of timer completions, select "require acknowledgement." """,
                      ),
                      SizedBox(height: standardSpacing),
                      SignalBuilder(
                        builder: (context) => Row(
                          children: reverseIfNot(isRightHanded.value == true, [
                            Flexible(flex: 20, child: Container()),
                            Flexible(
                              flex: 50,
                              child: Animove(
                                key: ackButtonKey,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    RadioItem<bool?>(
                                      selection: ringMode,
                                      duration: buttonAnimationDuration,
                                      me: true,
                                      onTap: () => inputCompleted(ringModeKey),
                                      builder: (context, isOn) => Container(
                                        height: standardButtonHeight,
                                        decoration: BoxDecoration(
                                          color: backgroundColorFor(
                                            theme,
                                            isOn,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            buttonCornerRadius,
                                          ),
                                        ).cornerStyled,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 22.0,
                                          ),
                                          child: Center(
                                            child: Text(
                                              textAlign: TextAlign.center,
                                              'require acknowledgement',
                                              style: theme
                                                  .textTheme
                                                  .titleMedium!
                                                  .copyWith(
                                                    color: foregroundColorFor(
                                                      theme,
                                                      isOn,
                                                    ),
                                                  ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    spacer,
                                    RadioItem<bool?>(
                                      selection: ringMode,
                                      duration: buttonAnimationDuration,
                                      me: false,
                                      onTap: () => inputCompleted(ringModeKey),
                                      builder: (context, isOn) => Container(
                                        height: standardButtonHeight,
                                        decoration: BoxDecoration(
                                          color: backgroundColorFor(
                                            theme,
                                            isOn,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            buttonCornerRadius,
                                          ),
                                        ).cornerStyled,
                                        child: Center(
                                          child: Text(
                                            'ring once',
                                            style: theme.textTheme.titleMedium!
                                                .copyWith(
                                                  color: foregroundColorFor(
                                                    theme,
                                                    isOn,
                                                  ),
                                                ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ]),
                        ),
                      ),
                    ],
                  ),
                ),
                if (Platform.isAndroid) ...[
                  SliverToBoxAdapter(
                    child: headingBand(
                      sectionRadius: sectionRadius,
                      theme: theme,
                      label: Text('Permissions'),
                      height: sectionHeadingHeight,
                      background: headingBackground,
                      fade: true,
                    ),
                  ),
                  RoundedSectionSliver(
                    key: permissionsKey,
                    color: contentBackground,
                    margin: sectionMargin,
                    radius: sectionRadius,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: reverseIfNot(isRightHanded.value ?? true, [
                            Flexible(
                              child: Text(
                                'Enable notifications permission (we need this to run in the background)',
                                style: theme.textTheme.bodyMedium!,
                              ),
                            ),
                            spacer,
                            Flexible(
                              child: SignalBuilder(
                                builder: (context) {
                                  final granted = notifGranted.value;
                                  final isOn = granted == true;
                                  final label = granted == null
                                      ? 'request'
                                      : granted
                                      ? (_notifWasAlreadyGranted
                                            ? 'already granted'
                                            : 'granted')
                                      : 'request';
                                  return InkButton(
                                    backgroundColor: backgroundColorFor(
                                      theme,
                                      isOn,
                                    ),
                                    onTap: granted == true
                                        ? null
                                        : _requestNotificationPermission,
                                    borderRadius: BorderRadius.circular(
                                      buttonCornerRadius,
                                    ),
                                    child: SizedBox(
                                      height: standardButtonHeight,
                                      child: Center(
                                        child: Text(
                                          label,
                                          style: theme.textTheme.titleMedium!
                                              .copyWith(
                                                color: foregroundColorFor(
                                                  theme,
                                                  isOn,
                                                ),
                                              ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ]),
                        ),
                        SizedBox(height: standardSpacing),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: reverseIfNot(isRightHanded.value ?? true, [
                            Flexible(
                              child: Text(
                                'Give permission to run in background (without this, android will sometimes kill the app even when timers are running).',
                                style: theme.textTheme.bodyMedium!,
                              ),
                            ),
                            spacer,
                            Flexible(
                              child: SignalBuilder(
                                builder: (context) {
                                  final granted = batteryOptimGranted.value;
                                  final isOn = granted == true;
                                  final label = granted == null
                                      ? 'request'
                                      : granted
                                      ? (_batteryOptimWasAlreadyGranted
                                            ? 'already granted'
                                            : 'granted')
                                      : 'request';
                                  return InkButton(
                                    backgroundColor: backgroundColorFor(
                                      theme,
                                      isOn,
                                    ),
                                    onTap: granted == true
                                        ? null
                                        : _requestBatteryOptimization,
                                    borderRadius: BorderRadius.circular(
                                      buttonCornerRadius,
                                    ),
                                    child: SizedBox(
                                      height: standardButtonHeight,
                                      child: Center(
                                        child: Text(
                                          label,
                                          style: theme.textTheme.titleMedium!
                                              .copyWith(
                                                color: foregroundColorFor(
                                                  theme,
                                                  isOn,
                                                ),
                                              ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ]),
                        ),
                      ],
                    ),
                  ),
                ],
                // Skip / continue button. Sits free of any section card: its
                // background tweens from transparent (setup incomplete) to the
                // card colour once every choice is made.
                SliverToBoxAdapter(
                  key: skipKey,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      RoundedSectionSliver.defaultMargin,
                      0,
                      RoundedSectionSliver.defaultMargin,
                      standardSpacing,
                    ),
                    child: SignalBuilder(
                      builder: (context) {
                        final complete = allChoicesCompleted.value;
                        return TweenAnimationBuilder<Color?>(
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeInOut,
                          tween: ColorTween(
                            end: complete
                                ? contentBackground
                                : Colors.transparent,
                          ),
                          builder: (context, color, _) => InkButton(
                            backgroundColor: color ?? Colors.transparent,
                            onTap: () {
                              moveOn();
                            },
                            borderRadius: BorderRadius.circular(
                              buttonCornerRadius,
                            ),
                            child: SizedBox(
                              height: standardButtonHeight,
                              child: Center(
                                child: Text(
                                  complete
                                      ? 'setup complete, click to continue'
                                      : 'skip setup',
                                  style: theme.textTheme.titleMedium!.copyWith(
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: MediaQuery.of(context).padding.bottom,
                  ),
                ),
              ],
            ),
          ),
          NavBarBackdrop(background: headingBackground),
          StatusBarBackdrop(background: headingBackground),
        ],
      ),
    );
    return EscapeToPop(child: scaffold);
  }
}

Color tensionedGlassColor(BuildContext context, double extent) {
  // transparency only looks good if the primary color is quite strong, which is not the case outside of materialYou
  final mt = OurThemeData.fromContext(context);
  Color ringTint = mt.glassColor;
  return ringTint.withValues(
    alpha:
        ringTint.a *
        lerp(
          1,
          materialYouOn()
              ? glassTintAlphaSofteningOnSelection
              : glassTintAlphaStrenghteningOnSelection,
          extent,
        ),
  );
}

const double glassTintAlphaSofteningOnSelection = 0.5;
const double glassTintAlphaStrenghteningOnSelection = 1.26;

/// Press feedback for a button sitting on a [GlassLayer]: the panel's glass
/// swells up around [child] on pointer down and sinks back on release.
///
/// The glass work is the library's declarative [GlassSwell], driven from an
/// [AnimatedBuilder]; the press animation stays this app's
/// [UpDownAnimationController], whose independent rise/fall components
/// (`scalarValue = rise * (1 - fall)`) keep a quick tap swelling smoothly
/// through the release instead of flipping direction — which is why this
/// composes [GlassSwell] rather than using the library's simpler
/// [GlassPressSwell].
class const GlassMenuButton(
  final GlobalKey<GlassLayerState> layerKey,
  final Widget child, {
  super.key,

  /// [child]'s own padding, taken back off so the swell follows the part of the
  /// row that reads as a button rather than the whole tap target — a tap target
  /// usually reaches further than what the eye calls the button, and a leading
  /// item's can reach a lot further.
  final EdgeInsets insets = EdgeInsets.zero,
}) extends StatefulWidget {
  /// The blob stays up at least this long after a press begins, no matter how
  /// brief the tap was — a tap that came and went in 40ms should still read as
  /// a press, and the down swing is delayed to make up the difference.
  static const Duration minimumHold = Duration(milliseconds: 90);

  /// How far out the panel's surface is pushed at the height of the press, in
  /// logical pixels; `_glassMenuBulgePad` in main.dart budgets clip room for
  /// it. The range softens the bulge into the rest of the panel — too short
  /// and the pressed row looks like a step cut into the edge.
  static const double swellDepth = 5;
  static const double swellRange = 26;

  @override
  State<GlassMenuButton> createState() => _GlassMenuButtonState();
}

class _GlassMenuButtonState extends State<GlassMenuButton>
    with SingleTickerProviderStateMixin {
  late final UpDownAnimationController _press = UpDownAnimationController(
    riseDuration: Duration(milliseconds: 120),
    fallDuration: Duration(milliseconds: 200),
    vsync: this,
  );
  DateTime _pressedAt = DateTime.now();

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  void _handlePointerDown(PointerDownEvent event) {
    _pressedAt = DateTime.now();
    // from: 0 rather than plain forward(), which would try to resume from
    // wherever a previous press left off — every press is its own swell.
    _press.forward(from: 0);
  }

  void _handleRelease() {
    final held = DateTime.now().difference(_pressedAt);
    _press.reverse(
      delay: held < GlassMenuButton.minimumHold
          ? GlassMenuButton.minimumHold - held
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _handlePointerDown,
      onPointerUp: (_) => _handleRelease(),
      onPointerCancel: (_) => _handleRelease(),
      child: AnimatedBuilder(
        animation: _press,
        builder: (context, child) {
          final (rise, fall) = _press.value;
          final p =
              Curves.easeOutCubic.transform(rise) *
              (1 - Curves.easeInOut.transform(fall));
          //tensionedGlassColor uses signals
          return SignalBuilder(
            builder: (context) => GlassSwell(
              layerKey: widget.layerKey,
              tint: tensionedGlassColor(context, p),
              distortion: GlassMenuButton.swellDepth * p,
              distortionRange: GlassMenuButton.swellRange,
              insets: widget.insets,
              child: child!,
            ),
          );
        },
        child: widget.child,
      ),
    );
  }
}
