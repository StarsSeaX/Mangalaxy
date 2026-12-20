import 'dart:convert';

/// 响应信封的身份校验。
///
/// 为什么要单独一步，而不是直接丢给解析器：
///   - 节点被 DNS 劫持 / 运营商插页面时，会返回 200 + HTML；
///   - 拷贝站点靠「废弃旧路由」改名接口，旧路由返回 200 + 空列表；
///   - `code 210` 是风控；`HTTP 200 + code 200 + results:null` 是官方对敏感接口的短频控。
///
/// 全部在进入业务解析之前拦下，各自带上能说人话的原因。
class Envelope {
  final bool ok;
  final Map<String, dynamic>? root;
  final String reason;
  final bool riskControl;
  final bool notJson;
  final bool emptyResults;

  /// 参数校验失败（如 `limit ≤ 30`）：源站用 code 210 返回，但并非风控，换节点也没用。
  final bool paramError;

  const Envelope._({
    required this.ok,
    this.root,
    this.reason = '',
    this.riskControl = false,
    this.notJson = false,
    this.emptyResults = false,
    this.paramError = false,
  });

  factory Envelope.ok(Map<String, dynamic> root) =>
      Envelope._(ok: true, root: root);

  factory Envelope.fail(
    String reason, {
    bool riskControl = false,
    bool notJson = false,
    bool emptyResults = false,
    bool paramError = false,
  }) => Envelope._(
    ok: false,
    reason: reason,
    riskControl: riskControl,
    notJson: notJson,
    emptyResults: emptyResults,
    paramError: paramError,
  );
}

const int kRiskControlCode = 210;

class SourceFingerprint {
  static Envelope parseEnvelope(String body) {
    final text = body.replaceFirst(RegExp(r'^[\uFEFF\s]+'), '');
    if (text.isEmpty) return Envelope.fail('空响应', notJson: true);
    if (!text.startsWith('{')) {
      if (text.startsWith('<')) {
        return Envelope.fail('返回的是网页而不是接口数据（节点可能被劫持，或填成了网页地址）', notJson: true);
      }
      return Envelope.fail(
        '接口返回拒绝响应：${text.substring(0, text.length < 40 ? text.length : 40)}（该接口可能已关闭或被风控）',
        notJson: true,
      );
    }
    Map<String, dynamic> root;
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map) {
        return Envelope.fail('JSON 解析失败（响应被截断？）', notJson: true);
      }
      root = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return Envelope.fail('JSON 解析失败（响应被截断？）', notJson: true);
    }
    final codeRaw = root['code'];
    final code = codeRaw is num ? codeRaw.toInt() : int.tryParse('$codeRaw');
    if (code == null) return Envelope.fail('返回结构不是拷贝 v3 接口（缺 code）');
    final message = '${root['message'] ?? ''}';
    if (code != 200) {
      if (code == kRiskControlCode) {
        // 210 既是风控码，也被源站拿来返回参数校验错误（如「請確認輸入值小於或等於 30」）
        // 和反盗版 / 旧客户端限制（「請到官網更新最新APP…破解版本…等待1小時」）。
        final antiCrack =
            message.contains('破解') ||
            message.contains('最新APP') ||
            message.contains('最新app') ||
            message.contains('最新版APP') ||
            message.contains('最新版本');
        final looksRisk =
            antiCrack ||
            message.isEmpty ||
            message.contains('風控') ||
            message.contains('风控') ||
            message.contains('異常') ||
            message.contains('异常') ||
            message.contains('頻繁') ||
            message.contains('频繁') ||
            message.contains('冷卻') ||
            message.contains('冷却');
        if (looksRisk) {
          return Envelope.fail(
            antiCrack
                ? '源站暂时限制了访问（提示更新正版 APP / 检测到破解版，通常等待约 1 小时自动解除）：$message'
                : '源站风控冷却中（同 IP 被判定过异常，约 1 小时自动解除）：$message',
            riskControl: true,
          );
        }
        return Envelope.fail(
          '接口拒绝了请求参数（$message）——该接口的取值超出源站限制，请重试或切换数据源',
          paramError: true,
        );
      }
      return Envelope.fail('接口返回 code=$code $message'.trim());
    }
    final results = root['results'];
    if (results is! Map) {
      if (results == null && root.containsKey('results')) {
        return Envelope.fail(
          '源站暂时没有返回数据（results=null）——官方对详情/目录/页图接口限流，等几分钟再试，或切飞行模式/换网络换个出口 IP',
          riskControl: true,
          emptyResults: true,
        );
      }
      return Envelope.fail('返回结构不是拷贝 v3 接口（缺 results）');
    }
    return Envelope.ok(Map<String, dynamic>.from(results));
  }

  /// 网页站首页的三条特征：`content-box` + `swiperlist` + `comicrank`（同时命中才算）。
  static bool looksLikeSiteHome(String html) {
    if (html.length < 200) return false;
    final lower = html.toLowerCase();
    return lower.contains('content-box') &&
        lower.contains('swiperlist') &&
        lower.contains('comicrank');
  }
}
