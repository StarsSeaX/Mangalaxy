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

| 模块 | 能做什么 |
| --- | --- |
| **找漫画** | 作品名 / 作者名 / 多标签交集搜索，题材筛选与男女频排行榜 |
| **读漫画** | 三种阅读方向、双指缩放、可拖动进度条、边界滑出上一话 / 下一话、书签与自动记录进度 |
| **管书架** | 3D 书架 / 网格 / 列表视图，按作品名 / 作者名 / 标签搜索，状态筛选与「有新章节」提醒 |
| **离线看** | 章节下载、失败重试与图片磁盘缓存，断网也能继续阅读 |
| **防误触** | 顶层页面 1.5 秒内连按两次返回才退出，子页面照常逐级返回 |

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
      <sub>3D / 网格 / 列表视图，作品名 / 作者名 / 标签搜索与状态筛选</sub>
    </td>
    <td align="center" width="33%">
      <a href="docs/screenshots/reader.jpg"><img src="docs/screenshots/reader.jpg" width="215" alt="阅读页与章末评论" /></a><br/>
      <b>阅读与读者评论</b><br/>
      <sub>多种阅读方向、双指缩放、进度条与边界翻话提示，章末展示读者评论</sub>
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
- **发现页**：热门推荐、可折叠搜索历史；拷贝漫画双通道提供题材 / 分类 / 状态 / 排序筛选与分页加载。
- **三种搜索方式**：按作品名、作者名或标签检索。
- **多标签交集**：标签可多选，也可手动输入（空格、逗号、顿号或分号分隔）并与已选标签取**交集**；自动忽略繁简体差异与重复（如「愛情」与「爱情」视为同一标签）。
- **排行榜**：男频 / 女频 × 日榜 / 周榜 / 月榜 / 总榜，展示封面、作者、周期热度与名次升降。
- **返回键防误触**：在「发现 / 排行 / 书架 / 我的」等顶层页面按返回键或手势返回时，底部提示「退出请再戳一下返回键哦~」，1.5 秒内再按一次才退出应用；超时提示消失，再按重新计时。搜索、详情、阅读等子页面仍按一次返回上一级。

### 详情与阅读
- **详情页**：展示连载状态、最后更新时间、最新章节、简介与题材标签；可切换单行本 / 其它汉化版等版本，并标记上次阅读进度。
- **作者与标签组合**：点选作者 / 标签后搜索相关内容；同时选中时匹配「该作者作品中包含全部已选标签」的作品。
- **阅读器**：支持从右到左、从左到右、从上到下（长条）三种方向；屏幕方向、页面缩放（匹配宽度 / 适应屏幕）、开页位置、自动翻页、翻页动画、页面间隔、音量键翻页、屏幕常亮、时钟 / 进度 / 电量与全屏等设置即时生效并自动保存。切换上一话 / 下一话后固定从新话第一页开始（长条模式回到顶部），不会沿用上一话的页码或评论尾页。
- **双指缩放**：两指张开放大（以两指为中心，最大 4 倍）、捻合缩小至原始大小；放大后单指拖动平移，期间锁定翻页与滚动，跳页、换章或切换方向后自动复位。
- **进度条**：底部可拖动进度条与当前页 / 总页数，适配三种方向并随底部栏显隐；长条模式按页高定位并限制惯性速度，快速回翻不会跳回漫画开头。
- **边界翻话**：长条模式滚到最底（有评论区时在评论区之后）/ 最顶，或分页模式翻到最后一页 / 第一页后继续按阅读方向拖动，边缘会滑出「前往下一话 / 上一话」卡片并显示目标章节名。卡片随手指露出，累计拖动约 56 逻辑像素才展开，点击即切换章节；松手 3 秒后自动收起，反向滚动、点按页面或呼出设置也会收起。已到头时轻提示「已是第一话 / 已是最后一话」（约 2 秒）；双指缩放与拖动进度条时不触发。分页模式的方向自动跟随左→右 / 右→左设置。
- **书签**：底部书签按钮弹出居中输入小窗（默认「章节 · 第 N 页」），三种方向均定位当前页；在「我的 → 书签」集中管理，点击即可跳回阅读。章节下架或换位时会自动尝试找回（已下载文件 → 全部目录按 cid / 名称 → 其他分组）；确实找不回则标记「章节已下架」并提示，不自动删除书签。
- **读者评论**：每话末尾展示来源读者评论，可加载更多；仅展示，不支持发表。

### 书架与数据
- **书架视图**：3D 书架、网格、列表三种视图；支持排序、状态筛选（全部 / 在读 / 有新章节 / 连载中 / 已完结）、快速滚动与「继续阅读」。
- **书架搜索**：只在书架内查找，不联网。可选「作品名 / 作者名 / 标签」三种类型，多个关键词、作者名或标签用空格、逗号、顿号或分号分隔并取交集；标签仅手动输入、不提供预设列表；忽略大小写与繁简差异（如搜「总之」可命中「總之就是非常可愛」）。
- **有新章节**：只认「全部」分组（来源默认分组），其他分组更新不提示也不清除。加入书架时以当时「全部」最新话进已见集合；之后出现更新话才提示；**把当前最新话从第一页看到最后一页**（长条模式滚到章节末尾）才清除，只打开、跳页未到末尾或看旧章都不算；看完再回看旧章不会重新提示。移出后再加入按当时最新话重建基准；来源临时返回旧目录会先记为待确认，连续两次一致才按下架处理，下架的话移出已见，重新上架会再次提示。
- **书签管理**：「我的 → 书签」展示书签名字、封面、漫画名、作者与对应章节页；点击跳回，点 × 居中确认移除。章节被下架 / 挪到其他分组时自动改绑并继续阅读（页数变少会截到最后一页）；找不回时弹窗提供「去详情页 / 移除书签 / 取消」，列表置灰并显示「章节已下架」，恢复后再次打开自动复位。
- **数据源管理**：新增站点 / 接口类型自定义源，发布前一键测试连通性与延迟；支持启用 / 停用、编辑、删除、恢复默认，以及从 URL、本地文件或剪贴板导入导出 JSON（导入前可预览，导出复制到剪贴板）。
- **下载与缓存**：离线下载队列、失败重试、下载管理；图片磁盘缓存统计与一键清理。
- **个人中心**：「我的」集成浏览历史（最近 100 本，可回到上次章节页码）、书签、下载管理、主题配色（10 套）、仓库入口、检查更新与关于。
- **更新提示**：启动时检查 GitHub 最新 Release，有新版居中弹窗展示更新说明，可一键更新，也可勾选「不再提醒此版本」跳过（下个版本仍会提醒）。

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
  models.dart                  数据模型（Comic / SeenChapter / Chapter / Bookmark / SearchCriteria 等）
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
    bounded_pool.dart          有界并发执行（书架后台同步提速）
    zh_convert.dart            繁简单字映射（搜索与标签匹配折叠繁简差异）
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

**导入提示「该链接返回的是网页，不是源配置 JSON」？**
填的是普通网页地址。改用配置 JSON 的直链（如 `raw.githubusercontent.com`、Gist raw），或直接粘贴 JSON 内容导入。

**提示「配置文件过大（超过 512 KB）」？**
源配置通常只有几 KB，多半是链接填错了，确认链接返回的是 JSON 文本。

**数据源加载失败或节点超时？**
到「数据源管理」测连通性，切换 / 新增节点或恢复默认；应用启动时也会自动选可用节点。

**标签搜索找不到预期作品 / 繁简体对不上？**
繁简体写法的标签、作品名与作者名会自动视为相同；多个标签用空格、逗号、顿号或分号分隔，按交集筛选。

**书架搜索怎么按标签 / 多个作者找？**
在书架搜索框下方选择「作品名 / 作者名 / 标签」：作品名支持多关键词，作者名与标签分别要求作品包含全部指定作者或全部标签（空格、逗号、顿号或分号分隔取交集）；标签只手动输入，可选 `#` 前缀，仅搜索书架内作品。

**按返回键怎么没有直接退出应用？**
在顶层页面（发现 / 排行 / 书架 / 我的）按一次返回会先在底部提示，1.5 秒内再按一次才退出；子页面按一次即返回上一级。

**阅读页没有评论区？**
MangaDex 无评论接口，拷贝漫画该话暂无评论或接口受限时也不显示；仅展示评论，不支持发表。

**阅读时怎么放大漫画？**
阅读页双指张开放大（最大 4 倍，以两指为中心）、捻合缩小，放大后单指拖动平移；跳页、换章或切换方向后自动复位。也可在阅读设置里调「页面缩放」。

**划到最底 / 最顶怎么去下一话 / 上一话？**
长条模式滚到最底（有评论区时在评论区之后）继续上滑，或滚到最顶继续下滑；分页模式在最后一页 / 第一页继续按阅读方向拖动，边缘会滑出「前往下一话 / 上一话」卡片，拖动约 56 逻辑像素后展开（未到阈值松手会缩回），点击即可切换。松手后约 3 秒自动收起，反向滑动、点按页面或打开设置也会收起；到头时只提示「已是第一话 / 已是最后一话」（约 2 秒）。

**切换章节后会从第一页开始吗？**
会。无论点边界卡片还是底部栏的上一话 / 下一话，新话在分页模式固定从第 1 页开始、长条模式从顶部开始，不受上一话页码、评论尾页、章节页数或快速连续切章影响。从书架 / 详情页的「继续阅读」、书签或历史记录进入某一话时，仍会定位到保存的页码（超出页数会截到最后一页）。

**「有新章节」是怎么判定的？**
只看「全部」分组：加入时最新话与完整看完的最新话记入已见集合，当前最新话不在集合里就显示；看到最新话最后一页才清除，回看旧章不重现。下架后重新上架会再次提示，其他分组更新不算。

**书签打开的章节下架了怎么办？**
书签不会自动删除：会依次尝试本地下载、全部目录与其他分组找回并改绑；确实找不到会标记「章节已下架」，弹窗可去详情页、移除书签或取消，章节恢复后自动复位。

**书架里的作品来源被删了？**
条目仍会保留：可搜索同名作品迁移、按作品 ID 重新关联，或移出书架。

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
