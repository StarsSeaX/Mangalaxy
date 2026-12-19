# 贡献指南

感谢你愿意为 Mangalaxy 做出贡献。

## 提交问题

- 提交 Issue 前请先搜索是否已有相同问题。
- Bug 反馈请附上：应用版本、Android 版本与机型、复现步骤、实际结果与预期结果；如有界面问题请附带截图或录屏。
- 请勿在 Issue 中粘贴个人隐私信息（如真实 IP、账号、设备标识等）。

## 提交代码

1. Fork 本仓库并从 `main` 创建分支：`git checkout -b feat/your-feature`。
2. 保持代码风格与现有代码一致，提交前执行：

   ```bash
   dart format lib test
   flutter analyze
   flutter test
   ```

3. 新功能或缺陷修复请补充对应的测试用例。
4. 提交 Pull Request 并说明改动内容与验证方式。

## 数据源相关

- 请勿在代码或提交记录中硬编码个人账号、Cookie、代理地址等敏感信息。
- 新增数据源请实现 `lib/data/comic_source.dart` 中的 `ComicSource` 抽象，并在 `SourceEngine` 与 `SourceFactory` 中注册。
