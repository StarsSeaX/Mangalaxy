# 贡献指南

感谢你愿意为 Mangalaxy 做出贡献！无论是反馈问题、改进文档还是提交代码，都欢迎参与。

参与本项目即表示你同意遵守 [行为准则](CODE_OF_CONDUCT.md)。

## 提交问题

- 提交 Issue 前请先搜索是否已有相同问题。
- Bug 反馈请使用「问题反馈」模板，并尽量填写完整：应用版本（「我的」页面查看）、Android 版本与机型、使用的数据源、涉及的页面、复现步骤、实际结果与预期结果；如有界面问题请附带截图或录屏。
- 功能建议请使用「功能建议」模板，说明想解决的问题与期望的方案。
- 请勿在 Issue 中粘贴个人隐私信息（如真实 IP、账号、Cookie、设备标识等）。
- 安全问题请勿公开提交，按 [安全策略](SECURITY.md) 私下反馈。

## 开发环境

- Flutter 3.50+（Dart 3.14+）
- Android SDK 与 JDK 17 / 21（构建 Release 包时需确保 `JAVA_HOME` 指向 JDK 17 或 21）
- 若网络访问 pub.dev 较慢，可设置镜像环境变量：

  ```bash
  export PUB_HOSTED_URL=https://pub.flutter-io.cn
  export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
  ```

## 提交代码

1. Fork 本仓库并从 `main` 创建分支：`git checkout -b feat/your-feature`。
2. 保持代码风格与现有代码一致，提交前执行：

   ```bash
   dart format lib test
   flutter analyze
   flutter test
   ```

3. 新功能或缺陷修复请补充对应的测试用例（测试位于 `test/`）。
4. 涉及界面的改动请附上新旧对比截图，并确认深色 / 浅色主题下均正常显示。
5. 如改动影响功能或修复了问题，请在 `CHANGELOG.md` 中补充对应条目。
6. 按 [提交说明模板](.github/PULL_REQUEST_TEMPLATE.md) 填写 Pull Request，说明改动内容与验证方式。

## 代码约定

- 面向用户的中文文案保持简体中文，状态类文案统一使用「连载中 / 已完结」等规范表达。
- 数据源统一的异常使用 `SourceException` 及其子类（`RiskControlException`、`InvalidRequestException` 等），便于界面统一提示。
- 不要直接修改 `appVersion` 以外的版本号引用；发版时由维护者同步 `pubspec.yaml` 与 `lib/app_info.dart`。

## 数据源相关

- 请勿在代码或提交记录中硬编码个人账号、Cookie、代理地址等敏感信息。
- 新增数据源请实现 `lib/data/comic_source.dart` 中的 `ComicSource` 抽象，并在 `SourceEngine` 与 `SourceFactory` 中注册。
- 评论等可选能力在源未实现时保持默认返回 `null`，界面会自动隐藏对应区域。

## 文档与素材

- 界面截图放在 `docs/screenshots/`，README 的「界面预览」会引用它们；追加截图时请压缩为宽度 640px 左右的 JPEG。
- 文档修改请保持与当前版本功能一致，避免出现过时的版本号或已移除的功能。
