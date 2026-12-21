<div align="center">
  <img src="docs/screenshots/mascot.png" width="120" alt="Mangalaxy 吉祥物" />
  <h1>Mangalaxy</h1>
  <p>基于 Flutter 开发的 Android 漫画阅读器 · 多数据源聚合 · 纯净阅读体验</p>
  <p>
    <a href="https://github.com/StarsSeaX/Mangalaxy/releases/latest"><img src="https://img.shields.io/github/v/release/StarsSeaX/Mangalaxy?style=flat-square&color=7b8cff&label=release" alt="最新版本"></a>
    <a href="https://github.com/StarsSeaX/Mangalaxy/actions/workflows/ci.yml"><img src="https://github.com/StarsSeaX/Mangalaxy/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI"></a>
    <img src="https://img.shields.io/badge/Android-7.0%2B-3ddc84?style=flat-square&logo=android&logoColor=white" alt="Android 7.0+">
    <img src="https://img.shields.io/badge/Flutter-3.50%2B-54c5f8?style=flat-square&logo=flutter&logoColor=white" alt="Flutter 3.50+">
    <a href="LICENSE"><img src="https://img.shields.io/github/license/StarsSeaX/Mangalaxy?style=flat-square&color=7b8cff" alt="MIT License"></a>
  </p>
  <p>
    <a href="https://github.com/StarsSeaX/Mangalaxy/releases/latest"><b>⬇️ 下载最新版 APK</b></a>
    &nbsp;·&nbsp;
    <a href="CHANGELOG.md">更新日志</a>
    &nbsp;·&nbsp;
    <a href="https://github.com/StarsSeaX/Mangalaxy/issues/new/choose">反馈问题</a>
  </p>
</div>

---

Mangalaxy 是一个基于 Flutter 开发的 Android 漫画阅读器，采用多数据源架构：内置「拷贝漫画」接口与网页两种通道以及 MangaDex 源，也支持导入和自定义数据源。

- **找漫画**：作品名 / 作者名 / 多标签交集搜索，题材筛选与男女频排行榜。
- **读漫画**：三种阅读方向、双指缩放、可拖动进度条、书签与自动记录进度。
- **管书架**：3D 书架 / 网格 / 列表视图，状态筛选、「有新章节」提醒与来源迁移。
- **离线看**：章节下载、失败重试与图片磁盘缓存，断网也能继续阅读。

项目以 [MIT](LICENSE) 协议开源，欢迎提交 Issue 与 Pull Request。

## 目录

- [界面预览](#界面预览)
- [功能特性](#功能特性)
- [数据源说明](#数据源说明)
- [下载安装](#下载安装)
- [从源码构建](#从源码构建)
- [数据源配置导入](#数据源配置导入)
- [项目结构](#项目结构)
- [常见问题](#常见问题)
- [贡献](#贡献)
- [免责声明](#免责声明)
- [开源协议](#开源协议)

## 界面预览

> 以下为真机界面截图，点击图片可查看原图。

<table>
  <tr>
    <td align="center" width="33%">
      <a href="docs/screenshots/discover.jpg"><img src="docs/screenshots/discover.jpg" width="215" alt="发现页" /></a><br/>
      <b>发现</b><br/>
      <sub>搜索、搜索历史、推荐与题材 / 分类筛选</sub>
    </td>
    <td align="center" width="33%">
      <a href="docs/screenshots/search.jpg"><img src="docs/screenshots/search.jpg" width="215" alt="搜索页" /></a><br/>
      <b>搜索</b><br/>
      <sub>按作品名 / 作者名 / 标签检索，多标签精准查找</sub>
    </td>
    <td align="center" width="33%">
      <a href="docs/screenshots/ranking.jpg"><img src="docs/screenshots/ranking.jpg" width="215" alt="排行榜" /></a><br/>
      <b>排行榜</b><br/>
      <sub>男频 / 女频 × 日榜 / 周榜 / 月榜 / 总榜</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33%">
      <a href="docs/screenshots/shelf.jpg"><img src="docs/screenshots/shelf.jpg" width="215" alt="书架" /></a><br/>
      <b>书架</b><br/>
      <sub>3D / 网格 / 列表三种视图，状态筛选、「有新章节」提醒与继续阅读</sub>
    </td>
    <td align="center" width="33%">
      <a href="docs/screenshots/reader.jpg"><img src="docs/screenshots/reader.jpg" width="215" alt="阅读页与章末评论" /></a><br/>
      <b>阅读与读者评论</b><br/>
      <sub>多种阅读方向、双指缩放与底部进度条，章末展示读者评论</sub>
    </td>
    <td align="center" width="33%">
      <a href="docs/screenshots/reader-settings.jpg"><img src="docs/screenshots/reader-settings.jpg" width="215" alt="阅读设置" /></a><br/>
      <b>阅读设置</b><br/>
      <sub>方向、页面缩放、开页位置、自动翻页与显示项，打开即生效</sub>
    </td>
  </tr>
</table>

## 功能特性

### 发现与搜索
- **发现页**：热门推荐、搜索历史（可折叠）；拷贝漫画的两种通道都提供完整筛选标签（题材 / 分类 / 状态 / 排序）与分页加载。
- **三种搜索方式**：按「作品名 / 作者名 / 标签」检索。
- **多标签精准搜索**：标签可多选，也可手动输入标签（多个用空格、逗号、顿号或分号分隔）与已选标签一起取**交集**；兼容繁体 / 简体写法并自动去重（如「愛情」与「爱情」视为同一标签）。
- **排行榜**：男频 / 女频 × 日榜 / 周榜 / 月榜 / 总榜，竖排列表展示封面、作者、周期热度，以及名次的上升 / 下降 / 持平。

### 详情与阅读
- **详情页**：展示连载状态、最后更新时间、最新章节、完整简介与题材标签；作品含单行本 / 其它汉化版等版本时可在目录上方切换版本；带上次阅读进度标记。
- **作者与标签多选**：点击作者名或标签即可选中（高亮显示），选中一个或多个后点旁边的「搜索」按钮，按已选作者 / 标签组合查找相关作品；同时选择作者与标签时按「该作者作品中包含全部已选标签」匹配。
- **阅读器**：支持从右到左、从左到右、从上到下（长条）三种阅读方向；提供屏幕方向、页面缩放（匹配宽度 / 适应屏幕）、开页位置、自动翻页、翻页动画、页面间隔、音量键翻页、屏幕常亮、时钟 / 进度 / 电量显示与全屏等设置，改动即时生效并自动保存。
- **添加书签**：阅读页底部栏点书签按钮，在屏幕中心弹出小窗询问是否在此处添加书签，可输入书签名字（默认「章节 · 第 N 页」），取消 / 确定；所有阅读方向都定位到当前页。
- **双指缩放**：两种阅读模式均可用双指缩放漫画——两指张开放大两指所在位置、两指捻合缩小，最小回到原始大小（最大 4 倍）；放大后单指拖动平移查看，翻页与长条滚动暂时锁定，缩回原始大小或跳页 / 换章后自动恢复。
- **阅读进度条**：阅读页底部栏提供可拖动进度条与当前页 / 总页数，拖动即可快速跳页，适配从左到右、从右到左与从上到下三种阅读方向，并随书签 / 设置等底部按钮一起显示或隐藏；长条模式限制松手后的最大惯性速度并按页高定位，从尾部大幅快速回翻不会直接跳回漫画开头。
- **读者评论**：每话末尾展示来自漫画源的读者评论（气泡云、可加载更多），不提供写评论功能；数据源不提供评论或该话暂无评论时不展示。

### 书架与数据
- **书架**：3D 书架、网格、列表三种视图；支持排序、状态筛选（全部 / 在读 / 有新章节 / 连载中 / 已完结）、快速滚动与「继续阅读」。「有新章节」列出最新话还没读过的作品并在卡片上标注，读到最新话后自动消失。每条收藏会记录来源数据源，切换数据源后仍从原来源加载目录与进度；来源被移除时可搜索同名作品迁移、按作品 ID 重新关联或移出书架。移出书架前会在屏幕中心弹出确认小窗（展示封面、名字与作者，取消 / 确认）。
- **书签**：「我的 → 书签」集中展示书签名字、漫画封面、漫画名、作者名与对应第几话第几页；点击可跳回该位置继续阅读，点右侧 × 会弹出居中确认小窗（显示书签名字，取消 / 确认）移除书签。
- **数据源管理**：支持新增「站点地址」或「接口地址」类型的自定义数据源，发布前可一键测试连通性与节点延迟；支持启用 / 停用、编辑、删除、恢复内置源，以及从 URL、本地文件或剪贴板导入 / 导出 JSON 配置（带导入预览）。
- **下载与缓存**：章节离线下载队列、失败重试、下载管理；图片磁盘缓存统计与一键清理。
- **个人中心**：「我的」页面集成浏览历史（最近 100 本，可回到上次阅读的章节与页码）、书签、下载管理、主题配色（10 套）、GitHub 仓库入口、检查新版本（GitHub Releases）与关于信息。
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

前往 [Releases](https://github.com/StarsSeaX/Mangalaxy/releases/latest) 页面下载最新版本的 APK 安装包。应用内「我的 → 检查新版本」也可以检测并下载更新。

- 系统要求：Android 7.0 及以上（推荐 Android 10 及以上）。
- 应用包名：`com.mangaku.reader`。
- 首次安装若提示「未知来源」，请在系统设置中允许安装未知应用。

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

如果下载依赖较慢，可切换国内镜像后重试：

```bash
# Git Bash / macOS / Linux
export PUB_HOSTED_URL=https://pub.flutter-io.cn
export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
```

> 发布签名：当前仓库默认使用调试签名以便直接 `flutter run --release`；自行发布时请配置自己的签名文件（`android/key.properties` 已在 `.gitignore` 中忽略）。

可选：运行只读真网冒烟脚本，检查内置源当前是否可用（会访问网络，不做任何写入）：

```bash
dart run tool/live_probe.dart
```

测试覆盖搜索 / 筛选、书架、阅读器、数据源解析与导入等模块，CI 会在推送到 `main` 与提交 Pull Request 时自动运行 `flutter analyze` 和 `flutter test`。

## 数据源配置导入

在应用内「数据源管理 → 添加数据源」中，支持以下来源：

- **URL**：填写 JSON 配置文件的直链（如 GitHub raw 链接），导入时会记录订阅地址，之后可在数据源列表中刷新；链接返回普通网页时会给出提示，不会当作配置导入。
- **本地文件**：通过系统文件选择器选择 `.json` 文件；
- **粘贴文本 / 剪贴板**：直接粘贴 JSON 内容，导入前会展示预览（新增 / 更新 / 无效项）。
- **手动填写**：在表单里逐项填写节点地址、名称等信息，发布前可一键测试连通性。

示例配置见 [`examples/sources.example.json`](examples/sources.example.json)。支持单个源、源数组以及带 `sources` 字段的合集。

| 字段 | 说明 |
| --- | --- |
| `id`（或 `key`） | 源唯一标识；自建源用自定义 ID |
| `name` | 显示名称 |
| `engine`（或 `type`） | 引擎：`copymanga`（v3 接口）、`copymanga_web`（网页版）、`mangadex` |
| `hosts` | 节点地址，可写字符串或字符串数组（多个节点自动探测与降级） |
| `homepage` / `referer` | 站点主页 / 请求来源，可选 |
| `coverBase` | 封面地址前缀，可选 |
| `note` | 备注，可选 |
| `enabled` | 是否启用，默认 `true` |

## 项目结构

```
lib/
  main.dart                    应用入口与底部导航外壳
  app_info.dart                版本号、UA 与仓库地址常量
  models.dart                  数据模型（Comic / Chapter / Bookmark / SearchCriteria 等）
  data/
    comic_source.dart          数据源抽象、通用异常与默认检索逻辑
    criteria_search.dart       多条件（作者 + 多标签）组合检索与过滤分页
    copymanga_source.dart      拷贝漫画 v3 接口源
    copymanga_site_source.dart 拷贝漫画网页通道源
    mangadex_source.dart       MangaDex 源
    site/                      网页站抓取、密文解密与 HTML 解析
    source_config.dart         数据源配置、内置源与引擎定义
    source_registry.dart       数据源注册表（持久化 / 启停 / 迁移 / 探活）
    source_bundle.dart         源配置导入 / 导出解析
    source_import.dart         远程配置下载、网页链接识别与导入计划
    source_fingerprint.dart    响应信封校验
    local_store.dart           书架 / 进度 / 书签 / 主题 / 历史本地存储
    storage.dart               键值存储抽象（单测用内存实现，真机落 JSON 文件）
    download_manager.dart      离线下载队列
    image_cache.dart           图片缓存管理
    update_checker.dart        GitHub Releases 版本检查与下载
    platform_bridge.dart       打开链接 / 安装 APK 的平台通道
    http.dart                  网络请求辅助（UA、错误描述与超时）
    file_picker.dart           配置文件选择
    reader_prefs.dart          阅读设置持久化
    reader_platform.dart       阅读器平台通道
    probe_cache.dart           节点探测结果缓存
    comment_parser.dart        读者评论数据解析
  ui/                          各页面与通用组件（发现 / 搜索 / 详情 / 阅读 / 书架 / 书签 / 排行 / 数据源…）
android/                       Android 原生工程（MethodChannel）
examples/                      示例源配置
docs/screenshots/              README 界面预览截图与吉祥物图标
docs/social-preview.jpg        GitHub 仓库社交预览图
test/                          单元测试与组件测试
tool/live_probe.dart           只读真网冒烟脚本
.github/                       Issue 模板、PR 模板、CI 工作流与社区健康文件
```

## 常见问题

**导入链接时提示「该链接返回的是网页，不是源配置 JSON」？**
填写的是普通网页地址（例如带 `utm_source` 等参数的链接），返回的是 HTML 页面。请改用配置文件的直链，如 GitHub 的 `raw.githubusercontent.com/...` 或 Gist raw 链接；也可以把 JSON 内容直接粘贴到「粘贴配置」区域导入。

**提示「配置文件过大（超过 512 KB）」？**
源配置只是几 KB 的 JSON。超过 512 KB 基本可以确定链接不是配置 JSON（例如误填了下载页或网页直链）。请确认链接返回的是 JSON 文本。

**某个数据源加载失败或提示节点超时？**
到「数据源管理」里测试连通性，切换或新增其他节点（拷贝漫画可切换接口版 / 网页版），也可以恢复默认内置源配置。应用会在启动时自动探测并选择可用节点。

**标签搜索找不到预期作品 / 繁体简体对不上？**
搜索会自动把繁体与简体写法视为同一标签（如「愛情」与「爱情」）；手动输入的标签可以一次输入多个（空格、逗号、顿号或分号分隔），多标签按交集筛选。

**阅读页没有显示评论区？**
MangaDex 源不提供评论接口，不展示评论区；拷贝漫画源在该话暂无评论或评论接口受限时同样不展示。评论区仅展示读者评论，不支持发表评论。

**阅读时怎么放大漫画查看细节？**
在阅读页用两根手指在屏幕上张开放大（最大 4 倍，以两指所在位置为中心），捻合缩小，最小回到原始大小；放大后可用单指拖动平移画面，跳页、换章或切换阅读方向后会自动复位。另外也可以在阅读设置里调整「页面缩放」（匹配宽度 / 适应屏幕）。

**书架里的作品来源数据源被删除了？**
书架会保留条目，可点开该作品搜索同名作品进行迁移，或按作品 ID 重新关联到当前数据源，也可以直接移出书架。

## 贡献

欢迎参与改进：提交 Issue 请使用仓库内的 Issue 模板，提交代码前请阅读 [CONTRIBUTING.md](CONTRIBUTING.md) 与 [行为准则](CODE_OF_CONDUCT.md)。

- 问题反馈：[新建 Issue](https://github.com/StarsSeaX/Mangalaxy/issues/new/choose)
- 提交代码：[Pull Request 模板](.github/PULL_REQUEST_TEMPLATE.md) · 请确保 `flutter analyze` 与 `flutter test` 通过
- 更新日志：见 [CHANGELOG.md](CHANGELOG.md)
- 安全漏洞：请按 [安全策略](SECURITY.md) 私下报告，不要公开提交

## 免责声明

- 本项目仅用于技术学习与研究，不提供、不存储、不托管任何漫画内容。
- 应用内所有漫画数据均来自第三方公开接口或网页，版权归原作者及相应平台所有。
- 请遵守所在地区法律法规，支持正版；如相关内容侵犯了您的权益，请联系删除。
- 使用本软件所产生的一切后果由使用者自行承担。

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
