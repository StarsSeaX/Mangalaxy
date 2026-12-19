import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mangaku/data/local_store.dart';
import 'package:mangaku/data/storage.dart';
import 'package:mangaku/models.dart';
import 'package:mangaku/ui/shelf_3d.dart';
import 'package:mangaku/ui/shelf_3d_geometry.dart';

void main() {
  group('Shelf3dGeometry 度量', () {
    test('393×420 手机：单栏、书脊宽 14..19、尺寸自洽', () {
      final m = Shelf3dGeometry.computeMetrics(393, 420);
      expect(m.isTwoPane, isFalse);
      expect(m.stageWidthDp, 393);
      expect(m.spineWidthDp, inInclusiveRange(14, 19));
      expect(m.spineWidthDp, closeTo(393 * 0.045, 0.001));
      expect(m.pitchDp, greaterThan(m.spineWidthDp));
      // heightScale = (420-56)/420，封面宽 = 393*0.32*heightScale
      final scale = (420 - 56) / 420;
      expect(m.coverWidthDp, closeTo(393 * 0.32 * scale, 0.01));
      expect(m.bodyHeightDp, inInclusiveRange(116, 212));
      expect(m.stageHeightDp, greaterThan(m.bodyHeightDp));
      expect(m.maxVisibleSideSlots, greaterThan(2));
    });

    test('宽屏（≥720×300）走两栏舞台宽度上限', () {
      final m = Shelf3dGeometry.computeMetrics(900, 600);
      expect(m.isTwoPane, isTrue);
      expect(m.stageWidthDp, closeTo((900 - 32) * 0.54, 0.01));
      expect(m.stageWidthDp, lessThanOrEqualTo(520));
    });

    test('极端小区域也会被夹到安全最小值', () {
      final m = Shelf3dGeometry.computeMetrics(100, 100);
      expect(m.stageWidthDp, 240);
      expect(m.spineWidthDp, greaterThanOrEqualTo(14));
    });

    test('余弦平方抽出权重：中心 1、边界外 0、左右对称', () {
      expect(Shelf3dGeometry.extractionWeight(0), closeTo(1, 1e-9));
      expect(Shelf3dGeometry.extractionWeight(Shelf3dGeometry.extractionRadius), 0);
      expect(Shelf3dGeometry.extractionWeight(2.5), 0);
      expect(Shelf3dGeometry.extractionWeight(-0.5), closeTo(Shelf3dGeometry.extractionWeight(0.5), 1e-9));
      expect(Shelf3dGeometry.extractionWeight(0.5), greaterThan(Shelf3dGeometry.extractionWeight(1.0)));
    });
  });

  group('Shelf3dGeometry 姿态与命中', () {
    final metrics = Shelf3dGeometry.computeMetrics(393, 420);

    test('聚焦书被向前抽出并抬起，右侧依次排开', () {
      final p0 = Shelf3dGeometry.computePose(index: 0, focus: 0, metrics: metrics);
      final p1 = Shelf3dGeometry.computePose(index: 1, focus: 0, metrics: metrics);
      final p2 = Shelf3dGeometry.computePose(index: 2, focus: 0, metrics: metrics);
      expect(p0.weight, closeTo(1, 1e-9));
      expect(p1.weight, lessThan(1));
      expect(p2.weight, lessThan(p1.weight));
      expect(p0.origin.dx, lessThan(p1.origin.dx));
      expect(p1.origin.dx, lessThan(p2.origin.dx));
      // 抽出后比未抽出的同槽位更高（origin y 更小）
      final p1AtFocus1 = Shelf3dGeometry.computePose(index: 1, focus: 1, metrics: metrics);
      expect(p1AtFocus1.origin.dy, lessThan(p1.origin.dy));
      // 任何一本成为聚焦书（delta=0）时，抽出的位置完全一致
      expect(p1AtFocus1.origin.dx, closeTo(p0.origin.dx, 0.01));
      expect(p1AtFocus1.origin.dy, closeTo(p0.origin.dy, 0.01));
      // 封面沿 DEPTH_X 缩短、沿 DEPTH_Y 抬高
      expect(p0.coverQuad[1].dx - p0.coverQuad[0].dx, closeTo(p0.coverWidthPx * Shelf3dGeometry.depthX, 0.01));
      expect(p0.coverQuad[1].dy - p0.coverQuad[0].dy, closeTo(p0.coverWidthPx * Shelf3dGeometry.depthY, 0.01));
    });

    test('可见姿态只返回与视口相交的书', () {
      final poses = Shelf3dGeometry.computeVisiblePoses(itemCount: 200, focus: 0, metrics: metrics);
      expect(poses, isNotEmpty);
      expect(poses.first.index, 0);
      for (final p in poses) {
        expect(p.solidBounds.right >= -2, isTrue);
        expect(p.solidBounds.left <= metrics.stageWidthDp + 2, isTrue);
      }
      // 远处的书不构建
      expect(poses.last.index, lessThan(30));
    });

    test('命中测试：点中聚焦书脊返回 0，点中右侧书返回对应 index，空白返回 null', () {
      final poses = Shelf3dGeometry.computeVisiblePoses(itemCount: 10, focus: 0, metrics: metrics);
      Offset centerOf(List<Offset> q) =>
          Offset((q[0].dx + q[1].dx + q[2].dx + q[3].dx) / 4, (q[0].dy + q[1].dy + q[2].dy + q[3].dy) / 4);
      expect(Shelf3dGeometry.hitTestBookIndex(centerOf(poses[0].spineQuad), poses), 0);
      expect(Shelf3dGeometry.hitTestBookIndex(centerOf(poses[1].spineQuad), poses), 1);
      expect(Shelf3dGeometry.hitTestBookIndex(const Offset(4, 4), poses), isNull);
      // 横坐标远离书架也没有命中
      expect(Shelf3dGeometry.hitTestBookIndex(const Offset(380, 4), poses), isNull);
    });

    test('封面预载窗口：聚焦左右、末本放宽、拖动时收紧', () {
      bool load(int i, int focus, {bool scrubbing = false, int count = 20}) =>
          Shelf3dGeometry.shouldLoadBookCover(
            index: i,
            focusedIndex: focus,
            itemCount: count,
            isScrubbing: scrubbing,
          );
      expect(load(4, 5), isTrue); // 左 1
      expect(load(3, 5), isFalse);
      expect(load(6, 5, scrubbing: true), isTrue); // 拖动时右 1
      expect(load(7, 5, scrubbing: true), isFalse);
      expect(load(7, 5), isTrue); // 右 2
      expect(load(8, 5), isFalse);
      expect(load(19, 17, count: 20), isTrue); // 倒数第二聚焦时最末本
      expect(load(-1, 5), isFalse);
    });
  });

  group('Shelf3dSnapPhysics 吸附与翻页', () {
    test('左滑（负速度）增大 index，右滑减小 index', () {
      expect(
        Shelf3dSnapPhysics.computeFlingTargetIndex(
            currentFocus: 3, velocityPxPerSec: -900, pitchPx: 28, itemCount: 10),
        greaterThan(3),
      );
      expect(
        Shelf3dSnapPhysics.computeFlingTargetIndex(
            currentFocus: 3, velocityPxPerSec: 900, pitchPx: 28, itemCount: 10),
        lessThan(3),
      );
    });

    test('轻扫松开回到最近整数位，边界不越界', () {
      expect(
        Shelf3dSnapPhysics.computeFlingTargetIndex(
            currentFocus: 2.2, velocityPxPerSec: 20, pitchPx: 28, itemCount: 10),
        2,
      );
      expect(
        Shelf3dSnapPhysics.computeFlingTargetIndex(
            currentFocus: 0, velocityPxPerSec: 900, pitchPx: 28, itemCount: 10),
        0,
      );
      expect(
        Shelf3dSnapPhysics.computeFlingTargetIndex(
            currentFocus: 9, velocityPxPerSec: -900, pitchPx: 28, itemCount: 10),
        9,
      );
      expect(
        Shelf3dSnapPhysics.computeFlingTargetIndex(
            currentFocus: 0, velocityPxPerSec: 0, pitchPx: 28, itemCount: 1),
        0,
      );
    });

    test('比例与 focus 互转', () {
      expect(Shelf3dSnapPhysics.focusToFraction(0, 5), 0);
      expect(Shelf3dSnapPhysics.focusToFraction(4, 5), 1);
      expect(Shelf3dSnapPhysics.focusToFraction(2, 5), closeTo(0.5, 1e-9));
      expect(Shelf3dSnapPhysics.fractionToFocus(0.5, 5), closeTo(2, 1e-9));
      expect(Shelf3dSnapPhysics.fractionToFocus(0.5, 1), 0);
    });
  });

  group('书脊竖排标题 run 拆分', () {
    test('CJK 逐字竖排，英文/数字连成旋转段', () {
      final r = parseSpineTitleRuns('测试漫画');
      expect(r.truncated, isFalse);
      expect(r.runs.map((e) => e.text).join(), '测试漫画');
      expect(r.runs.every((e) => !e.rotatedLatin), isTrue);

      final mix = parseSpineTitleRuns('Re:Zero 第二季');
      expect(mix.runs.first.rotatedLatin, isTrue);
      expect(mix.runs.first.text, 'Re:Zero');
      expect(mix.runs.where((e) => !e.rotatedLatin).map((e) => e.text).join(), '第二季');
    });

    test('超过 maxRuns 截断并标记 truncated，空标题返回空', () {
      final long = parseSpineTitleRuns('一二三四五六七八九十', maxRuns: 7);
      expect(long.runs.length, 7);
      expect(long.truncated, isTrue);
      final empty = parseSpineTitleRuns('   ');
      expect(empty.runs, isEmpty);
      expect(empty.truncated, isFalse);
    });
  });

  group('LocalStore 书架视图与阅读时间', () {
    test('shelfView 默认 shelf，切换后持久化', () {
      final kv = MemoryKeyValueStore();
      final store = LocalStore(kv);
      expect(store.shelfView, 'shelf');
      store.shelfView = 'grid';
      expect(store.shelfView, 'grid');
      store.shelfView = 'bogus';
      expect(store.shelfView, 'grid');
      expect(kv.getString('shelfView'), 'grid');

      final reloaded = LocalStore(kv);
      expect(reloaded.shelfView, 'grid');
      reloaded.shelfView = 'list';
      expect(reloaded.shelfView, 'list');
    });

    test('保存进度会记录 updatedAt 并随进度一起持久化', () {
      final kv = MemoryKeyValueStore();
      final store = LocalStore(kv);
      store.saveProgress('pw1', cid: 'c1', chapterName: '第1话', page: 3);
      final p = store.progress('pw1')!;
      expect(p.updatedAt, greaterThan(0));
      final reloaded = LocalStore(kv);
      expect(reloaded.progress('pw1')!.updatedAt, p.updatedAt);
      expect(reloaded.progress('pw1')!.chapterName, '第1话');
    });

    test('老数据没有 at 字段时 updatedAt 退化为 0', () {
      final kv = MemoryKeyValueStore();
      kv.setString('progress', '{"pw":{"cid":"c1","page":2,"chapterName":"旧章节"}}');
      final store = LocalStore(kv);
      final p = store.progress('pw')!;
      expect(p.updatedAt, 0);
      expect(p.chapterName, '旧章节');
      expect(Comic.fromJson(const {'pw': 'x'}).pw, 'x');
    });
  });

  group('最近在读 → 绿色书脊 / 许久未读 → 黑色书脊', () {
    test('最近在读最多 8 本：提到最前、标 isContinueReading，其余保持原顺序', () {
      expect(shelfContinueReadingLimit, 8);
      final items = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j'];
      // 最近阅读时间倒序：j, c, a（其余没读过）
      final ordered = buildShelf3dShelfEntries<String>(
        sortedItems: items,
        continueReadingIds: const ['j', 'c', 'a'],
        idOf: (e) => e,
      );
      expect(ordered.map((e) => e.item).toList(), ['j', 'c', 'a', 'b', 'd', 'e', 'f', 'g', 'h', 'i']);
      expect(ordered.where((e) => e.isContinueReading).map((e) => e.item).toList(), ['j', 'c', 'a']);
      // 保留原排序里的位置（参考实现 shelfOrderNumber）
      expect(ordered.first.item, 'j');
      expect(ordered.first.sortedIndex, 9);
      expect(ordered[1].sortedIndex, 2);
      expect(ordered[3].item, 'b');
      expect(ordered[3].sortedIndex, 1);
      expect(ordered[3].isContinueReading, isFalse);
    });

    test('不在当前筛选结果里的最近在读 id 跳过，重复 id 不会重复上架', () {
      final ordered = buildShelf3dShelfEntries<String>(
        sortedItems: const ['x', 'y', 'z'],
        continueReadingIds: const ['missing', 'z', 'z', 'x'],
        idOf: (e) => e,
      );
      expect(ordered.map((e) => e.item).toList(), ['z', 'x', 'y']);
      expect(ordered.map((e) => e.isContinueReading).toList(), [true, true, false]);
    });

    test('没有最近在读名单时全部标记为普通（黑色）书脊', () {
      final ordered = buildShelf3dShelfEntries<String>(
        sortedItems: const ['x', 'y'],
        continueReadingIds: const [],
        idOf: (e) => e,
      );
      expect(ordered.every((e) => !e.isContinueReading), isTrue);
      expect(ordered.map((e) => e.item).toList(), ['x', 'y']);
    });

    test('配色：最近在读书脊为绿色且有顶部书签条；未读/久未读为近黑中性色', () {
      final recent = shelf3dSpineStyle(continueReading: true, focused: false);
      final recentFocused = shelf3dSpineStyle(continueReading: true, focused: true);
      final idle = shelf3dSpineStyle(continueReading: false, focused: false);
      final idleFocused = shelf3dSpineStyle(continueReading: false, focused: true);

      for (final c in [...recent.spineColors, ...recentFocused.spineColors]) {
        expect(c.g, greaterThan(c.r + 0.08), reason: '最近在读书脊应偏绿 $c');
        expect(c.g, greaterThan(c.b + 0.02), reason: '最近在读书脊应偏绿 $c');
      }
      expect(recent.ribbonColor, isNotNull);
      expect(recentFocused.ribbonColor, isNotNull);

      for (final c in [...idle.spineColors, ...idleFocused.spineColors]) {
        expect(c.r, lessThan(0.30), reason: '久未读书脊应为深黑/炭灰色 $c');
        expect(c.g, lessThan(0.30));
        expect(c.b, lessThan(0.35));
        expect((c.g - c.r).abs(), lessThan(0.05), reason: '久未读书脊不应带明显色相 $c');
        expect((c.b - c.g).abs(), lessThan(0.05), reason: '久未读书脊应保持中性灰 $c');
      }
      // 绿色书脊明显比黑色书脊亮、饱和度更高
      final recentMid = Color.lerp(recent.spineColors.first, recent.spineColors.last, 0.5)!;
      final idleMid = Color.lerp(idle.spineColors.first, idle.spineColors.last, 0.5)!;
      expect(recentMid.g, greaterThan(idleMid.g + 0.12));
      expect(idle.ribbonColor, isNull);
      expect(idleFocused.ribbonColor, isNull);
      // 聚焦/最近在读描边更醒目
      expect(recentFocused.borderWidth, greaterThan(idle.borderWidth));
      expect(recent.titleColor.computeLuminance(), greaterThan(0.5));
      expect(idleFocused.spineColors.first.g, greaterThan(idle.spineColors.first.g));
    });
  });
}
