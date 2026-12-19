import 'package:material_ui/material_ui.dart';

import '../data/local_store.dart';
import '../data/reader_prefs.dart';

/// 阅读页设置面板：点漫画页中心弹出，改任何一项立即保存（自动落盘）。
class ReaderSettingsSheet extends StatelessWidget {
  final LocalStore store;

  const ReaderSettingsSheet({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.82;
    return Container(
      height: maxHeight,
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: AnimatedBuilder(
          animation: store,
          builder: (context, _) {
            final p = store.readerPrefs;
            void update(ReaderPrefs Function(ReaderPrefs) change) =>
                store.updateReaderPrefs(change);
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 2),
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                    children: [
                      _selectRow<ReaderScreenOrientation>(
                        context,
                        key: const ValueKey('reader-setting-orientation'),
                        label: '屏幕方向',
                        value: p.screenOrientation,
                        values: ReaderScreenOrientation.values,
                        labelOf: (v) => v.label,
                        onChanged: (v) => update((c) => c.copyWith(screenOrientation: v)),
                      ),
                      _selectRow<ReaderReadingDirection>(
                        context,
                        key: const ValueKey('reader-setting-direction'),
                        label: '阅读方向',
                        value: p.readingDirection,
                        values: ReaderReadingDirection.values,
                        labelOf: (v) => v.label,
                        onChanged: (v) => update((c) => c.copyWith(readingDirection: v)),
                      ),
                      _selectRow<ReaderPageFit>(
                        context,
                        key: const ValueKey('reader-setting-fit'),
                        label: '页面缩放',
                        value: p.pageFit,
                        values: ReaderPageFit.values,
                        labelOf: (v) => v.label,
                        onChanged: (v) => update((c) => c.copyWith(pageFit: v)),
                      ),
                      _selectRow<ReaderOpeningPosition>(
                        context,
                        key: const ValueKey('reader-setting-opening'),
                        label: '开页位置',
                        value: p.openingPosition,
                        values: ReaderOpeningPosition.values,
                        labelOf: (v) => v.label,
                        onChanged: (v) => update((c) => c.copyWith(openingPosition: v)),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 14, bottom: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '自动翻页（${p.autoPageTurnSeconds} 秒）',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              ),
                            ),
                            Slider(
                              key: const ValueKey('reader-setting-auto-turn'),
                              value: p.autoPageTurnSeconds.toDouble().clamp(0, 10),
                              min: 0,
                              max: 10,
                              divisions: 10,
                              label: p.autoPageTurnSeconds == 0 ? '关闭' : '${p.autoPageTurnSeconds} 秒',
                              onChanged: (v) =>
                                  update((c) => c.copyWith(autoPageTurnSeconds: v.round())),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      _switchRow(
                        context,
                        key: const ValueKey('reader-setting-page-animation'),
                        label: '翻页动画',
                        value: !p.disablePageTransitionAnimation,
                        onChanged: (v) =>
                            update((c) => c.copyWith(disablePageTransitionAnimation: !v)),
                      ),
                      _switchRow(
                        context,
                        key: const ValueKey('reader-setting-tap-turn'),
                        label: '点击换页',
                        value: p.tapToTurnPage,
                        onChanged: (v) => update((c) => c.copyWith(tapToTurnPage: v)),
                      ),
                      _switchRow(
                        context,
                        key: const ValueKey('reader-setting-keep-on'),
                        label: '屏幕常亮',
                        value: p.keepScreenOn,
                        onChanged: (v) => update((c) => c.copyWith(keepScreenOn: v)),
                      ),
                      _switchRow(
                        context,
                        key: const ValueKey('reader-setting-clock'),
                        label: '显示时钟',
                        value: p.showClock,
                        onChanged: (v) => update((c) => c.copyWith(showClock: v)),
                      ),
                      _switchRow(
                        context,
                        key: const ValueKey('reader-setting-progress'),
                        label: '显示进度',
                        value: p.showProgress,
                        onChanged: (v) => update((c) => c.copyWith(showProgress: v)),
                      ),
                      _switchRow(
                        context,
                        key: const ValueKey('reader-setting-battery'),
                        label: '显示电量',
                        value: p.showBattery,
                        onChanged: (v) => update((c) => c.copyWith(showBattery: v)),
                      ),
                      _switchRow(
                        context,
                        key: const ValueKey('reader-setting-gap'),
                        label: '显示页面间隔',
                        value: p.showPageGap,
                        onChanged: (v) => update((c) => c.copyWith(showPageGap: v)),
                      ),
                      _switchRow(
                        context,
                        key: const ValueKey('reader-setting-volume-keys'),
                        label: '使用音量键翻页',
                        value: p.useVolumeKeysForPaging,
                        onChanged: (v) => update((c) => c.copyWith(useVolumeKeysForPaging: v)),
                      ),
                      _switchRow(
                        context,
                        key: const ValueKey('reader-setting-fullscreen'),
                        label: '全屏',
                        value: p.fullscreen,
                        onChanged: (v) => update((c) => c.copyWith(fullscreen: v)),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _selectRow<T>(
    BuildContext context, {
    required Key key,
    required String label,
    required T value,
    required List<T> values,
    required String Function(T) labelOf,
    required ValueChanged<T> onChanged,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)))),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: scheme.onSurface),
            ),
          ),
          DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              key: key,
              value: value,
              isDense: true,
              borderRadius: BorderRadius.circular(14),
              dropdownColor: scheme.surfaceContainerHigh,
              icon: Icon(Icons.keyboard_arrow_down, color: scheme.onSurface),
              style: TextStyle(fontSize: 14, color: scheme.onSurface),
              items: [
                for (final v in values)
                  DropdownMenuItem<T>(
                    value: v,
                    child: Text(labelOf(v), style: TextStyle(fontSize: 14, color: scheme.onSurface)),
                  ),
              ],
              onChanged: (v) {
                if (v != null) onChanged(v);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _switchRow(
    BuildContext context, {
    required Key key,
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)))),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: scheme.onSurface),
            ),
          ),
          Switch(
            key: key,
            value: value,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}
