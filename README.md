<div align="center">
  <img src="docs/screenshots/mascot.png" width="120" alt="Mangalaxy 吉祥物" />
  <h1>Mangalaxy</h1>
  <p>基于 Flutter 开发的 Android 漫画阅读器 · 多数据源聚合 · 纯净阅读体验</p>
  <p>
    <a href="https://github.com/StarsSeaX/Mangalaxy/releases/latest"><img src="https://img.shields.io/github/v/release/StarsSeaX/Mangalaxy?style=flat-square&color=7b8cff&label=release" alt="最新版本"></a>
    <a href="https://github.com/StarsSeaX/Mangalaxy/actions/workflows/ci.yml"><img src="https://github.com/StarsSeaX/Mangalaxy/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
    <img src="https://img.shields.io/badge/Android-7.0%2B-3ddc84?style=flat-square&logo=android&logoColor=white" alt="Android 7.0+">
    <img src="https://img.shields.io/badge/Flutter-3.50%2B-54c5f8?style=flat-square&logo=flutter&logoColor=white" alt="Flutter 3.50+">
    <a href="LICENSE"><img src="https://img.shields.io/github/license/StarsSeaX/Mangalaxy?style=flat-square&color=7b8cff" alt="MIT License"></a>
  </p>
</div>

---

Mangalaxy 是一个基于 Flutter 开发的 Android 漫画阅读器，采用多数据源架构：内置「拷贝漫画」接口与网页两种通道以及 MangaDex 源，也支持导入和自定义数据源。

项目以 [MIT](LICENSE) 协议开源，欢迎提交 Issue 与 Pull Request。

## 界面预览

> 以下为真机界面截图，点击可查看原图。

<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/screenshots/discover.jpg" width="215" alt="发现页" /><br/>
      <b>发现</b><br/>
      <sub>搜索、搜索历史、推荐与题材 / 分类筛选</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/search.jpg" width="215" alt="搜索页" /><br/>
      <b>搜索</b><br/>
      <sub>按作品名 / 作者名 / 标签检索，多标签精准查找</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/ranking.jpg" width="215" alt="排行榜" /><br/>
      <b>排行榜</b><br/>
      <sub>男频 / 女频 × 日榜 / 周榜 / 月榜 / 总榜</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33%">
      <img src="docs/screenshots/shelf.jpg" width="215" alt="书架" /><br/>
      <b>书架</b><br/>
      <sub>3D 书架、网格、列表三种视图，支持状态筛选与继续阅读</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/reader.jpg" width="215" alt="阅读页与章末评论" /><br/>
      <b>阅读与读者评论</b><br/>
      <sub>多种阅读方向，每话末尾展示来自漫画源的读者评论</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/screenshots/reader-settings.jpg" width="215" alt="阅读设置" /><br/>
      <b>阅读设置</b><br/>
      <sub>方向、缩放、开页位置、自动翻页与显示项，打开即生效</sub>
    </td>
  </tr>
</table>

## 功能特性

- **发现页**：热门推荐、搜索（支持「作品名 / 作者名 / 标签」三种方式；标签搜索可多选，也可手动输入标签，与已选标签一起取交集精准定位作品）、可折叠的搜索历史；拷贝漫画的两种通道都提供完整筛选标签（题材 / 分类 / 状态 / 排序）与分页加载。
- **排行榜**：男频 / 女频 × 日榜 / 周榜 / 月榜 / 总榜，竖排列表展示封面、作者、周期热度，以及名次的上升 / 下降 / 持平。
- **书架**：3D 书架、网格、列表三种视图；支持排序、状态筛选、快速滚动与「继续阅读」。每条收藏会记录来源数据源，切换数据源后仍从原来源加载目录与进度；来源被移除时可搜索同名作品迁移、按作品 ID 重新关联或移出书架。
- **详情与阅读**：作者与标签可点击多选（选中后点旁边搜索按钮，按已选作者 / 标签组合查找相关作品）、完整目录与上次阅读进度标记。详情页展示连载状态、最后更新时间、完整简介与题材标签；作品含单行本 / 其它汉化版等版本时可在目录上方切换版本。阅读页提供从右到左、从左到右、从上到下（长条）三种方向，支持点击屏幕中心设置屏幕方向、页面缩放、开页位置、自动翻页、翻页动画、页面间隔、音量键翻页、屏幕常亮、时钟 / 进度 / 电量显示与全屏等选项，打开即生效并自动保存。每话末尾展示来自漫画源的读者评论（气泡云、可加载更多），不提供写评论功能；数据源不提供评论或该话暂无评论时不展示。
- **数据源管理**：支持新增「站点地址」或「接口地址」类型的自定义数据源，发布前可一键测试连通性与节点延迟；支持启用 / 停用、编辑、删除、恢复内置源，以及从 URL、本地文件或剪贴板导入 / 导出 JSON 配置（带导入预览）。
- **下载与缓存**：章节离线下载队列、失败重试、下载管理；图片磁盘缓存统计与一键清理。
- **个人中心**：「我的」页面集成浏览历史（最近 100 本，可回到上次阅读的章节与页码）、主题配色（10 套）、GitHub 仓库入口、检查新版本（GitHub Releases）与关于信息。
- **启动更新提示**：打开应用时自动检查 GitHub 最新 Release，有新版则在屏幕中央弹窗展示更新说明，可一键更新，也可勾选「不再提醒此版本」（新版本发布后仍会提醒）。

## 数据源说明

| 数据源 | 类型 | 默认节点 | 说明 |
| --- | --- | --- | --- |
| 拷贝漫画 | v3 接口 | `api.copy-manga.com` 等 | 默认主通道。请求接口时携带官方 App 的安全头信息，支持动态节点与失败自动降级。 |
| 拷贝漫画（网页版） | 站点地址 | `www.copy5000.com` 等 | 通过纯 HTTP 解析网页站，章节与页图内容本地解密。接口受限时作为备用通道。 |
| MangaDex | 接口地址 | `api.mangadex.org` | 使用 MangaDex 官方公开 API，优先返回中文章节。 |

- 章节评论：拷贝漫画的接口版与网页版均从拷贝评论接口读取；MangaDex 没有评论接口，阅读器不展示评论区。

- 启动时会在后台并发探测各数据源可用性，自动选择可用节点并缓存结果。
- 节点池、动态节点发现与超时、限流等异常提示都可在应用内查看和处理。

## 下载安装

前往 [Releases](https://github.com/StarsSeaX/Mangalaxy/releases) 页面下载最新版本的 APK 安装包。应用内「我的 → 检查新版本」也可以检测并下载更新。

- 系统要求：Android 7.0 及以上（推荐 Android 10 及以上）。
- 应用包名：`com.mangaku.reader`。

## 从源码构建

环境要求：

- Flutter 3.50+（Dart 3.14+）
- Android SDK（compileSdk / targetSdk 由 Flutter 工具链决定）与 JDK 17 或 21

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

构建产物位于 `build/app/outputs/flutter-apk/app-release.apk`。

> 发布签名：当前仓库默认使用调试签名以便直接 `flutter run --release`；自行发布时请配置自己的签名文件（`android/key.properties` 已在 `.gitignore` 中忽略）。

## 数据源配置导入

添加数据源页面支持以下来源：

- **URL**：填写 JSON 配置文件的直链，导入时会记录订阅地址，之后可在数据源列表中刷新；
- **本地文件**：通过系统文件选择器选择 `.json` 文件；
- **粘贴文本**：直接粘贴 JSON 内容。

示例配置见 [`examples/sources.example.json`](examples/sources.example.json)。支持单个源、源数组以及带 `sources` 字段的合集。

## 项目结构

```
lib/
  main.dart                    应用入口与底部导航外壳
  app_info.dart                版本号、UA 与仓库地址常量
  models.dart                  数据模型（Comic / Chapter / RankBoard 等）
  data/
    comic_source.dart          数据源抽象与通用异常
    criteria_search.dart       多条件（多标签 / 作者）交集检索
    source_config.dart         数据源配置、内置源与引擎定义
    source_registry.dart       数据源注册表（持久化 / 启停 / 迁移 / 探活）
    copymanga_source.dart      拷贝漫画 v3 接口源
    copymanga_site_source.dart 拷贝漫画网页通道源
    mangadex_source.dart       MangaDex 源
    site/                      网页站抓取、密文解密与 HTML 解析
    source_bundle.dart         源配置导入 / 导出解析
    source_fingerprint.dart    响应信封校验
    local_store.dart           书架 / 进度 / 主题 / 历史本地存储
    download_manager.dart      离线下载队列
    image_cache.dart           图片缓存管理
    update_checker.dart        GitHub Releases 版本检查与下载
    platform_bridge.dart       打开链接 / 安装 APK 的平台通道
  ui/                          各页面与通用组件
android/                       Android 原生工程（MethodChannel）
examples/                      示例源配置
docs/screenshots/              README 界面预览截图与吉祥物图标
docs/social-preview.jpg        GitHub 仓库社交预览图
test/                          单元测试与组件测试
tool/                          真网只读冒烟脚本
.github/                       Issue 模板、PR 模板与 CI 工作流
```

## 贡献

欢迎参与改进：提交 Issue 请使用仓库内的 Issue 模板，提交代码前请阅读 [CONTRIBUTING.md](CONTRIBUTING.md) 与 [行为准则](CODE_OF_CONDUCT.md)。

- 问题反馈：[新建 Issue](https://github.com/StarsSeaX/Mangalaxy/issues/new/choose)
- 安全漏洞：请按 [安全策略](SECURITY.md) 私下报告，不要公开提交

## 免责声明

- 本项目仅用于技术学习与研究，不提供、不存储、不托管任何漫画内容。
- 应用内所有漫画数据均来自第三方公开接口或网页，版权归原作者及相应平台所有。
- 请遵守所在地区法律法规，支持正版；如相关内容侵犯了您的权益，请联系删除。
- 使用本软件所产生的一切后果由使用者自行承担。

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
