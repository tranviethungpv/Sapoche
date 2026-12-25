import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'widgets/liquid/glass_surfaces.dart';
import 'widgets/liquid/glass_chip.dart';
import 'widgets/liquid/glass_snack_bar.dart';
import 'widgets/liquid/glass_segmented.dart';
import 'widgets/liquid/glass_slider.dart';
import 'widgets/liquid/glass_switch.dart';

import 'dart:async' show Timer;
import 'dart:math' as math;
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/app_settings.dart';
import '../data/browser_storage.dart';
import '../data/calm.dart';
import '../data/glass_config.dart';
import '../data/library_controller.dart';
import '../data/models.dart';
import '../data/recap/recap_reminder.dart';
import '../data/room_controller.dart';
import '../data/setup_link.dart';
import '../data/account/account_controller.dart';
import '../data/app_log.dart';
import '../data/connect/connect_client.dart' show ConnectLink;
import '../data/connect/connect_controller.dart';
import '../data/connect/connect_wire.dart' show DeviceKind;
import '../data/sync/sync_controller.dart';
import '../data/taste_clusters.dart';
import '../data/update_controller.dart';
import '../data/update_info.dart';
import '../format.dart';
import '../strings.dart';
import '../theme/accents.dart';
import '../theme/palette.dart';
import '../theme/theme.dart';
import 'accent_picker_sheet.dart';
import 'clipboard_text.dart';
import 'home_shell.dart';
import 'log_page.dart';
import 'player/video_controls.dart';
import 'scope.dart';
import 'setup_dialog.dart';
import 'account_dialogs.dart';
import 'account_menu.dart';
import 'connect_ui.dart' show deviceIcon;
import 'sync_dialogs.dart';
import 'release_history_list.dart';
import 'update_actions.dart';
import 'widgets/ambient_backdrop.dart';
import 'widgets/library_lost_notice.dart';
import 'widgets/page_width.dart';
import 'widgets/play_row.dart';
import 'widgets/release_notes_text.dart';
import 'widgets/root_title.dart';
import 'widgets/scroll_edge.dart';
import 'widgets/text_dialog.dart';
import 'widgets/focus_nav.dart';
import 'widgets/glass.dart';
import 'widgets/spinner.dart';
import 'widgets/row_chevron.dart';

/// A page of the settings that can be opened straight away, from outside them.
enum SettingsTopic { account, backup }

/// Opens the settings in the tab that is showing (beside the sidebar of a wide screen), with a way back; with [topic] the
/// page of that topic is open already.
Future<void> openSettings(BuildContext context, {SettingsTopic? topic}) => TabNavigation.push(
  context,
  MaterialPageRoute<void>(
    settings: const RouteSettings(name: Where.settings),
    builder: (_) => SettingsScreen(topic: topic),
  ),
);

/// The settings as a page of their own. A page on its own paints its own backdrop, the same as the home screen's,
/// so that the page it covers does not show through.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.topic});

  final SettingsTopic? topic;

  @override
  Widget build(BuildContext context) => AmbientBackdrop(
    child: Padding(
      padding: SideInset.paddingOf(context),
      child: Scaffold(body: SettingsPage(topic: topic)),
    ),
  );
}

/// A topic of the settings: its title, and what is on its page.
typedef _Topic = (
  String Function() title,
  List<Widget> Function(BuildContext context, AppModel model) children,
);

/// A short list of topics; each opens a page of its own, so no page grows long. On a wide screen the topic is shown
/// beside the list instead, as the settings of a tablet do.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.topic});

  /// A topic to open as soon as the page is there.
  final SettingsTopic? topic;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  /// Whether the topics are shown beside the list, as of the last layout.
  bool _wide = false;

  /// The topic beside the list on a wide screen.
  _Topic _topic = (() => S.appearance, _appearance);

  @override
  void initState() {
    super.initState();
    final topic = widget.topic;
    if (topic == null) return;
    // Once the layout is known: beside the list on a wide screen, a page of its own on a narrow one
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final model = AppScope.of(context);
      switch (topic) {
        case SettingsTopic.account:
          _open(context, () => S.accountMenu, _account);
        case SettingsTopic.backup:
          _open(context, () => _canSync(model) ? S.syncTitle : S.backup, _backup);
      }
    });
  }

  /// Whether [children] is the topic shown beside the list.
  bool _shows(List<Widget> Function(BuildContext, AppModel) children) =>
      _wide && _topic.$2 == children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _wide = box.maxWidth >= 760;
      final list = _SettingsList(
        title: S.settingsTitle,
        children: _topics(context),
      );
      if (!_wide) return list;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: 380, child: list),
          Expanded(
            child: _SettingsList(
              key: ValueKey(_topic.$2),
              title: _topic.$1(),
              back: false,
              children: _topic.$2(context, AppScope.of(context)),
            ),
          ),
        ],
      );
    },
  );

  List<Widget> _topics(BuildContext context) {
    final model = AppScope.of(context);
    return [
      _AccountCard(model: model, selected: _shows(_account), onOpen: () => _open(context, () => S.accountMenu, _account)),
      ListenableBuilder(
        listenable: Listenable.merge([model.settings, model.room]),
        builder: (context, _) => _Group(
          children: [
            _NavRow(
              selected: _shows(_appearance),
              key: const ValueKey('settings-appearance'),
              icon: Icons.palette_outlined,
              label: S.appearance,
              value: switch (model.settings.themeMode) {
                ThemeMode.system => S.themeSystem,
                ThemeMode.light => S.themeLight,
                ThemeMode.dark => S.themeDark,
              },
              onTap: () => _open(context, () => S.appearance, _appearance),
            ),
            _NavRow(
              selected: _shows(_language),
              key: const ValueKey('settings-language'),
              icon: Icons.translate_rounded,
              label: S.languageLabel,
              value: model.settings.language == null
                  ? S.languageSystem
                  : S.languageName(model.settings.language!),
              onTap: () => _open(context, () => S.languageLabel, _language),
            ),
            // Only where the device can tell the person of the chat while the app is away
            if (model.room.notificationInfo.supported)
              _NavRow(
                selected: _shows(_notices),
                key: const ValueKey('settings-notices'),
                icon: Icons.notifications_none_rounded,
                label: S.notices,
                value: model.room.notificationInfo.enabled
                    ? S.noticesOn
                    : S.noticesOff,
                onTap: () => _open(context, () => S.notices, _notices),
              ),
          ],
        ),
      ),
      ListenableBuilder(
        listenable: model.room,
        builder: (context, _) => _Group(
          children: [
            _NavRow(
              selected: _shows(_playback),
              key: const ValueKey('settings-playback'),
              icon: Icons.play_circle_outline_rounded,
              label: S.playback,
              value: kIsWeb
                  ? null
                  : switch (model.room.audioQuality) {
                      AudioQuality.low => S.audioQualityLow,
                      AudioQuality.normal => S.audioQualityNormal,
                      AudioQuality.high => S.audioQualityHigh,
                      AudioQuality.max => S.audioQualityMax,
                    },
              onTap: () => _open(context, () => S.playback, _playback),
            ),
            _NavRow(
              selected: _shows(_suggestions),
              key: const ValueKey('settings-suggestions'),
              icon: Icons.auto_awesome_outlined,
              label: S.suggestionsTitle,
              onTap: () =>
                  _open(context, () => S.suggestionsTitle, _suggestions),
            ),
          ],
        ),
      ),
      _Group(
        children: [
          _StorageRow(
            selected: _shows(_storage),
            library: model.library,
            onTap: () => _open(context, () => S.storage, _storage),
          ),
          // The web build cannot save or read a backup file, only sync
          if (!kIsWeb || _canSync(model))
            ListenableBuilder(
              listenable: model.sync ?? model.room,
              builder: (context, _) => _NavRow(
                selected: _shows(_backup),
                key: const ValueKey('settings-backup'),
                icon: Icons.backup_outlined,
                label: _canSync(model) ? S.syncTitle : S.backup,
                value: _canSync(model)
                    ? (model.sync!.enabled ? S.noticesOn : S.noticesOff)
                    : null,
                onTap: () => _open(context, () => _canSync(model) ? S.syncTitle : S.backup, _backup),
              ),
            ),
        ],
      ),
      ListenableBuilder(
        listenable: model.update,
        builder: (context, _) {
          final info = model.update.info;
          return _Group(
            children: [
              // The phone that has the server built in can set another one up; a browser shares a link to itself
              if (kIsWeb || Platform.isAndroid)
                _NavRow(
                  key: const ValueKey('settings-setup-another'),
                  icon: Icons.qr_code_2_rounded,
                  label: kIsWeb ? S.setupAnotherWeb : S.setupAnother,
                  onTap: () => showSetupLinkDialog(context, model.room),
                ),
              // iOS installs updates by itself: they come from SideStore, not from the app; a web page is always the
              // newest
              if (!kIsWeb && !Platform.isIOS)
                _NavRow(
                  selected: _shows(_updates),
                  key: const ValueKey('settings-updates'),
                  icon: Icons.system_update_outlined,
                  label: S.updates,
                  value: info.hasUpdate ? info.version : info.installed,
                  onTap: () => _open(context, () => S.updates, _updates),
                ),
              // What changed in each version: it is in the app, so it reads the same on every platform
              _NavRow(
                selected: _shows(_releaseNotes),
                key: const ValueKey('settings-release-notes'),
                icon: CupertinoIcons.clock,
                label: S.releaseNotes,
                onTap: () =>
                    _open(context, () => S.releaseNotes, _releaseNotes),
              ),
            ],
          );
        },
      ),
      // What only someone who knows the app well needs: the server, scrobbling and the log, one page away
      _Group(
        children: [
          _NavRow(
            selected: _shows(_advanced),
            key: const ValueKey('settings-advanced'),
            icon: Icons.tune_rounded,
            label: S.advanced,
            onTap: () => _open(context, () => S.advanced, _advanced),
          ),
        ],
      ),
      const _VersionLabel(),
    ];
  }

  /// [title] is a function so that the page can change its words when the language does.
  void _open(
    BuildContext context,
    String Function() title,
    List<Widget> Function(BuildContext context, AppModel model) children,
  ) {
    if (_wide) {
      setState(() => _topic = (title, children));
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => _SubPage(
          title: title(),
          children: children(context, AppScope.of(context)),
        ),
      ),
    );
  }

  static List<Widget> _appearance(BuildContext context, AppModel model) => [
    // No panel behind it: the bar is glass of its own
    ListenableBuilder(
          listenable: model.settings,
          builder: (context, _) => Padding(
            padding: const EdgeInsets.only(bottom: 22),
            child: GlassSegmented<ThemeMode>(
              segments: [
                for (final (mode, label) in [
                  (ThemeMode.system, S.themeSystem),
                  (ThemeMode.light, S.themeLight),
                  (ThemeMode.dark, S.themeDark),
                ])
                  ButtonSegment(
                    value: mode,
                    label: FittedBox(
                      key: ValueKey('theme-${mode.name}'),
                      fit: BoxFit.scaleDown,
                      child: Text(label, maxLines: 1),
                    ),
                  ),
              ],
              selected: {model.settings.themeMode},
              onSelectionChanged: (s) => model.settings.themeMode = s.first,
            ),
          ),
        ),
    _Group(
      title: S.playerStyle,
      footer: S.playerStyleHelp,
      children: [
        _Bare(child: ValueListenableBuilder<PlayerStyle>(
          valueListenable: model.settings.playerStyleListenable,
          builder: (context, chosen, _) => _Tiles(
            children: [
              for (final (style, label, about) in [
                (
                  PlayerStyle.spotify,
                  S.playerStyleSpotify,
                  S.playerStyleSpotifyAbout,
                ),
                (
                  PlayerStyle.appleMusic,
                  S.playerStyleAppleMusic,
                  S.playerStyleAppleMusicAbout,
                ),
              ])
                _Row(
                  key: ValueKey('player-style-${style.name}'),
                  label: label,
                  subtitle: about,
                  trailing: chosen == style
                      ? Icon(
                          CupertinoIcons.checkmark,
                          color: context.palette.primary,
                        )
                      : null,
                  onTap: () => model.settings.playerStyle = style,
                ),
            ],
          ),
        )),
      ],
    ),
    _Group(
      title: S.accentColor,
      footer: S.accentHelp,
      children: [
        ListenableBuilder(
          listenable: model.settings,
          builder: (context, _) => _AccentSwatches(settings: model.settings),
        ),
      ],
    ),
    _Group(
      title: S.glassTitle,
      footer: S.glassSwitchHelp,
      children: [
        ValueListenableBuilder<bool>(
          valueListenable: GlassConfig.liquid,
          builder: (context, liquid, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Material(
                type: MaterialType.transparency,
                child: GlassSwitchTile(
                  key: const ValueKey('liquid-switch'),
                  title: Text(S.glassSwitch),
                  value: liquid,
                  onChanged: (on) => model.settings.liquidGlass = on,
                ),
              ),
              if (liquid) _GlassTint(settings: model.settings),
            ],
          ),
        ),
      ],
    ),
    _Group(
      title: S.effectsTitle,
      footer: S.effectsHelp,
      children: [
        _Bare(child: ValueListenableBuilder<EffectsLevel>(
          valueListenable: Calm.level,
          builder: (context, chosen, _) => _Tiles(
            children: [
              for (final (level, label, about) in [
                (EffectsLevel.full, S.effectsFull, S.effectsFullAbout),
                (EffectsLevel.light, S.effectsLight, S.effectsLightAbout),
                (EffectsLevel.minimal, S.effectsMinimal, S.effectsMinimalAbout),
              ])
                _Row(
                  key: ValueKey('effects-${level.name}'),
                  label: label,
                  subtitle: about,
                  trailing: chosen == level
                      ? Icon(
                          CupertinoIcons.checkmark,
                          color: context.palette.primary,
                        )
                      : null,
                  onTap: () => model.settings.effects = level,
                ),
            ],
          ),
        )),
      ],
    ),
    // An iPhone is never a TV: there is no Apple TV build, so nothing to choose
    if (kIsWeb || defaultTargetPlatform == TargetPlatform.android)
      _Group(
        title: S.tvLayout,
        footer: S.tvLayoutHelp,
        children: [
          _Bare(child: ListenableBuilder(
            listenable: model.settings,
            builder: (context, _) => _Tiles(
              children: [
                for (final (mode, label) in [
                  (TvMode.auto, S.tvAuto),
                  (TvMode.on, S.tvOn),
                  (TvMode.off, S.tvOff),
                ])
                  _Row(
                    key: ValueKey('tv-${mode.name}'),
                    label: label,
                    trailing: model.settings.tvMode == mode
                        ? Icon(
                            CupertinoIcons.checkmark,
                            color: context.palette.primary,
                          )
                        : null,
                    onTap: () => model.settings.tvMode = mode,
                  ),
              ],
            ),
          )),
        ],
      ),
  ];

  static List<Widget> _language(BuildContext context, AppModel model) => [
    _Group(
      footer: S.languageHelp,
      children: [
        _Bare(child: ListenableBuilder(
          listenable: model.settings,
          builder: (context, _) => _Tiles(
            children: [
              for (final code in [null, ...S.languages])
                _Row(
                  key: ValueKey('language-${code ?? 'system'}'),
                  label: code == null ? S.languageSystem : S.languageName(code),
                  trailing: model.settings.language == code
                      ? Icon(
                          CupertinoIcons.checkmark,
                          color: context.palette.primary,
                        )
                      : null,
                  onTap: () => model.settings.language = code,
                ),
            ],
          ),
        )),
      ],
    ),
  ];

  /// What the person told the suggestions, and what was blocked from them, to be let back one by one; what the
  /// listening says about the person is a page away, being something to look at rather than to set.
  static List<Widget> _suggestions(BuildContext context, AppModel model) => [
    _Group(
      children: [
        _NavRow(
          key: const ValueKey('settings-taste'),
          icon: Icons.person_search_outlined,
          label: S.tasteHeading,
          onTap: () => _push(context, S.tasteHeading, _taste(context, model)),
        ),
      ],
    ),
    _Group(
      title: S.discoveryHeading,
      footer: S.discoveryHelp,
      children: [
        ListenableBuilder(
          listenable: model.room,
          builder: (context, _) => Padding(
            padding: const EdgeInsets.all(12),
            child: GlassSegmented<String>(
              segments: [
                for (final (level, label) in [
                  ('familiar', S.discoveryFamiliar),
                  ('auto', S.discoveryAuto),
                  ('new', S.discoveryNew),
                ])
                  ButtonSegment(
                    value: level,
                    label: FittedBox(
                      key: ValueKey('discovery-$level'),
                      fit: BoxFit.scaleDown,
                      child: Text(label, maxLines: 1),
                    ),
                  ),
              ],
              selected: {model.room.autoplayDiscovery},
              onSelectionChanged: (s) => model.room.setAutoplayDiscovery(s.first),
            ),
          ),
        ),
      ],
    ),
    _Group(
      footer: S.shareTasteHelp,
      children: [
        ListenableBuilder(
          listenable: model.room,
          builder: (context, _) => Material(
            type: MaterialType.transparency,
            child: GlassSwitchTile(
              key: const ValueKey('share-taste-switch'),
              title: Text(S.shareTaste),
              value: model.room.shareTaste,
              onChanged: model.room.setShareTaste,
            ),
          ),
        ),
      ],
    ),
    ListenableBuilder(
      listenable: model.library,
      builder: (context, _) => _marksGroup(context, model.library),
    ),
    _Group(
      title: S.blockedHeading,
      footer: S.blockedHelp,
      children: [
        ListenableBuilder(
          listenable: model.library,
          builder: (context, _) {
            final blocked = model.library.blocked;
            if (blocked.isEmpty) {
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  S.blockedNone,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: context.palette.textSecondary),
                ),
              );
            }
            return Column(
              children: [
                for (final item in blocked)
                  _Row(
                    key: ValueKey('blocked-${item.kind}-${item.key}'),
                    label: item.label,
                    leading: Icon(
                      item.isArtist
                          ? Icons.person_off_outlined
                          : Icons.music_off_outlined,
                      color: context.palette.primary,
                    ),
                    trailing: Icon(
                      CupertinoIcons.xmark,
                      color: context.palette.textTertiary,
                    ),
                    onTap: () => model.library.unblock(item),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  ];

  /// The artists the person listens to most, the mixes they make, and how often suggestions are skipped.
  static List<Widget> _taste(BuildContext context, AppModel model) => [
    ListenableBuilder(
      listenable: model.library,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: _tasteGroups(context, model.library),
      ),
    ),
    ListenableBuilder(
      listenable: model.library,
      builder: (context, _) => _Group(
        title: S.tasteStatsHeading,
        footer: S.tasteStatsHelp,
        children: [_TasteStats(stats: model.library.tasteProfile.stats)],
      ),
    ),
  ];

  static List<Widget> _notices(BuildContext context, AppModel model) => [
    ListenableBuilder(
      listenable: Listenable.merge([model.room, ?model.library.recapReminder]),
      builder: (context, _) {
        final info = model.room.notificationInfo;
        final blocked = info.permission == NoticePermission.denied;
        final reminder = model.library.recapReminder;
        return Column(
          children: [
            _Group(
              footer: info.needsInstall
                  ? S.noticesNeedInstall
                  : blocked
                  ? S.noticesDenied
                  : S.noticesSwitchHelp,
              more: info.needsInstall || blocked ? null : S.noticesSwitchMore,
              children: [
                Material(
                  type: MaterialType.transparency,
                  child: GlassSwitchTile(
                    key: const ValueKey('notices-switch'),
                    title: Text(S.noticesSwitch),
                    value: info.enabled,
                    onChanged: info.needsInstall || blocked
                        ? null
                        : model.room.setNotifications,
                  ),
                ),
              ],
            ),
            // Where the phone can plan a notice for a day to come, and not on a TV, which shows none
            if (reminder != null && info.recapSupported && !HomeShell.isTv(context))
              _RecapReminderGroup(reminder: reminder, info: info),
            if (info.enabled)
              _Group(
                footer: S.noticesPreviewHelp,
                children: [
                  Material(
                    type: MaterialType.transparency,
                    child: GlassSwitchTile(
                      key: const ValueKey('notices-preview'),
                      title: Text(S.noticesPreview),
                      value: info.preview,
                      onChanged: model.room.setNotificationPreview,
                    ),
                  ),
                ],
              ),
          ],
        );
      },
    ),
  ];

  /// The artists the person listens to most, and the groups of them they play together.
  static List<Widget> _tasteGroups(
    BuildContext context,
    LibraryController library,
  ) {
    final profile = library.tasteProfile;
    final artists = profile.artists.where((a) => a.score > 0).toList();
    final quiet = {
      for (final m in profile.marksOf(TasteMarks.quietArtist)) m.key,
    };
    final clusters = clusterTaste(
      listens: library.listens,
      weights: {for (final a in artists) a.key: a.score},
    );
    final labels = {for (final a in artists) a.key: a.label};
    return [
      // The page is called this already, so the group has no title of its own
      _Group(
        footer: artists.isEmpty ? null : S.tasteHelp,
        children: [
          if (artists.isEmpty)
            Padding(
              key: const ValueKey('taste-none'),
              padding: const EdgeInsets.all(16),
              child: Text(
                S.tasteNone,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: context.palette.textSecondary),
              ),
            )
          else ...[
            // What the two buttons at the end of each row are, said once where they are met
            const _TasteLegend(),
            for (final artist in artists.take(8))
              _TasteArtistRow(
                key: ValueKey('taste-artist-${artist.key}'),
                artist: artist,
                share: artist.score / artists.first.score,
                quiet: quiet.contains(artist.key),
                onQuiet: () => library.setTasteMark(
                  TasteMarks.quietArtist,
                  artist.key,
                  artist.label,
                  on: !quiet.contains(artist.key),
                ),
                onBlock: () => library.block(
                  Track(videoId: '', title: '', artist: artist.label, durMs: 0),
                  artistOnly: true,
                ),
              ),
          ],
        ],
      ),
      if (clusters.isNotEmpty)
        _Group(
          title: S.tasteClustersHeading,
          footer: S.tasteClustersHelp,
          children: [
            for (final (i, cluster) in clusters.indexed)
              SizedBox(
                key: ValueKey('taste-cluster-$i'),
                width: double.infinity,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        S.dailyMix(i + 1),
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                              for (final key in cluster.artists.take(3))
                                labels[key] ?? key,
                            ].join(', ') +
                            (cluster.artists.length > 3 ? '…' : ''),
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(color: context.palette.textSecondary),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
    ];
  }

  /// What the person told the taste (artists to hear less of, songs not to count, starter songs), to be taken off.
  static Widget _marksGroup(BuildContext context, LibraryController library) {
    final marks = [
      for (final kind in [
        TasteMarks.quietArtist,
        TasteMarks.quietSong,
        TasteMarks.starter,
      ])
        ...library.tasteProfile.marksOf(kind),
    ];
    if (marks.isEmpty) return const SizedBox.shrink();
    final p = context.palette;
    return _Group(
      title: S.tasteMarksHeading,
      footer: S.tasteMarksHelp,
      children: [
        for (final mark in marks)
          _Row(
            key: ValueKey('mark-${mark.kind}-${mark.key}'),
            label: switch (mark.kind) {
              TasteMarks.starter =>
                TasteMarks.starterTrack(mark.label)?.title ?? mark.key,
              _ => mark.label,
            },
            value: switch (mark.kind) {
              TasteMarks.quietArtist => S.tasteMarkArtist,
              TasteMarks.quietSong => S.tasteMarkSong,
              _ => TasteMarks.starterTrack(mark.label)?.artist,
            },
            leading: Icon(switch (mark.kind) {
              TasteMarks.quietArtist => Icons.person_off_outlined,
              TasteMarks.quietSong => Icons.visibility_off_outlined,
              _ => CupertinoIcons.star,
            }, color: p.primary),
            trailing: Icon(CupertinoIcons.xmark, color: p.textTertiary),
            onTap: () => library.setTasteMark(
              mark.kind,
              mark.key,
              mark.label,
              on: false,
            ),
          ),
      ],
    );
  }

  static List<Widget> _playback(BuildContext context, AppModel model) => [
    _Group(
      title: S.autoplay,
      footer: S.autoplayHelp,
      children: [
        ListenableBuilder(
          listenable: model.room,
          builder: (context, _) => Material(
            type: MaterialType.transparency,
            child: GlassSwitchTile(
              title: Text(S.autoplay),
              value: model.room.autoplay,
              onChanged: model.room.setAutoplay,
            ),
          ),
        ),
      ],
    ),
    // The sound of a browser is YouTube's own, which picks it by itself; the picture is asked for by the size it is laid out at
    if (kIsWeb)
      _Group(
        title: S.soundSection,
        footer: S.webQualityHelp,
        more: '${S.crossfadeHelp} ${S.crossfadeMore}',
        children: [_CrossfadeRow(controller: model.room)],
      )
    else ...[
      _Group(
        title: S.soundSection,
        footer: S.audioQualityHelp,
        more: S.audioQualityMore,
        children: [
          _Bare(child: ListenableBuilder(
            listenable: model.room,
            builder: (context, _) => _Tiles(
              children: [
                for (final (quality, label, rate) in [
                  (AudioQuality.low, S.audioQualityLow, S.audioQualityLowRate),
                  (
                    AudioQuality.normal,
                    S.audioQualityNormal,
                    S.audioQualityNormalRate,
                  ),
                  (
                    AudioQuality.high,
                    S.audioQualityHigh,
                    S.audioQualityHighRate,
                  ),
                  (
                    AudioQuality.max,
                    S.audioQualityMax,
                    defaultTargetPlatform == TargetPlatform.iOS
                        ? S.audioQualityMaxRateIos
                        : S.audioQualityMaxRate,
                  ),
                ])
                  _Row(
                    key: ValueKey('audio-quality-${quality.name}'),
                    label: label,
                    value: rate,
                    fitValue: true,
                    trailing: model.room.audioQuality == quality
                        ? Icon(
                            CupertinoIcons.checkmark,
                            color: context.palette.primary,
                          )
                        : null,
                    onTap: () => model.room.setAudioQuality(quality),
                  ),
              ],
            ),
          )),
        ],
      ),
      // How songs sound next to each other, said under them rather than under the qualities
      _Group(
        footer: S.crossfadeHelp,
        more: '${S.crossfadeMore}\n\n${S.normalizeVolumeHelp}',
        children: [
          // A browser plays through YouTube's own player, which evens songs out by itself and cannot be told not to
          ListenableBuilder(
            listenable: model.room,
            builder: (context, _) => Material(
              type: MaterialType.transparency,
              child: GlassSwitchTile(
                key: const ValueKey('normalize-volume-switch'),
                title: Text(S.normalizeVolume),
                subtitle: Text(S.normalizeVolumeShort),
                value: model.room.normalizeVolume,
                onChanged: model.room.setNormalizeVolume,
              ),
            ),
          ),
          _CrossfadeRow(controller: model.room),
        ],
      ),
    ],
    _Group(
      title: S.videoSection,
      footer: kIsWeb ? S.videoQualityHelpWeb : S.videoQualityHelp,
      more: kIsWeb ? null : S.videoQualityMore,
      children: [
        ListenableBuilder(
          listenable: model.room,
          builder: (context, _) => Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SettingQualityChips(
                  snapshot: model.room.snapshot,
                  onPick: model.room.setVideoQuality,
                ),
                // A phone that plays no more than 1080p, or 1440p: said, rather than leaving the missing heights to be wondered about
                if (!kIsWeb && model.room.snapshot.videoHeightMax < 2160)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      S.videoLimitDevice(model.room.snapshot.videoHeightMax),
                      key: const ValueKey('quality-device-limit'),
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: context.palette.textSecondary),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
    // Rarely changed: the equalizer (a browser has none) and the timing of this device in a room
    _Group(
      title: S.advanced,
      footer: kIsWeb ? S.latencyTrimHelpWeb : S.latencyTrimHelp,
      children: [
        if (!kIsWeb)
          ListenableBuilder(
            listenable: model.room,
            builder: (context, _) => _NavRow(
              key: const ValueKey('settings-equalizer'),
              icon: Icons.equalizer_rounded,
              label: S.equalizer,
              value: S.eqPreset(model.room.equalizer.preset),
              onTap: () => _push(
                context,
                S.equalizer,
                [_EqualizerPanel(controller: model.room)],
              ),
            ),
          ),
        _TrimRow(controller: model.room),
      ],
    ),
  ];

  static List<Widget> _storage(BuildContext context, AppModel model) => [
    kIsWeb
        ? const _BrowserStorageGroup()
        : _StorageGroup(library: model.library),
    _RecapGroup(library: model.library, settings: model.settings),
  ];

  /// The server is known, and there is an engine to sync with it.
  static bool _canSync(AppModel model) => model.sync != null && model.room.profile.configured;

  static List<Widget> _backup(BuildContext context, AppModel model) => [
    const LibraryLostNotice(),
    if (_canSync(model)) _SyncGroup(sync: model.sync!, account: model.account),
    if (!kIsWeb) _BackupGroup(library: model.library),
  ];

  /// The account: who is signed in, what the server keeps for them, and how to leave. Signing in is not on the web yet
  /// (docs/systems/web.md): its button is drawn by Google's own script.
  static List<Widget> _account(BuildContext context, AppModel model) => [
    if (model.account != null) _AccountGroup(account: model.account!, sync: model.sync, model: model),
  ];

  static List<Widget> _scrobble(BuildContext context, AppModel model) => [
    _ScrobbleGroup(room: model.room, service: ScrobbleServices.listenBrainz),
    // Last.fm is signed by the room server, so it needs one, and its key: a build without them has no row that does nothing
    if (model.room.profile.configured && model.room.profile.hasKey)
      _ScrobbleGroup(room: model.room, service: ScrobbleServices.lastFm),
  ];

  static List<Widget> _server(BuildContext context, AppModel model) => [
    _ServerGroup(room: model.room),
  ];

  static List<Widget> _updates(BuildContext context, AppModel model) => [
    _UpdateGroup(update: model.update),
  ];

  /// Opens a page of its own over the settings, from inside a topic.
  static void _push(BuildContext context, String title, List<Widget> children) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => _SubPage(title: title, children: children),
        ),
      );

  static List<Widget> _advanced(BuildContext context, AppModel model) => [
    _Group(
      children: [
        _NavRow(
          key: const ValueKey('settings-scrobble'),
          icon: Icons.podcasts_rounded,
          label: S.scrobbleTitle,
          onTap: () => _push(context, S.scrobbleTitle, _scrobble(context, model)),
        ),
      ],
    ),
    // The server is set by the person on iOS and in a browser; on Android it is built into the app, and only the build
    // for the public (a GitHub release) has no key and asks for one here
    if (kIsWeb || Platform.isIOS || !model.room.profile.configured)
      _Group(
        children: [
          _NavRow(
            key: const ValueKey('settings-server'),
            icon: Icons.dns_outlined,
            label: S.serverSection,
            onTap: () => _push(context, S.serverSection, _server(context, model)),
          ),
        ],
      ),
    _Group(
      footer: S.diagnosticsHelp,
      children: [
        _NavRow(
          key: const ValueKey('settings-log'),
          icon: Icons.fact_check_rounded,
          label: S.logTitle,
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const LogPage())),
        ),
        // Android has the server built in, so it has no Server page to check it from
        if (!kIsWeb && Platform.isAndroid)
          _Row(
            key: const ValueKey('server-check'),
            label: S.checkConnectionRow,
            leading: Icon(
              Icons.network_check_rounded,
              color: context.palette.primary,
            ),
            onTap: () => _showServerCheck(context, model.room),
          ),
      ],
    ),
  ];

  static List<Widget> _releaseNotes(BuildContext context, AppModel model) => [
    // The versions this phone has not got are only known from the server, so what the update says of them goes on top
    ListenableBuilder(
      listenable: model.update,
      builder: (context, _) =>
          ReleaseHistoryList(upcoming: model.update.info.upcoming),
    ),
  ];
}

/// The version of the app in small print at the foot of the list, the same on both platforms.
class _VersionLabel extends StatefulWidget {
  const _VersionLabel();

  @override
  State<_VersionLabel> createState() => _VersionLabelState();
}

class _VersionLabelState extends State<_VersionLabel> {
  late final Future<PackageInfo> _info = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) => FutureBuilder<PackageInfo>(
    future: _info,
    builder: (context, async) {
      final info = async.data;
      if (info == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          'Sapoche ${info.version} (${info.buildNumber})',
          key: const ValueKey('settings-version'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: context.palette.textTertiary),
        ),
      );
    },
  );
}

/// One service the songs this phone plays are sent to. ListenBrainz: pasting the token of the account connects it. Last.fm:
/// the person allows Sapoche on its page (no password is typed here) and comes back. From then on the songs are sent.
class _ScrobbleGroup extends StatefulWidget {
  const _ScrobbleGroup({required this.room, required this.service});

  final RoomController room;

  /// One of [ScrobbleServices].
  final String service;

  @override
  State<_ScrobbleGroup> createState() => _ScrobbleGroupState();
}

class _ScrobbleGroupState extends State<_ScrobbleGroup>
    with WidgetsBindingObserver {
  ScrobbleState _state = const ScrobbleState();
  Timer? _refresh;

  /// The token has gone to the service and the answer has not come back: on a slow network that takes a while.
  bool _connecting = false;

  /// Last.fm: the token the person is allowing on its page. Kept here only, never stored: it lives for an hour.
  String? _allowing;

  bool get _lastFm => widget.service == ScrobbleServices.lastFm;

  /// What this group's rows are called, so that the two groups of the page do not share keys.
  String get _key => _lastFm ? 'lastfm' : 'scrobble';

  String get _name => _lastFm ? S.lastFmName : S.scrobbleTitleListenBrainz;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    // The listens waiting to be sent go down while the page is open
    _refresh = Timer.periodic(const Duration(seconds: 5), (_) => _load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refresh?.cancel();
    super.dispose();
  }

  /// Back from the page of Last.fm: the person has most likely allowed it, so the session is asked for without another tap.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _allowing != null && !_connecting) {
      _finishLastFm();
    }
  }

  Future<void> _load() async {
    final state = await widget.room.scrobbleState(widget.service);
    if (mounted) setState(() => _state = state);
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(GlassSnackBar(content: Text(text)));

  Future<void> _connect() async {
    final token = await showTextDialog(
      context,
      title: S.scrobbleEnterToken,
      hint: S.scrobbleTokenHint,
      maxLength: 80,
      capitalization: TextCapitalization.none,
    );
    if (token == null || token.trim().isEmpty || _connecting) return;
    setState(() => _connecting = true);
    final state = await widget.room.scrobbleConnect(widget.service, token);
    if (!mounted) return;
    setState(() {
      _state = state;
      _connecting = false;
    });
    _say(switch (state.result) {
      'ok' => S.scrobbleConnectedAs(state.user ?? ''),
      'invalid' => S.scrobbleBadToken,
      _ => S.scrobbleOffline,
    });
  }

  /// Last.fm: asks for a token, opens the page where it is allowed, and waits for the person to come back.
  Future<void> _beginLastFm() async {
    if (_connecting) return;
    setState(() => _connecting = true);
    final begin = await widget.room.lastfmBegin();
    if (!mounted) return;
    final token = begin.token;
    final url = begin.url;
    if (token == null || url == null) {
      setState(() => _connecting = false);
      _say(begin.result == 'unavailable' ? S.lastFmUnavailable : S.lastFmOffline);
      return;
    }
    setState(() {
      _allowing = token;
      _connecting = false;
    });
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } on Object {
      // No browser to open it: said below, like a page that did not open
    }
    if (!opened && mounted) {
      setState(() => _allowing = null);
      _say(S.lastFmCannotOpen);
    }
  }

  Future<void> _finishLastFm() async {
    final token = _allowing;
    if (token == null || _connecting) return;
    setState(() => _connecting = true);
    final state = await widget.room.scrobbleConnect(widget.service, token);
    if (!mounted) return;
    setState(() {
      _state = state;
      _connecting = false;
      // Not allowed yet, or no network: the same token still works; any other answer ends it
      if (state.result != 'pending' && state.result != 'offline') {
        _allowing = null;
      }
    });
    _say(switch (state.result) {
      'ok' => S.scrobbleConnectedAs(state.user ?? ''),
      'pending' => S.lastFmNotAllowedYet,
      'invalid' => S.lastFmExpired,
      _ => S.lastFmOffline,
    });
  }

  Future<void> _disconnect() async {
    if (_state.pending > 0) {
      final ok = await showGlassDialog<bool>(
        context: context,
        builder: (context) => GlassAlertDialog.asking(
          S.scrobbleDisconnectQuestion(_state.pending),
          title: S.scrobbleDisconnect,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(S.cancel),
            ),
            DestructiveAction(child: TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(S.scrobbleDisconnect),
            )),
          ],
        ),
      );
      if (ok != true) return;
    }
    final state = await widget.room.scrobbleDisconnect(widget.service);
    if (mounted) setState(() => _state = state);
  }

  Future<void> _setNowPlaying(bool on) async {
    setState(
      () => _state = ScrobbleState(
        connected: _state.connected,
        user: _state.user,
        nowPlaying: on,
        pending: _state.pending,
        reconnect: _state.reconnect,
      ),
    );
    final state = await widget.room.scrobbleNowPlaying(widget.service, on);
    if (mounted) setState(() => _state = state);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final busy = const SizedBox.square(
      dimension: 18,
      child: Spinner(),
    );
    final icon = _connecting
        ? busy
        : Icon(CupertinoIcons.pencil, size: 18, color: p.textSecondary);
    if (!_state.connected) {
      return _Group(
        title: _name,
        footer: _lastFm ? S.lastFmHelp : S.scrobbleHelp,
        more: _lastFm ? S.lastFmMore : S.scrobbleMore,
        children: _lastFm ? _lastFmSteps(p, busy) : _listenBrainzSteps(p, icon),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Group(
          title: _name,
          footer: _state.reconnect
              ? (_lastFm ? S.lastFmReconnect : S.scrobbleReconnect)
              : null,
          children: [
            _Row(
              key: ValueKey('$_key-user'),
              label: _name,
              value: _state.user,
              leading: Icon(
                _state.reconnect
                    ? CupertinoIcons.exclamationmark_circle
                    : Icons.check_circle_outline_rounded,
                color: _state.reconnect ? p.error : p.primary,
              ),
              trailing: _state.reconnect ? icon : null,
              onTap: _state.reconnect && !_connecting
                  ? (_lastFm ? _beginLastFm : _connect)
                  : null,
            ),
            if (_state.pending > 0)
              _Row(
                key: ValueKey('$_key-pending'),
                label: S.scrobblePending(_state.pending),
              ),
            _Row(
              key: ValueKey('$_key-disconnect'),
              label: S.scrobbleDisconnect,
              onTap: _disconnect,
            ),
          ],
        ),
        _Group(
          footer: _lastFm ? S.lastFmNowPlayingHelp : S.scrobbleNowPlayingHelp,
          children: [
            Material(
              type: MaterialType.transparency,
              child: GlassSwitchTile(
                key: ValueKey('$_key-now-playing'),
                title: Text(S.scrobbleNowPlaying),
                value: _state.nowPlaying,
                onChanged: _setNowPlaying,
              ),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _listenBrainzSteps(Palette p, Widget icon) => [
    _Row(
      key: const ValueKey('scrobble-get-token'),
      label: S.scrobbleGetToken,
      trailing: Icon(
        CupertinoIcons.arrow_up_right_square,
        size: 18,
        color: p.textSecondary,
      ),
      onTap: () => launchUrl(
        Uri.parse('https://listenbrainz.org/settings/'),
        mode: LaunchMode.externalApplication,
      ),
    ),
    _Row(
      key: const ValueKey('scrobble-paste'),
      label: S.scrobbleEnterToken,
      value: _connecting ? S.scrobbleConnecting : S.scrobbleNotConnected,
      trailing: icon,
      onTap: _connecting ? null : _connect,
    ),
  ];

  /// Before the page is opened, one row; after, the person says they allowed it (or gives up).
  List<Widget> _lastFmSteps(Palette p, Widget busy) => _allowing == null
      ? [
          _Row(
            key: const ValueKey('lastfm-connect'),
            label: S.lastFmConnect,
            value: _connecting ? S.scrobbleConnecting : S.scrobbleNotConnected,
            trailing: _connecting
                ? busy
                : Icon(
                    CupertinoIcons.arrow_up_right_square,
                    size: 18,
                    color: p.textSecondary,
                  ),
            onTap: _connecting ? null : _beginLastFm,
          ),
        ]
      : [
          _Row(
            key: const ValueKey('lastfm-allowed'),
            label: S.lastFmAllowed,
            value: _connecting ? S.scrobbleConnecting : S.lastFmWaiting,
            trailing: _connecting
                ? busy
                : Icon(
                    CupertinoIcons.checkmark,
                    size: 18,
                    color: p.textSecondary,
                  ),
            onTap: _connecting ? null : _finishLastFm,
          ),
          _Row(
            key: const ValueKey('lastfm-cancel'),
            label: S.cancel,
            onTap: _connecting ? null : () => setState(() => _allowing = null),
          ),
        ];
}

/// Where the room server is and the key it asks for, for the phones that are not built with them.
class _ServerGroup extends StatelessWidget {
  const _ServerGroup({required this.room});

  final RoomController room;

  Future<void> _edit(BuildContext context, {required bool key}) async {
    final value = await showTextDialog(
      context,
      title: key ? S.serverKey : S.serverAddress,
      hint: key ? S.serverKey : 'https://…',
      initial: key ? '' : room.profile.server,
      maxLength: 200,
      capitalization: TextCapitalization.none,
    );
    if (value == null || (key && value.isEmpty)) return;
    await (key ? room.configure(key: value) : room.configure(server: value));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: room,
      builder: (context, _) => _Group(
        footer: kIsWeb ? S.serverHelpWeb : S.serverHelp,
        children: [
          // An Android build has its server built in: only its key is asked for
          if (kIsWeb || Platform.isIOS)
            _Row(
              key: const ValueKey('server-address'),
              label: S.serverAddress,
              value: room.profile.server,
              trailing: Icon(
                CupertinoIcons.pencil,
                size: 18,
                color: context.palette.textSecondary,
              ),
              onTap: () => _edit(context, key: false),
            ),
          _Row(
            key: const ValueKey('server-key'),
            label: S.serverKey,
            value: room.profile.hasKey ? S.serverKeySet : S.serverKeyNotSet,
            trailing: Icon(
              CupertinoIcons.pencil,
              size: 18,
              color: context.palette.textSecondary,
            ),
            onTap: () => _edit(context, key: true),
          ),
          _Row(
            key: const ValueKey('server-paste'),
            label: S.setupPaste,
            onTap: () => _paste(context),
          ),
          _Row(
            key: const ValueKey('server-check'),
            label: S.checkConnectionRow,
            onTap: () => _showServerCheck(context, room),
          ),
        ],
      ),
    );
  }

  /// Takes the server and key from a setup link that was copied, e.g. one sent from the other phone.
  Future<void> _paste(BuildContext context) async {
    final text = await pastedSetupLink(context);
    if (text == null || !context.mounted) return;
    final link = SetupLink.parse(text);
    if (link == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(GlassSnackBar(content: Text(S.setupBad)));
      return;
    }
    await askToUseSetup(context, room, link);
  }
}

/// Asks the server three things and says what it answered: whether it is there, whether it takes the key, and whether
/// it is new enough for this app.
Future<void> _showServerCheck(BuildContext context, RoomController room) async {
  final result = room.checkServer();
  await showGlassDialog<void>(
    context: context,
    builder: (context) => FutureBuilder<ServerCheck>(
      future: result,
      builder: (context, snapshot) {
        final check = snapshot.data;
        final p = context.palette;
        Widget line(bool? ok, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                ok == null
                    ? Icons.help_outline_rounded
                    : ok
                    ? CupertinoIcons.checkmark_circle_fill
                    : Icons.cancel_rounded,
                size: 20,
                color: ok == null
                    ? p.textTertiary
                    : ok
                    ? p.success
                    : p.error,
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(text)),
            ],
          ),
        );
        final protocol = check?.protocol;
        return GlassAlertDialog(
          title: Text(S.checkConnectionRow),
          content: check == null
              ? Row(
                  children: [
                    const SizedBox.square(
                      dimension: 20,
                      child: Spinner(),
                    ),
                    const SizedBox(width: 14),
                    Text(S.checkingConnection),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    line(
                      check.reachable,
                      check.reachable
                          ? S.checkServerReached
                          : S.checkServerUnreachable,
                    ),
                    if (check.reachable) ...[
                      line(
                        check.keyAccepted,
                        check.keyAccepted == null
                            ? S.checkKeyUnknown
                            : check.keyAccepted!
                            ? S.checkKeyOk
                            : S.checkKeyRefused,
                      ),
                      line(
                        protocol == null
                            ? null
                            : protocol >= serverProtocolNeeded,
                        protocol == null
                            ? S.checkVersionUnknown
                            : protocol >= serverProtocolNeeded
                            ? S.checkVersionOk(protocol)
                            : S.checkVersionOld(protocol, serverProtocolNeeded),
                      ),
                    ],
                  ],
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(S.close),
            ),
          ],
        );
      },
    ),
  );
}

/// The version in use and, when there is a newer one, getting it and installing it.
class _UpdateGroup extends StatelessWidget {
  const _UpdateGroup({required this.update});

  final UpdateController update;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: update,
      builder: (context, _) {
        final info = update.info;
        final version = info.version ?? '';
        final busy =
            info.phase == UpdatePhase.checking ||
            info.phase == UpdatePhase.installing;
        final (
          String message,
          String? action,
          VoidCallback? onAction,
        ) = switch (info.phase) {
          UpdatePhase.available => (
            S.updateAvailable(version),
            S.updateDownload,
            () => downloadUpdate(context, update),
          ),
          UpdatePhase.downloading => (S.updateDownloading, null, null),
          UpdatePhase.ready => (
            S.updateReady(version),
            S.updateInstall,
            () => installUpdate(context, update),
          ),
          UpdatePhase.needsPermission => (
            S.updatePermission,
            S.updateOpenSettings,
            update.allowInstalls,
          ),
          UpdatePhase.checking => (S.updateChecking, null, null),
          UpdatePhase.installing => (S.updateInstalling, null, null),
          UpdatePhase.failed => (
            S.updateError(info.error),
            info.version == null ? S.updateCheck : S.updateTryAgain,
            info.version == null
                ? update.check
                : () => downloadUpdate(context, update),
          ),
          UpdatePhase.upToDate => (
            S.updateUpToDate,
            S.updateCheck,
            update.check,
          ),
          UpdatePhase.idle => (S.updateCheck, S.updateCheck, update.check),
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Group(
              children: [
                _Row(label: S.updateVersion, value: info.installed),
                if (info.phase != UpdatePhase.idle)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (busy) ...[
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: Spinner(),
                              ),
                              const SizedBox(width: 12),
                            ],
                            Expanded(
                              child: Text(message, style: theme.bodyLarge),
                            ),
                          ],
                        ),
                        if (info.phase == UpdatePhase.downloading) ...[
                          const SizedBox(height: 12),
                          LinearProgressIndicator(
                            key: const ValueKey('update-progress'),
                            value: info.progress,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${formatBytes(info.done)} / ${formatBytes(info.size)}',
                            style: theme.bodySmall,
                          ),
                        ] else if (info.size > 0 && info.hasUpdate)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              formatBytes(info.size),
                              style: theme.bodySmall,
                            ),
                          ),
                        if (info.notes != null && info.hasUpdate) ...[
                          const SizedBox(height: 12),
                          Text(
                            S.updateWhatsNew,
                            style: theme.labelLarge?.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          ReleaseNotesText(info.notes!),
                        ],
                      ],
                    ),
                  ),
                if (action != null && !busy)
                  _Row(
                    key: ValueKey('update-action'),
                    label: action,
                    onTap: onAction,
                  ),
                Material(
                  type: MaterialType.transparency,
                  child: GlassSwitchTile(
                    key: const ValueKey('auto-update-switch'),
                    title: Text(S.autoUpdate),
                    subtitle: Text(S.autoUpdateHelp),
                    value: info.autoUpdate,
                    onChanged: update.setAutoUpdate,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// What the songs kept on the phone take, and the settings that go with them.
class _StorageGroup extends StatefulWidget {
  const _StorageGroup({required this.library});

  final LibraryController library;

  @override
  State<_StorageGroup> createState() => _StorageGroupState();
}

class _StorageGroupState extends State<_StorageGroup> {
  StorageInfo _info = const StorageInfo();

  @override
  void initState() {
    super.initState();
    widget.library.addListener(_load);
    // A song finished does not tell the library, only the list of downloads
    widget.library.downloadList.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.library.removeListener(_load);
    widget.library.downloadList.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final info = await widget.library.storage();
    if (info != null && mounted) setState(() => _info = info);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final library = widget.library;
    return _Group(
      footer: S.cacheLimitHelp,
      more: S.cacheLimitMore,
      children: [
        _Row(
          label: S.storageDownloads,
          value:
              '${S.songCount(_info.downloadCount)} · ${formatBytes(_info.downloadBytes)}',
        ),
        _Row(
          label: S.storagePlayed,
          value: '${formatBytes(_info.playBytes)} / ${_info.playLimitMb} MB',
          trailing: TextButton(
            onPressed: _info.playBytes == 0
                ? null
                : () async {
                    await library.clearPlayCache();
                    _load();
                  },
            child: Text(S.clearCache),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Text(S.cacheLimit, style: theme.bodyMedium),
              ),
              GlassSegmented<int>(
                segments: [
                  for (final mb in const [128, 256, 512, 1024])
                    ButtonSegment(
                      value: mb,
                      label: Text(mb == 1024 ? '1 GB' : '$mb MB'),
                    ),
                ],
                selected: {_info.playLimitMb},
                onSelectionChanged: (s) async {
                  await library.setCacheLimit(s.first);
                  _load();
                },
              ),
            ],
          ),
        ),
        Material(
          type: MaterialType.transparency,
          child: GlassSwitchTile(
            title: Text(S.autoDownload),
            subtitle: Text(S.autoDownloadHelp),
            value: _info.autoDownload,
            onChanged: (on) async {
              await library.setAutoDownload(on);
              _load();
            },
          ),
        ),
        // Only for playlists and folders switched on: liked songs keep to Wi-Fi, and a download asked for asks
        Material(
          type: MaterialType.transparency,
          child: GlassSwitchTile(
            title: Text(S.offlineCellular),
            subtitle: Text(S.offlineCellularHelp),
            value: _info.offlineCellular,
            onChanged: (on) async {
              await library.setOfflineCellular(on);
              _load();
            },
          ),
        ),
        // Whether the list of the music on this phone is offered; on its own it is read only when opened
        ListenableBuilder(
          listenable: library,
          builder: (context, _) => Material(
            type: MaterialType.transparency,
            child: GlassSwitchTile(
              key: const ValueKey('local-music-switch'),
              title: Text(S.localMusicSwitch),
              subtitle: Text(S.localMusicSwitchBody),
              value: library.localStatus.enabled,
              onChanged: library.setLocalEnabled,
            ),
          ),
        ),
      ],
    );
  }
}

/// The switch for the listening statistics (Recap) and the way to delete them.
class _RecapGroup extends StatefulWidget {
  const _RecapGroup({required this.library, required this.settings});

  final LibraryController library;
  final AppSettings settings;

  @override
  State<_RecapGroup> createState() => _RecapGroupState();
}

class _RecapGroupState extends State<_RecapGroup> {
  @override
  void initState() {
    super.initState();
    widget.library.loadRecapRecording();
  }

  Future<void> _confirmClear() async {
    final ok = await showGlassDialog<bool>(
      context: context,
      builder: (context) => GlassAlertDialog.asking(
        S.recapClearQuestion,
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(S.cancel)),
          DestructiveAction(child: TextButton(onPressed: () => Navigator.pop(context, true), child: Text(S.delete))),
        ],
      ),
    );
    if (ok == true) await widget.library.clearRecap();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.library,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Group(
          footer: S.recapRecordingHelp,
          children: [
            Material(
              type: MaterialType.transparency,
              child: GlassSwitchTile(
                key: const ValueKey('recap-recording-switch'),
                title: Text(S.recapRecordingTitle),
                value: widget.library.recapRecording,
                onChanged: widget.library.setRecapRecording,
              ),
            ),
            _Row(
              key: const ValueKey('recap-clear'),
              label: S.recapClear,
              leading: Icon(CupertinoIcons.delete, color: context.palette.primary),
              onTap: _confirmClear,
            ),
          ],
        ),
        // Where the Recap can ask MusicBrainz: not where there is nothing to ask with (the tests)
        if (widget.library.recapInfo?.hasArtistLookup ?? false)
          ListenableBuilder(
            listenable: widget.settings,
            builder: (context, _) => _Group(
              footer: S.recapGenresHelp,
              children: [
                Material(
                  type: MaterialType.transparency,
                  child: GlassSwitchTile(
                    key: const ValueKey('recap-genres-switch'),
                    title: Text(S.recapGenresSwitch),
                    value: widget.settings.recapGenres,
                    onChanged: (on) => widget.settings.recapGenres = on,
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// What a browser keeps for the page, in place of the downloads and the played songs that only an app has.
class _BrowserStorageGroup extends StatefulWidget {
  const _BrowserStorageGroup();

  @override
  State<_BrowserStorageGroup> createState() => _BrowserStorageGroupState();
}

class _BrowserStorageGroupState extends State<_BrowserStorageGroup> {
  BrowserStorage? _info;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final info = await browserStorage();
    if (mounted) setState(() => _info = info);
  }

  Future<void> _keep() async {
    final kept = await keepBrowserStorage();
    if (!mounted) return;
    if (!kept) {
      ScaffoldMessenger.of(context)
          .showSnackBar(GlassSnackBar(content: Text(S.browserStorageDenied)));
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return _Group(
      footer: S.browserStorageHelp,
      more: S.browserStorageMore,
      children: [
        if (info != null) ...[
          _Row(
            label: S.browserStorageUsed,
            value: '${formatBytes(info.usage)} / ${formatBytes(info.quota)}',
          ),
          _Row(
            key: const ValueKey('browser-storage-keep'),
            label: info.persistent
                ? S.browserStorageKept
                : S.browserStorageNotKept,
            trailing: info.persistent
                ? null
                : TextButton(
                    onPressed: _keep,
                    child: Text(S.browserStorageKeep),
                  ),
          ),
        ],
      ],
    );
  }
}

/// The person's Google account: signing in puts the library on every device with no code to write down (see `data/account`).
class _AccountGroup extends StatelessWidget {
  const _AccountGroup({required this.account, required this.model, this.sync});

  final AccountController account;
  final AppModel model;

  /// For the recovery code that has to be shown when the server stops holding the key.
  final SyncController? sync;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([account, model.settings, model.room]),
    builder: (context, _) {
      final p = context.palette;
      final theme = Theme.of(context).textTheme;
      if (!account.signedIn) {
        // The card at the top is where a guest signs in; this page is only reached by a link to it
        return _Group(
          footer: S.accountOffHelp,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: SignInControl(
                key: const ValueKey('account-sign-in-page'),
                account: account,
                onPressed: () => signInWithGoogle(context, account),
              ),
            ),
          ],
        );
      }
      final name = model.room.snapshot.me?.name ?? model.room.profile.name ?? '';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 18),
            child: Row(
              children: [
                const AccountAvatar(size: 64),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        key: const ValueKey('account-who'),
                        name.isNotEmpty ? name : (account.name ?? account.email ?? ''),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.titleLarge,
                      ),
                      Text(account.email ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.bodyMedium?.copyWith(color: p.textSecondary)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _Group(
            children: [
              _Row(
                key: const ValueKey('account-profile'),
                label: S.accountNameAndPhoto,
                subtitle: model.accountProfile?.isAccounts ?? false ? S.accountFromGoogle : S.accountOnlyHere,
                leading: Icon(CupertinoIcons.pencil, color: p.primary),
                trailing: const RowChevron(),
                onTap: () => editProfile(context),
              ),
              _Row(
                key: const ValueKey('account-pair-other'),
                label: S.accountPairOther,
                subtitle: S.accountPairOtherShort,
                leading: Icon(CupertinoIcons.tv, color: p.primary),
                trailing: const RowChevron(),
                onTap: () => showPairOtherDialog(context, account),
              ),
              // The choice of the few who want only themselves to read their music: not on the first page, and in plain words
              _Row(
                key: const ValueKey('account-privacy-extra'),
                label: S.accountPrivacyExtra,
                value: account.serverHoldsKey ? S.accountPrivateOff : S.accountPrivateOn,
                leading: Icon(CupertinoIcons.lock, color: p.primary),
                trailing: const RowChevron(),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (context) => _SubPage(
                      title: S.accountPrivacyExtra,
                      children: [_PrivacyChoice(account: account, sync: sync)],
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (model.connect != null) _AccountDevices(connect: model.connect!),
          _Group(
            children: [
              _Row(
                key: const ValueKey('account-sign-out'),
                label: S.accountSignOut,
                leading: Icon(CupertinoIcons.square_arrow_right, color: p.primary),
                onTap: () => confirmAccountAction(
                  context,
                  question: S.accountSignOutQuestion,
                  action: S.accountSignOut,
                  run: () async {
                    await account.signOut();
                    return true;
                  },
                ),
              ),
              _Row(
                key: const ValueKey('account-sign-out-all'),
                label: S.accountSignOutAll,
                leading: Icon(Icons.devices_other_rounded, color: p.primary),
                onTap: () async {
                  await confirmAccountAction(
                    context,
                    // Where the list of devices is not shown there is no footer to say when a device signs out on its own
                    question: _devicesShown(model.connect)
                        ? S.accountSignOutAllQuestion
                        : '${S.accountSignOutAllQuestion} ${S.accountAutoSignOut}',
                    action: S.accountSignOutAll,
                    run: account.signOutEverywhere,
                    done: S.accountSignedOutAll,
                    account: account,
                  );
                  // The server does not hold the key of this person: the library has a new recovery code, which is theirs to keep
                  if (account.takeNewRecoveryCode() && sync != null && sync!.key != null && context.mounted) {
                    await showRecoveryCode(context, sync!, required: true);
                  }
                },
              ),
              _Row(
                key: const ValueKey('account-privacy'),
                label: S.accountPrivacy,
                leading: Icon(Icons.privacy_tip_outlined, color: p.primary),
                trailing: Icon(CupertinoIcons.arrow_up_right_square, size: 18, color: p.textTertiary),
                onTap: () {
                  final server = model.room.profile.server.trim().replaceAll(RegExp(r'/+$'), '');
                  if (server.isNotEmpty) launchUrl(Uri.parse('$server/privacy'), mode: LaunchMode.externalApplication);
                },
              ),
              _Row(
                key: const ValueKey('account-delete'),
                label: S.accountDelete,
                leading: Icon(Icons.delete_forever_outlined, color: p.primary),
                onTap: () => confirmAccountAction(
                  context,
                  question: S.accountDeleteQuestion,
                  action: S.accountDeleteDo,
                  run: account.deleteServerData,
                  account: account,
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
}

/// Whether the list of the person's devices has anything to say here: not without a sync key (the list is of the devices that
/// share it), nor when the server turned the link down.
bool _devicesShown(ConnectController? connect) =>
    connect != null && connect.enabled && connect.link != ConnectLink.off && connect.link != ConnectLink.refused;

/// "Your devices": the ones that share this library (Connect's list, the same that "Play on" shows), here to be seen and, for the
/// ones that are gone, forgotten. It does not sign a device out: the words under it say so.
class _AccountDevices extends StatefulWidget {
  const _AccountDevices({required this.connect});

  final ConnectController connect;

  @override
  State<_AccountDevices> createState() => _AccountDevicesState();
}

class _AccountDevicesState extends State<_AccountDevices> {
  @override
  void initState() {
    super.initState();
    final c = widget.connect;
    // One line each time the page is opened: what it shows, and why not when it shows nothing (no names, no ids)
    if (_devicesShown(c)) {
      AppLog.k('account', 'devices shown: ${c.devices.length} here, ${c.recent.length} recent, link ${c.link.name}');
    } else {
      AppLog.k('account', 'devices not shown: ${!c.enabled ? 'no sync key' : c.link == ConnectLink.refused ? 'refused' : 'off'}');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.connect,
    builder: (context, _) {
      final connect = widget.connect;
      if (!_devicesShown(connect)) return const SizedBox.shrink();
      final p = context.palette;
      final theme = Theme.of(context).textTheme;
      if (connect.link != ConnectLink.online) {
        // Not a list of the devices that were here a while ago: it would be a guess
        return _Group(
          title: S.yourDevices,
          footer: S.accountAutoSignOut,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                key: const ValueKey('account-devices-wait'),
                connect.link == ConnectLink.connecting ? S.connectLooking : S.accountDevicesNeedNet,
                style: theme.bodyMedium?.copyWith(color: p.textSecondary),
              ),
            ),
          ],
        );
      }
      final here = [for (final d in connect.devices) if (d.you) d, for (final d in connect.devices) if (!d.you) d];
      return _Group(
        title: S.yourDevices,
        footer: S.accountDevicesHelp,
        children: [
          for (final d in here)
            _Row(
              key: ValueKey('account-device-${d.id}'),
              label: d.info?.name ?? '…',
              subtitle: d.you ? S.thisDevice : (d.info?.app.isEmpty ?? true ? null : 'Sapoche ${d.info!.app}'),
              leading: Icon(deviceIcon(d.info?.kind ?? DeviceKind.phone), color: p.primary),
            ),
          for (final d in connect.recent)
            Opacity(
              opacity: 0.6,
              child: _Row(
                key: ValueKey('account-recent-${d.id}'),
                label: d.info?.name ?? '…',
                subtitle: '${S.deviceOffline} · ${S.ago(connect.seenAgo(d))}',
                leading: Icon(deviceIcon(d.info?.kind ?? DeviceKind.phone), color: p.primary),
                trailing: IconButton(
                  key: ValueKey('account-forget-${d.id}'),
                  tooltip: S.forgetDevice,
                  icon: const Icon(CupertinoIcons.xmark),
                  color: p.textSecondary,
                  onPressed: () {
                    AppLog.k('account', 'forget asked from the account page');
                    connect.forget(d.id);
                  },
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// "Only I can read my music": the person holds the key of their library (as a backup code) and the server does not. Off by default, and
/// told in plain words: what the person gets, what they have to do, and what it costs.
class _PrivacyChoice extends StatelessWidget {
  const _PrivacyChoice({required this.account, this.sync});

  final AccountController account;
  final SyncController? sync;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: account,
    builder: (context, _) {
      final p = context.palette;
      final private = !account.serverHoldsKey;
      return _Group(
        footer: S.accountPrivateHelp,
        children: [
          Material(
            type: MaterialType.transparency,
            child: GlassSwitchTile(
              key: const ValueKey('account-private'),
              secondary: Icon(CupertinoIcons.lock, color: p.primary),
              title: Text(S.accountPrivate),
              subtitle: Text(private ? S.accountPrivateOnSub : S.accountPrivateOffSub),
              value: private,
              onChanged: (on) async {
                await account.holdKey(!on);
                // On: the backup code is all that is left of the key, so it is shown and cannot be put off
                if (on && account.failure == null && sync != null && sync!.key != null && context.mounted) {
                  await showRecoveryCode(context, sync!, required: true);
                }
              },
            ),
          ),
        ],
      );
    },
  );
}

/// Keeps the library on the server, sealed, and alike on every device (see `data/sync`).
class _SyncGroup extends StatelessWidget {
  const _SyncGroup({required this.sync, this.account});

  final SyncController sync;

  /// Says when the account keeps the key, so that the recovery code is not what the library hangs on.
  final AccountController? account;

  String _status() => switch (sync.phase) {
    SyncPhase.syncing => S.syncSyncing,
    SyncPhase.failed => syncFailureText(sync.failure),
    SyncPhase.refused => S.syncPaused(sync.refused?.loss.likes ?? 0, sync.refused?.loss.playlists ?? 0),
    _ => sync.lastSync == null ? S.syncNotYet : S.syncDone(syncTime(sync.lastSync!), sync.deviceCount),
  };

  Future<void> _tapStatus(BuildContext context) async {
    final refused = sync.refused;
    if (sync.phase == SyncPhase.refused && refused != null) {
      if (await askSyncRefused(context, refused)) await sync.syncNow(force: true);
    } else {
      await sync.syncNow();
    }
  }

  Future<void> _turnOff(BuildContext context) async {
    final deleteCopy = await askTurnOff(context);
    if (deleteCopy == null) return;
    await sync.disable(deleteRemote: deleteCopy);
  }

  Future<void> _undo(BuildContext context) async {
    final ok = await showGlassDialog<bool>(
      context: context,
      builder: (context) => GlassAlertDialog.asking(
        S.syncUndoQuestion,
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(S.cancel)),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(S.syncUndoFirst)),
        ],
      ),
    );
    if (ok == true) await sync.undoFirst();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([sync, ?account]),
    builder: (context, _) {
      final p = context.palette;
      if (!sync.enabled) {
        return _Group(
          footer: S.syncOffHelp,
          children: [
            _Row(
              key: const ValueKey('sync-turn-on'),
              label: S.syncTurnOn,
              leading: Icon(Icons.cloud_upload_outlined, color: p.primary),
              onTap: () => startSync(context, sync),
            ),
            _Row(
              key: const ValueKey('sync-use-code'),
              label: S.syncUseCode,
              leading: Icon(Icons.key_rounded, color: p.primary),
              onTap: () => joinSync(context, sync),
            ),
          ],
        );
      }
      final problem = sync.phase == SyncPhase.failed || sync.phase == SyncPhase.refused;
      // What is used day to day first; going back in time and turning it off apart, below
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Group(
            children: [
              _Row(
                key: const ValueKey('sync-status'),
                label: _status(),
                leading: sync.phase == SyncPhase.syncing
                    ? const SizedBox.square(dimension: 24, child: Padding(padding: EdgeInsets.all(3), child: Spinner()))
                    : Icon(problem ? CupertinoIcons.exclamationmark_circle : Icons.cloud_done_outlined, color: problem ? p.error : p.primary),
                trailing: sync.phase == SyncPhase.refused ? null : Icon(Icons.sync_rounded, size: 18, color: p.textTertiary),
                onTap: sync.phase == SyncPhase.syncing ? null : () => _tapStatus(context),
              ),
              _Row(
                key: const ValueKey('sync-add-device'),
                label: S.syncAddDevice,
                leading: Icon(Icons.qr_code_2_rounded, color: p.primary),
                onTap: () => showAddDevice(context, sync),
              ),
              _Row(
                key: const ValueKey('sync-recovery'),
                label: S.syncRecovery,
                value: (account?.serverHoldsKey ?? false) ? S.accountKeyKept : (sync.recoverySaved ? null : S.syncNotSaved),
                leading: Icon(Icons.key_rounded, color: p.primary),
                onTap: () => showRecoveryCode(context, sync),
              ),
            ],
          ),
          _Group(
            children: [
              _Row(
                key: const ValueKey('sync-restore'),
                label: S.syncRestore,
                leading: Icon(CupertinoIcons.clock, color: p.primary),
                onTap: () => showSyncVersions(context, sync),
              ),
              if (sync.firstCopy != null)
                _Row(
                  key: const ValueKey('sync-undo'),
                  label: S.syncUndoFirst,
                  leading: Icon(Icons.undo_rounded, color: p.primary),
                  onTap: () => _undo(context),
                ),
              _Row(
                key: const ValueKey('sync-turn-off'),
                label: S.syncTurnOff,
                leading: Icon(Icons.cloud_off_outlined, color: p.primary),
                onTap: () => _turnOff(context),
              ),
            ],
          ),
        ],
      );
    },
  );
}

/// Rounded block of related rows with a small heading, like a settings group on iOS.
/// Saves the library to a file and adds one back, for a new phone or after a reinstall.
class _BackupGroup extends StatelessWidget {
  const _BackupGroup({required this.library});

  final LibraryController library;

  void _say(BuildContext context, String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(GlassSnackBar(content: Text(text)));

  Future<void> _save(BuildContext context) async {
    final saved = await library.exportBackup();
    if (saved == null || !context.mounted) return;
    _say(
      context,
      saved.isEmpty
          ? S.backupEmpty
          : [
              S.backupSaved(saved.liked, saved.playlists, saved.listens, recap: saved.recapDevices),
              if (saved.local > 0) S.backupLocalLeftOut(saved.local),
            ].join('. '),
    );
  }

  Future<void> _add(BuildContext context) async {
    final added = await library.importBackup();
    if (added == null || !context.mounted) return;
    _say(
      context,
      added.isEmpty
          ? S.backupNothingNew
          : S.backupAdded(added.liked, added.playlists, added.listens, recap: added.recapDevices),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return _Group(
      footer: S.backupHelp,
      more: S.backupMore,
      children: [
        _Row(
          label: S.backupSave,
          leading: Icon(Icons.save_alt_rounded, color: p.primary),
          onTap: () => _save(context),
        ),
        _Row(
          label: S.backupAdd,
          leading: Icon(Icons.file_open_outlined, color: p.primary),
          onTap: () => _add(context),
        ),
      ],
    );
  }
}

/// A page of one topic, opened from the settings list. A page on its own paints its own backdrop.
class _SubPage extends StatelessWidget {
  const _SubPage({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AmbientBackdrop(
    child: Padding(
      padding: SideInset.paddingOf(context),
      child: Scaffold(
        body: _SettingsList(title: title, children: children),
      ),
    ),
  );
}

/// The settings list, or a topic's page: a round Back, the title large, and what is under it scrolling up under the
/// glass edge.
class _SettingsList extends StatelessWidget {
  const _SettingsList({
    super.key,
    required this.title,
    required this.children,
    this.back = true,
  });

  final String title;
  final List<Widget> children;

  /// False for a topic beside the list on a wide screen, which goes back with the list.
  final bool back;

  @override
  Widget build(BuildContext context) {
    final top = ScrollEdge.topOf(context) + 8;
    return ScrollEdge(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          SmallTitle(
            title: title,
            // Beside the button, which stands 8 under the status bar
            top: top,
            height: 48,
            after: back ? 52 : 44,
            start: back ? 48 : 0,
            end: back ? 64 : 16,
            child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            // The mini player and the tab bar are drawn over the end of the page: it scrolls clear of them, so the
            // last button (Install, Download) can be reached however long the text above it is
            padding: EdgeInsets.fromLTRB(
              16,
              top + (back ? 56 : 0),
              16,
              HomeShell.bottomInsetOf(context),
            ),
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(4, back ? 4 : 12, 4, 18),
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.headlineLarge,
                ),
              ),
              ...children,
            ],
            ),
          ),
          // Stationary floating Liquid Glass back button so Settings content scrolls underneath it, as on iOS 26
          if (back)
            Positioned(
              left: 16,
              top: top,
              child: BackButton(
                style: roundButtonStyle(context, size: 48, live: true, pinned: true),
              ),
            ),
        ],
      ),
    );
  }
}

/// Who this is, at the top of the settings: the account that is signed in, or a guest, with the way to sign in. Signed in, the
/// card opens the page of the account; a guest changes their name and photo from it, as before.
class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.model, required this.onOpen, this.selected = false});

  final AppModel model;
  final VoidCallback onOpen;

  /// The account's page is the one shown beside the list, on a wide screen.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final account = model.account;
    return ListenableBuilder(
      listenable: Listenable.merge([model.room, model.settings, ?account]),
      builder: (context, _) {
        final signedIn = account?.signedIn ?? false;
        final name = model.room.snapshot.me?.name ?? model.room.profile.name ?? '';
        final title = signedIn
            ? (name.isNotEmpty ? name : (account!.name ?? account.email ?? ''))
            : S.accountGuest;
        final canSignIn = account != null && !signedIn;
        return _Group(
          children: [
            ColoredBox(
              color: selected ? p.veilStrong : Colors.transparent,
              child: InkWell(
                key: ValueKey(signedIn ? 'settings-account' : 'settings-profile'),
                onTap: signedIn ? onOpen : () => editProfile(context),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const AccountAvatar(size: 52),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.titleLarge),
                                const SizedBox(height: 2),
                                Text(
                                  signedIn ? (account!.email ?? '') : (name.isEmpty ? S.accountNotSignedIn : '$name · ${S.accountNotSignedIn}'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.bodyMedium?.copyWith(color: p.textSecondary),
                                ),
                              ],
                            ),
                          ),
                          if (signedIn) const RowChevron() else Icon(CupertinoIcons.pencil, size: 18, color: p.textTertiary),
                        ],
                      ),
                      if (signedIn && account!.serverHoldsKey)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Glass(
                            alone: true,
                            borderRadius: BorderRadius.circular(16),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.cloud_done_outlined,
                                    size: 15,
                                    color: p.onPrimaryContainer,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    // Wraps at a larger text rather than being cut
                                    child: Text(
                                      S.accountLibrarySaved,
                                      style: theme.labelMedium?.copyWith(
                                        color: p.onPrimaryContainer,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (canSignIn)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // A TV has no Google window: it shows a code, and a phone that is signed in is told it
                    if (HomeShell.isTv(context))
                      FilledButton(
                        key: const ValueKey('account-pair'),
                        onPressed: () => showPairingDialog(context, account),
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                        // The words wrap rather than overflow where the card is narrow
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.phone_android_rounded, size: 20),
                            const SizedBox(width: 10),
                            Flexible(child: Text(S.accountPairTitle, textAlign: TextAlign.center)),
                          ],
                        ),
                      )
                    else
                      SignInControl(
                        key: const ValueKey('account-sign-in'),
                        account: account,
                        onPressed: () => signInWithGoogle(context, account),
                      ),
                    const SizedBox(height: 10),
                    Text(S.accountGuestHelp, style: theme.bodySmall?.copyWith(color: p.textSecondary)),
                    // Not on the web (it has Google's button) and not twice on a TV
                    if (!kIsWeb && !HomeShell.isTv(context))
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          key: const ValueKey('account-pair-from-device'),
                          onPressed: () => showPairingDialog(context, account),
                          child: Text(S.accountPairFromDevice),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// A row of the settings list that opens a page.
class _NavRow extends StatelessWidget {
  const _NavRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.value,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final String? value;
  final VoidCallback onTap;

  /// Its topic is the one shown beside the list, on a wide screen.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ColoredBox(
      color: selected ? p.veilStrong : Colors.transparent,
      child: _Row(
        label: label,
        value: value,
        leading: Icon(icon, color: p.primary),
        trailing: const RowChevron(),
        onTap: onTap,
      ),
    );
  }
}

/// The Storage row, with how much the songs kept on this phone take up.
class _StorageRow extends StatefulWidget {
  const _StorageRow({
    required this.library,
    required this.onTap,
    required this.selected,
  });

  final LibraryController library;
  final VoidCallback onTap;
  final bool selected;

  @override
  State<_StorageRow> createState() => _StorageRowState();
}

class _StorageRowState extends State<_StorageRow> {
  StorageInfo? _info;

  @override
  void initState() {
    super.initState();
    // A finished download is told through the list of downloads, not the library
    widget.library.addListener(_load);
    widget.library.downloadList.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.library.removeListener(_load);
    widget.library.downloadList.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final info = await widget.library.storage();
    if (info != null && mounted) setState(() => _info = info);
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return _NavRow(
      selected: widget.selected,
      key: const ValueKey('settings-storage'),
      icon: Icons.download_for_offline_outlined,
      label: S.storage,
      value: info == null ? null : formatBytes(info.downloadBytes + info.playBytes),
      onTap: widget.onTap,
    );
  }
}

/// The switch of the notice that tells, once a year, that the Recap is there. On while the person has not turned it off and the
/// phone lets the app show notices; turning it on is the touch that asks the phone's leave.
class _RecapReminderGroup extends StatelessWidget {
  const _RecapReminderGroup({required this.reminder, required this.info});

  final RecapReminder reminder;
  final NotificationInfo info;

  @override
  Widget build(BuildContext context) {
    final permission = reminder.permission ?? info.permission;
    final blocked = permission == NoticePermission.denied;
    return _Group(
      footer: blocked ? S.noticesDenied : S.recapReminderHelp,
      children: [
        Material(
          type: MaterialType.transparency,
          child: GlassSwitchTile(
            key: const ValueKey('notices-recap'),
            title: Text(S.recapReminderSwitch),
            value: reminder.on && permission == NoticePermission.granted,
            onChanged: blocked ? null : reminder.setOn,
          ),
        ),
      ],
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({this.title, required this.children, this.footer, this.more});

  final String? title;
  final List<Widget> children;

  /// One short sentence under the group.
  final String? footer;

  /// The rest of what there is to say, shown only when asked for, so that the page stays short.
  final String? more;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Text(
                title!.toUpperCase(),
                style: theme.labelSmall?.copyWith(letterSpacing: 0.8),
              ),
            ),
          // All rows of a group sit together in one piece of glass with a hairline between them, like iOS Settings
          if (children.length == 1 && children.first is _Bare)
            children.first
          else if (children.isNotEmpty)
            _Tiles(children: children),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: Text(footer!, style: theme.bodySmall),
            ),
          if (more != null) _More(text: more!),
        ],
      ),
    );
  }
}

/// "Learn more" under a group, which turns into the longer explanation in place, with "Less" under it to fold it again.
class _More extends StatefulWidget {
  const _More({required this.text});

  final String text;

  @override
  State<_More> createState() => _MoreState();
}

class _MoreState extends State<_More> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final toggle = Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        onPressed: () => setState(() => _open = !_open),
        child: Text(_open ? S.showLess : S.learnMore),
      ),
    );
    if (!_open) return toggle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
          child: Text(
            widget.text,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        toggle,
      ],
    );
  }
}

/// Passed through as it is: a child of a [_Group] that is already made of pieces of glass of its own.
class _Bare extends StatelessWidget {
  const _Bare({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// The rows of one choice (the tick says which), joined in one block of glass with a line between them.
class _Tiles extends StatelessWidget {
  const _Tiles({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Glass(
      alone: true,
      borderRadius: BorderRadius.circular(SapocheTheme.groupRadius),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              const Divider(height: 1, indent: 16),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.label,
    this.subtitle,
    this.value,
    this.leading,
    this.trailing,
    this.onTap,
    this.fitValue = false,
  });

  final String label;

  /// A line under the label saying what it does.
  final String? subtitle;
  final String? value;

  /// The value grows less with the text of the phone, and is drawn smaller rather than cut where it does not fit: a few
  /// words that say nothing without the last.
  final bool fitValue;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final row = InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        child: LayoutBuilder(
          builder: (context, box) => _line(context, p, theme, box.maxWidth),
        ),
      ),
    );
    // A node of its own to a screen reader: the only row of a group to answer a touch was read as one with the title and
    // the footer of the group, and was no button
    return onTap == null ? row : Semantics(container: true, button: true, child: row);
  }

  Widget _line(BuildContext context, Palette p, TextTheme theme, double width) => Row(
    children: [
      if (leading != null) ...[leading!, const SizedBox(width: 14)],
      Expanded(
        child: subtitle == null
            ? Text(label, style: theme.bodyLarge?.copyWith(color: p.text))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: theme.bodyLarge?.copyWith(color: p.text),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: theme.bodySmall?.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ),
      ),
      if (value != null) ...[
        const SizedBox(width: 8),
        // As wide as the words need, up to half the window and most of the row (on a wide window the list is narrow):
        // a long address must not push the label out
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: math.min(MediaQuery.sizeOf(context).width * 0.5, width * 0.6),
          ),
          child: switch (Text(
            value!,
            maxLines: 1,
            textAlign: TextAlign.end,
            overflow: TextOverflow.ellipsis,
            style: theme.bodyLarge?.copyWith(color: p.textSecondary),
          )) {
            final text when fitValue => FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.15, child: text),
            ),
            final text => text,
          },
        ),
      ],
      if (trailing != null) ...[const SizedBox(width: 10), trailing!],
    ],
  );
}

/// The equalizer: the presets, the six bands, and (on a phone that has one) a way into its own equalizer.
class _EqualizerPanel extends StatelessWidget {
  const _EqualizerPanel({required this.controller});

  final RoomController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final eq = controller.equalizer;
      final ios = !kIsWeb && Platform.isIOS;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Group(
            title: S.eqPresets,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                // Two even columns, so that the chips stand in rows and the frame is as wide as the page
                child: LayoutBuilder(
                  builder: (context, box) {
                    const gap = 8.0;
                    final width = (box.maxWidth - gap) / 2;
                    return Wrap(
                      spacing: gap,
                      runSpacing: 4,
                      children: [
                        for (final id in [...EqPreset.all, EqPreset.custom])
                          SizedBox(
                            width: width,
                            child: GlassChip(
                              key: ValueKey('eq-preset-$id'),
                              label: SizedBox(
                                width: double.infinity,
                                child: Text(
                                  S.eqPreset(id),
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              selected: eq.preset == id,
                              // "Custom" keeps the bands as they are and only says that they are one's own
                              onSelected: (_) => controller.setEqualizer(
                                id == EqPreset.custom
                                    ? EqSettings(preset: id, gains: eq.gains)
                                    : EqPreset.of(id),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
          _Group(
            title: S.eqBands,
            footer: ios ? '${S.eqHelp}\n\n${S.eqHelpIos}' : S.eqHelp,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                child: Row(
                  children: [
                    for (var band = 0; band < eqBands; band++)
                      Expanded(
                        child: _EqBand(
                          band: band,
                          gain: eq.gains[band],
                          onChanged: (gain) =>
                              controller.setEqualizer(eq.withBand(band, gain)),
                        ),
                      ),
                  ],
                ),
              ),
              _Row(
                key: const ValueKey('eq-reset'),
                label: S.eqReset,
                leading: Icon(
                  Icons.restart_alt_rounded,
                  color: eq.isFlat && eq.preset == EqPreset.off
                      ? context.palette.textTertiary
                      : context.palette.primary,
                ),
                onTap: eq.isFlat && eq.preset == EqPreset.off
                    ? null
                    : () => controller.setEqualizer(EqPreset.of(EqPreset.off)),
              ),
            ],
          ),
          if (controller.hasSystemEqualizer)
            _Group(
              children: [
                _Row(
                  key: const ValueKey('eq-system'),
                  label: S.eqSystem,
                  leading: Icon(
                    Icons.tune_rounded,
                    color: context.palette.primary,
                  ),
                  trailing: Icon(
                    CupertinoIcons.arrow_up_right_square,
                    color: context.palette.textTertiary,
                  ),
                  onTap: controller.openSystemEqualizer,
                ),
              ],
            ),
        ],
      );
    },
  );
}

/// One band: its gain above a slider that stands up, and its frequency under it.
class _EqBand extends StatelessWidget {
  const _EqBand({
    required this.band,
    required this.gain,
    required this.onChanged,
  });

  final int band;
  final int gain;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    final frequency = S.eqBand(eqFrequencies[band]);
    return Column(
      children: [
        Text(
          gain > 0 ? '+$gain' : '$gain',
          style: theme.bodySmall?.copyWith(
            color: gain == 0 ? p.textSecondary : p.primary,
          ),
        ),
        SizedBox(
          height: 190,
          // A band is a boost or a cut from the middle, so the track is not filled from the bottom: only the thumb moves
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: p.text.withValues(alpha: 0.24),
              inactiveTrackColor: p.text.withValues(alpha: 0.24),
              activeTickMarkColor: Colors.transparent,
              inactiveTickMarkColor: Colors.transparent,
            ),
            child: RotatedBox(
              quarterTurns: 3,
              child: GlassSlider(
                key: ValueKey('eq-band-$band'),
                value: gain.toDouble(),
                min: minEqGain.toDouble(),
                max: maxEqGain.toDouble(),
                divisions: maxEqGain - minEqGain,
                semanticFormatterCallback: (v) =>
                    '$frequency, ${S.eqGain(v.round())}',
                onChanged: (v) {
                  if (v.round() != gain) onChanged(v.round());
                },
              ),
            ),
          ),
        ),
        // Smaller rather than without its unit, where large text does not fit
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            frequency,
            maxLines: 1,
            style: theme.labelSmall?.copyWith(color: p.textSecondary),
          ),
        ),
      ],
    );
  }
}

/// How long the soft change between songs is, from off to [maxCrossfadeSeconds] seconds.
class _CrossfadeRow extends StatefulWidget {
  const _CrossfadeRow({required this.controller});

  final RoomController controller;

  @override
  State<_CrossfadeRow> createState() => _CrossfadeRowState();
}

class _CrossfadeRowState extends State<_CrossfadeRow> {
  double? _dragging;

  static String _label(int seconds) =>
      seconds == 0 ? S.crossfadeOff : S.crossfadeSeconds(seconds);

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final saved = widget.controller.crossfadeSeconds;
        final value = (_dragging ?? saved.toDouble()).clamp(
          0.0,
          maxCrossfadeSeconds.toDouble(),
        );
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 6),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: Text(S.crossfade, style: theme.bodyLarge)),
                  Text(
                    _label(value.round()),
                    style: theme.bodyLarge?.copyWith(color: p.textSecondary),
                  ),
                ],
              ),
              GlassSlider(
                key: const ValueKey('crossfade-slider'),
                value: value,
                max: maxCrossfadeSeconds.toDouble(),
                divisions: maxCrossfadeSeconds,
                label: _label(value.round()),
                semanticFormatterCallback: (v) => '${S.crossfade}, ${_label(v.round())}',
                onChanged: (v) => setState(() => _dragging = v),
                onChangeEnd: (v) {
                  widget.controller.setCrossfade(v.round());
                  setState(() => _dragging = null);
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TrimRow extends StatefulWidget {
  const _TrimRow({required this.controller});

  final RoomController controller;

  @override
  State<_TrimRow> createState() => _TrimRowState();
}

class _TrimRowState extends State<_TrimRow> {
  static const _limit = 300.0;
  double? _dragging;

  static String _signed(double ms) => '${ms >= 0 ? '+' : '−'}${ms.abs().round()} ms';

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final saved = widget.controller.snapshot.trimMs.toDouble();
        final value = (_dragging ?? saved).clamp(-_limit, _limit);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 6),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: Text(S.latencyTrim, style: theme.bodyLarge)),
                  Text(
                    _signed(value),
                    style: theme.bodyLarge?.copyWith(color: p.textSecondary),
                  ),
                  TextButton(
                    onPressed: saved == 0
                        ? null
                        : () => widget.controller.setTrim(0),
                    child: Text(S.reset),
                  ),
                ],
              ),
              GlassSlider(
                value: value,
                min: -_limit,
                max: _limit,
                divisions: (_limit * 2 / 10).round(),
                semanticFormatterCallback: (v) => '${S.latencyTrim}, ${_signed(v)}',
                onChanged: (v) => setState(() => _dragging = v),
                onChangeEnd: (v) {
                  widget.controller.setTrim(v.round());
                  setState(() => _dragging = null);
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The colours the app can wear: the presets, then a circle that opens the picker for a colour of the person's own.
class _AccentSwatches extends StatelessWidget {
  const _AccentSwatches({required this.settings});

  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final chosen = settings.accent ?? Palette.pinkAccent;
    final preset = accentPresetId(chosen);
    final swatches = [
      for (final (id, color) in accentPresets)
        _Swatch(
          key: ValueKey('accent-$id'),
          label: S.accentName(id),
          color: color,
          selected: preset == id,
          // Pink is the default, so it is stored as nothing
          onTap: () => settings.accent = id == 'pink' ? null : color,
        ),
      _Swatch(
        key: const ValueKey('accent-custom'),
        label: S.accentCustom,
        color: preset == null ? chosen : null,
        selected: preset == null,
        onTap: () async {
          final picked = await showAccentPicker(context, chosen);
          if (picked != null) settings.accent = picked;
        },
      ),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      child: LayoutBuilder(
        builder: (context, box) {
          // As many rows as the width needs, then as many circles in each as share them evenly (9 are 5 and 4, not
          // 6 and 3), every circle in the middle of a cell of the same width so that nothing is left over at one side
          final fit = (box.maxWidth / (_Swatch.size + 8)).floor().clamp(
            1,
            swatches.length,
          );
          final rows = (swatches.length / fit).ceil();
          final columns = (swatches.length / rows).ceil();
          final cell = (box.maxWidth / columns).floorToDouble();
          return Wrap(
            runSpacing: 8,
            children: [
              for (final swatch in swatches)
                SizedBox(
                  width: cell,
                  child: Center(child: swatch),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// One round colour; without [color] it shows the whole spectrum, for the picker.
class _Swatch extends StatelessWidget {
  const _Swatch({
    super.key,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color? color;
  final bool selected;
  final VoidCallback onTap;

  static const size = 48.0;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: FocusTap(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? p.text : Colors.transparent,
              width: 2,
            ),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              gradient: color == null
                  ? SweepGradient(
                      colors: [
                        for (var h = 0; h <= 360; h += 60)
                          HSVColor.fromAHSV(
                            1,
                            h.toDouble(),
                            0.85,
                            0.95,
                          ).toColor(),
                      ],
                    )
                  : null,
            ),
            child: selected
                ? const Icon(CupertinoIcons.checkmark, color: Colors.white, size: 20)
                : color == null
                ? const Icon(CupertinoIcons.add, color: Colors.white, size: 20)
                : null,
          ),
        ),
      ),
    );
  }
}

/// One line above the artists of the person's taste that says what the two buttons at the end of each row are.
class _TasteLegend extends StatelessWidget {
  const _TasteLegend();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: p.textSecondary);
    Widget item(IconData icon, Color color, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 4),
        Text(text, style: style),
      ],
    );
    return Padding(
      key: const ValueKey('taste-legend'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
      child: Wrap(
        spacing: 16,
        runSpacing: 4,
        children: [
          item(Icons.remove_circle_outline_rounded, p.primary, S.suggestLess),
          item(Icons.block_rounded, p.textTertiary, S.blockArtist),
        ],
      ),
    );
  }
}

/// An artist of the person's taste: how much they listen to them beside the artist they listen to most, and the ways
/// to hear less of them.
class _TasteArtistRow extends StatelessWidget {
  const _TasteArtistRow({
    super.key,
    required this.artist,
    required this.share,
    required this.quiet,
    required this.onQuiet,
    required this.onBlock,
  });

  final ArtistRank artist;

  /// Their score as a part of the highest, 0 to 1.
  final double share;
  final bool quiet;
  final VoidCallback onQuiet;
  final VoidCallback onBlock;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return Opacity(
      opacity: quiet ? 0.55 : 1,
      child: Padding(
        padding: const EdgeInsets.only(left: 16, right: 4, top: 6, bottom: 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    artist.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.bodyLarge,
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      key: const ValueKey('taste-bar'),
                      value: share.clamp(0.0, 1.0),
                      minHeight: 3,
                      color: p.primary,
                      backgroundColor: p.text.withValues(alpha: 0.08),
                    ),
                  ),
                  if (quiet) ...[
                    const SizedBox(height: 4),
                    Text(S.tasteFewer, style: theme.bodySmall),
                  ],
                ],
              ),
            ),
            IconButton(
              tooltip: S.suggestLess,
              onPressed: onQuiet,
              icon: Icon(
                quiet
                    ? Icons.trending_down_rounded
                    : Icons.remove_circle_outline_rounded,
                color: p.primary,
              ),
            ),
            IconButton(
              tooltip: S.blockArtist,
              onPressed: onBlock,
              icon: Icon(Icons.block_rounded, color: p.textTertiary),
            ),
          ],
        ),
      ),
    );
  }
}

/// How often songs were left in their first seconds, for each source that has enough listens to say.
class _TasteStats extends StatelessWidget {
  const _TasteStats({required this.stats});

  /// A source with fewer listens than this says nothing: two or three skips are not a rate.
  static const minListens = 20;

  final List<SourceStats> stats;

  @override
  Widget build(BuildContext context) {
    final lines = <String>[];
    for (final (source, line) in <(String, String Function(int))>[
      (ListenSource.auto, S.tasteStatsAuto),
      (ListenSource.shelf, S.tasteStatsShelf),
      (ListenSource.chosen, S.tasteStatsChosen),
    ]) {
      final found = stats
          .where((s) => s.source == source && s.total >= minListens)
          .firstOrNull;
      if (found != null) lines.add(line((found.skipRate! * 100).round()));
    }
    return SizedBox(
      key: const ValueKey('taste-stats'),
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final line in lines.isEmpty ? [S.tasteStatsNone] : lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(
                  line,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: lines.isEmpty ? context.palette.textSecondary : null,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The heights of the picture to choose from on this device. What was chosen on a device that plays more is shown as
/// the tallest this one has.
class _SettingQualityChips extends StatelessWidget {
  const _SettingQualityChips({required this.snapshot, required this.onPick});

  final RoomSnapshot snapshot;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    final options = videoQualities(snapshot);
    final chosen = options.lastWhere(
      (h) => h <= snapshot.videoHeight,
      orElse: () => options.first,
    );
    // The heights as they come, one after the other from the start, on to the next line when there is no more room
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final h in options)
          GlassChip(
            key: ValueKey('setting-quality-$h'),
            label: Text(qualityName(h)),
            selected: chosen == h,
            onSelected: (_) => onPick(h),
          ),
      ],
    );
  }
}

/// Settings > Appearance > Liquid Glass: how firm the glass of the bars is, from Clear to Tinted, as in the Settings of
/// iOS 27, with a bar of glass on a picture to see it by. Locked, and says why, while the glass is solid.
class _GlassTint extends StatefulWidget {
  const _GlassTint({required this.settings});

  final AppSettings settings;

  @override
  State<_GlassTint> createState() => _GlassTintState();
}

class _GlassTintState extends State<_GlassTint> {
  /// A finger is on the slider: what it says is saved when it lifts, not at every frame of the drag.
  bool _dragging = false;

  /// Within this of the middle the slider holds on Default.
  static const _hold = 0.04;

  void _move(double value) {
    GlassConfig.setTint(
      (value - GlassConfig.defaultTint).abs() < _hold
          ? GlassConfig.defaultTint
          : value,
    );
    // The arrow keys and a screen reader move it without a drag
    if (!_dragging) _save();
  }

  void _save() {
    widget.settings.glassTint = GlassConfig.tint.value;
    GlassConfig.logTint();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final theme = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: GlassConfig.changes,
      builder: (context, _) {
        final solid = GlassConfig.mode == GlassMode.solid;
        final help = solid
            ? S.glassHelpSolid
            : GlassConfig.refracts
            ? S.glassHelp
            : '${S.glassHelp} ${S.glassHelpNoBend}';
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _GlassPreview(),
              const SizedBox(height: 8),
              GlassSlider(
                key: const ValueKey('glass-tint'),
                value: GlassConfig.tint.value,
                semanticFormatterCallback: (value) =>
                    'Liquid Glass, ${value < 0.33 ? S.glassClear : (value > 0.67 ? S.glassTinted : S.glassDefault)}',
                onChangeStart: solid ? null : (_) => _dragging = true,
                onChanged: solid ? null : _move,
                onChangeEnd: solid
                    ? null
                    : (_) {
                        _dragging = false;
                        _save();
                      },
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final label in [
                      S.glassClear,
                      S.glassDefault,
                      S.glassTinted,
                    ])
                      Text(
                        label,
                        style: theme.labelSmall?.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                help,
                key: const ValueKey('glass-help'),
                style: theme.bodySmall?.copyWith(color: p.textSecondary),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A capsule of tabs in glass over colours, drawn with the very glass of the app, so that what the slider does is seen
/// as it is moved. (It cannot be drawn once into a picture: the glass is made on the GPU as the screen is put together,
/// and a picture taken of it loses the capsule.)
class _GlassPreview extends StatelessWidget {
  const _GlassPreview();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ExcludeSemantics(
      key: const ValueKey('glass-preview'),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: double.infinity,
          height: 104,
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color(0xFFFF5E8A),
                        Color(0xFFFFB347),
                        Color(0xFF3DDC97),
                        Color(0xFF4DA3FF),
                        Color(0xFF9B6BFF),
                      ],
                    ),
                  ),
                ),
              ),
              // Stripes and dots for the glass to bend, which a plain gradient would not show
              Positioned.fill(
                child: CustomPaint(painter: _PreviewDots(p.text)),
              ),
              GlassLayer(
                child: Glass(
                  alone: true,
                  borderRadius: BorderRadius.circular(28),
                  child: SizedBox(
                    width: 220,
                    height: 56,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        Icon(CupertinoIcons.house_fill, color: p.primary),
                        Icon(CupertinoIcons.music_albums_fill, color: p.text),
                        Icon(CupertinoIcons.search, color: p.text),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewDots extends CustomPainter {
  const _PreviewDots(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color.withValues(alpha: 0.35);
    for (var x = 12.0; x < size.width; x += 28) {
      canvas.drawCircle(
        Offset(x, size.height * (0.25 + 0.5 * ((x ~/ 28) % 2))),
        5,
        paint,
      );
    }
    canvas.drawRect(
      Rect.fromLTWH(0, size.height / 2 - 1.5, size.width, 3),
      paint,
    );
  }

  @override
  bool shouldRepaint(_PreviewDots old) => old.color != color;
}
