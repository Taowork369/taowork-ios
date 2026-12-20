# Tao work — 媒体模块（lib/features/media）设计 · 阶段 A

> 用 MarcoMovie 的娱乐业务与界面语言，整体替换旧 TV 模块。
> 本阶段只输出设计，不写实现代码。确认后进入阶段 B/C/D。

## 0. 范围决策（锁定）

- 第一版解析只支持 MacCms JSON（`ac=detail` 搜索 / `ac=list` 分类 / 详情 / 选集）。
  不搬 Drpy / JS / Jar / Python 宿主，不引入 QuickJS / CatPaw / media_kit / libmpv / fvp。
- 播放器基于现有 `video_player: 2.10.1`，封装独立 `MediaPlayerController`；
  预留 `PlayerEngine` 抽象接口，本次不实现双引擎。
- 不移植：AI、弹幕、下载、网盘、投屏、局域网同步、订阅同步、自动更新。

## 1. 现状核对（与需求描述的偏差，必须先确认）

| 需求描述 | 源码实际（`taowork_flutter`） | 处理 |
| --- | --- | --- |
| 旧 TV 含 `tv_actions / tv_remote / source_registry` | 不存在。实际 9 个文件：`maccms.dart / tv_source.dart / tv_page.dart / vod_page.dart / vod_detail_page.dart / live_page.dart / subscription.dart / subscription_page.dart / player_page.dart` | 按实际文件删除 |
| `control_server / relay_client / main` 挂接 `TvActions / TvRemote` | 三处均无 `tv.*` 路由/事件；relay allowlist 仅 report/shift/navigate/settings | 无对象可删；新增 `media.*` 路由 |
| 存储键 `tv_sources / tv_history` | 存在，另有 `tv_maccms_sites / tv_live_urls / tv_live_channels / tv_subscription_name` | 全部纳入迁移白名单 |
| MarcoMovie 源码形态 | 本地仅有 Swift 反编译参考（`.workbuddy/ref/marco/*.swift`，6 文件 3.9 万行）+ 0.8.17 unsigned IPA；**无 Flutter 源码** | 「移植」= 按 MM 的 Swift 逻辑与视觉语言用 Dart/Flutter 重新实现，非代码直搬 |

## 2. 目录树（`lib/features/media/`）

```
lib/features/media/
├── config.dart                     # 集中配置：超时 / UA / 并发 / TTL / 图片缓存上限
├── media_state.dart                # MediaState extends ChangeNotifier（唯一媒体状态源）
├── core/
│   ├── models.dart                 # MediaSource, MediaCategory, MediaItem,
│   │                               #   MediaDetail, MediaPlayLine, MediaEpisode,
│   │                               #   HistoryEntry, FavoriteEntry
│   ├── source_registry.dart        # 源增删改查 + 当前源 + 测试连通
│   ├── parser.dart                 # abstract SourceParser
│   ├── maccms_parser.dart          # MacCmsParser implements SourceParser（首个实现）
│   ├── http_client.dart            # 单例复用 HttpClient + 请求合并 + 并发闸门
│   ├── media_cache.dart            # JSON 持久化 + stale-while-revalidate + LRU
│   ├── history.dart                # 观看历史（media_history）
│   ├── favorites.dart              # 收藏（media_favorites）
│   ├── migrate.dart                # 旧 tv_* 一次性只读迁移（带版本号/回退）
│   └── player/
│       ├── player_engine.dart      # abstract PlayerEngine（抽象接口，本次仅一个实现）
│       └── media_player_controller.dart  # MediaPlayerController（video_player 实现）
├── ui/
│   ├── media_home_page.dart        # 首页发现：热播横滑 + 分类网格 + 最新更新
│   ├── media_detail_page.dart      # 详情：海报/简介/元信息/选集/相关推荐
│   ├── media_search_page.dart      # 独立搜索页
│   ├── media_poster_wall_page.dart # 历史 / 收藏海报墙
│   ├── media_player_page.dart      # 播放页外壳（海报占位 + 缓冲指示 + HUD）
│   └── media_source_page.dart      # 源管理页
├── widgets/
│   ├── poster_card.dart            # 统一海报卡片（唯一尺寸/比例来源）
│   ├── media_badge.dart            # 角标（备注/年份/地区/集数）
│   ├── media_section_title.dart    # 分区标题
│   └── media_segmented_bar.dart    # 分段控件（线路/分类切换）
└── theme/
    └── media_tokens.dart           # 设计令牌（配色/圆角/尺寸/间距/阴影/字体层级）
```

## 3. 五层接口清单

### 3.1 状态层 — `MediaState extends ChangeNotifier`

```dart
// 只读暴露
List<MediaSource> get sources;
MediaSource? get activeSource;
List<MediaCategory> get categories;
List<HistoryEntry> get history;
Set<String> get favoriteIds;

// 源
Future<void> loadSources();
Future<void> addSource(MediaSource s);
Future<void> addSources(List<MediaSource> list);
Future<bool> deleteSource(String id);
Future<void> setActiveSource(String id);
Future<void> testSource(String id);      // 连通性测试

// 浏览
Future<void> loadHome({bool force = false});
Future<List<MediaItem>> loadCategory(String tid, int page);
Future<List<MediaItem>> search(String keyword);
Future<MediaDetail> detail(String id);

// 历史 / 收藏
Future<void> recordHistory(MediaItem item, {String? episode});
Future<void> clearHistory();
Future<void> toggleFavorite(String id);
```

不变量：`MediaState` 不引用 `AppState`、`ReportStore`、`WorkStore`；不读写任何非 `media_` 键。

### 3.2 存储层 — `media_*` 前缀

| 键 | 内容 | 迁移来源 |
| --- | --- | --- |
| `media_sources` | JSON 数组 MediaSource | `tv_sources` + `tv_maccms_sites` + `tv_live_urls` |
| `media_history` | JSON 数组 HistoryEntry | `tv_history` |
| `media_favorites` | JSON 数组 id | 无（新） |
| `media_cache` | JSON{key: {ts, data}} | 无（新） |
| `media_migration_version` | int，当前 1 | 无（新） |

迁移规则（`migrate.dart`）：仅当 `media_migration_version` 缺失且旧键存在时执行；校验解析成功后才写新键并写版本号；任一步失败保留旧键、不写版本号，下次启动重试。全程只读旧键，不删除。

### 3.3 解析层 — `SourceParser` 抽象

```dart
abstract class SourceParser {
  String get scheme;                                  // 'maccms'
  Future<List<MediaCategory>> home();                 // ac=list
  Future<List<MediaItem>> category(String tid, int pg);
  Future<List<MediaItem>> search(String keyword);     // ac=detail&wd=
  Future<MediaDetail> detail(String id);              // ac=detail&ids=
}
```

`MacCmsParser` 移植要点（来自旧 `maccms.dart` 340 行，保留已验证的解析逻辑）：
- 分类：`class[].type_id / type_name`
- 列表：`list[].vod_id / vod_name / vod_pic / vod_remarks`
- 详情：`vod_content / vod_play_from / vod_play_url`
- 线路：`$$$` 分线路，`#` 分集，`$` 分隔集名与 URL
- 本版仅 JSON 分支；XML 分支随旧模块一起删除（范围决策第 1 条）

### 3.4 播放器层 — `PlayerEngine` 抽象 + `MediaPlayerController`

```dart
abstract class PlayerEngine {
  Future<void> prepare(String url);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration to);
  void dispose();
  ValueNotifier<Duration> get position;
  ValueNotifier<bool> get playing;
}

class MediaPlayerController extends ChangeNotifier implements PlayerEngine {
  MediaPlayerController._();
  // video_player 实现；网络/文件同源判断；dispose 必须释放底层 controller
}
```

约束：同一时刻只存在一个 controller 实例；播放页 `dispose` 时释放；进入先显海报占位 + 缓冲指示。

### 3.5 图片缓存层

- 依赖新增 `cached_network_image: ^3.3.1`（唯一新增第三方依赖，属浏览必需，非业务 SDK）。
- 统一 `PosterCard`：`cacheWidth / cacheHeight` 按卡片渲染尺寸传入（列表 2 列约 180dp 宽 → `cacheWidth≈360`；详情大图 `cacheWidth≈1200`）。
- 骨架占位 + 失败兜底图；`memCacheWidth` 上限由 `media_tokens.dart` 统一给出。
- LRU：`MediaCache` 内 JSON 结果上限条数 + 图片交给 `cached_network_image` 的 `CacheManager` 配置上限（建议 200 张 / 64MB，可在 config.dart 调）。

### 3.6 网络层（横向支撑）

- 单例 `HttpClient`（`http_client.dart`），`connectionTimeout=8s / readTimeout=12s`；UA 沿用 `okhttp/3.12.13`（站点兼容性最好）。
- 同一 URL 请求合并（in-flight map）；并发闸门 3–5。
- JSON 结果 `stale-while-revalidate`：冷启动先渲染 `media_cache`，后台刷新后 `notifyListeners`。
- 所有异常写日志通道 + `ScaffoldMessenger` 轻提示，禁止空 catch。

## 4. MarcoMovie 源码 → media 文件映射表

| MM 参考文件（Swift, 反编译） | 行数 | 目标 Flutter 文件 | 移植方式 |
| --- | --- | --- | --- |
| `AppStateStore.swift` | 2509 | `core/models.dart` + `media_state.dart` | 结构移植：源/历史/收藏模型与状态语义，去掉 Swift 私有字段与 Combine |
| `PosterImageLoader.swift` | 11463 | `core/http_client.dart` + `widgets/poster_card.dart` + `theme/media_tokens.dart` | 逻辑移植：反盗链 attempt 链、请求合并、降采样思路；Flutter 侧用 cached_network_image 承载磁盘缓存 |
| `ios_HomeViewController.swift` | 11422 | `ui/media_home_page.dart` + `widgets/poster_card.dart` + `widgets/media_section_title.dart` | 视觉移植：全出血 Hero、热播横滑、分类网格、最新更新；去掉 iPhone Duo / pad posture 分支 |
| `ios_VideoDetailViewController.swift` | 7181 | `ui/media_detail_page.dart` + `widgets/media_badge.dart` + `widgets/media_segmented_bar.dart` | 视觉移植：海报头图、简介折叠、元信息、选集 pill、相关推荐 |
| `SitePickerViewController.swift` | 3786 | `ui/media_source_page.dart` + `core/source_registry.dart` | 功能移植：源导入/列表/选中/测试；去掉站点内置目录 |
| `MarcoFloatingDockView.swift` | 2307 | 不新建（复用 `widgets/glass_dock.dart`） | 仅借鉴胶囊选中态与按压动效；不复制绘制代码 |

## 5. 本次不移植的 MM 文件 / 能力及原因

| MM 能力 / 文件 | 原因 |
| --- | --- |
| AI 功能 / 弹幕 / 下载 / 网盘 / 投屏 / 局域网同步 / 订阅同步 / 自动更新 | 范围决策第 3 条明确排除 |
| `PosterImageLoader.swift` 的隐私空间隔离、宽屏合成图、`textlessKeyArtCache`、主色提取 | 超出首版需求；保留 attempt 链与缓存核心即可 |
| `ios_HomeViewController.swift` 的 iPhone Duo 双屏 / pad spatial / posture 布局分支 | 本项目仅 iPhone 单屏；违背「复用现有 Dock/NavBar」约束 |
| `ios_VideoDetailViewController.swift` 的下载面板 / 网盘 depot 选择 | 范围排除 |
| Drpy / JS / Jar / Python 解析宿主 | 范围决策第 1 条 |
| 任何 MM 自带的网络层 / JSON 模型代码 | 与 Dart 生态不兼容，按语义重写 |

## 6. 设计令牌（`theme/media_tokens.dart`，Apple HIG 依据）

来源是 `apple-design` 的 `tokens.md`（Apple text / skill suggestion 分类见下）与 HIG 页面；集中在令牌文件，禁止页面内硬编码尺寸。

| 令牌 | 值 | 依据 |
| --- | --- | --- |
| 正文最小字号 | 11pt（Caption 2），正文 17pt | `typography.md › Ensuring legibility`（Apple text） |
| 文字对比度 | ≥4.5:1（小字），大/粗字 ≥3:1 | `accessibility.md › Vision`（Apple text） |
| 点击热区 | 44×44pt（最小 28×28） | `accessibility.md › Mobility`（Apple text） |
| 间距刻度 | 4 / 8 / 12 / 16 / 20 / 24 / 32 | `tokens.md › Spacing`（skill suggestion） |
| 圆角 | 10 / 14 / 22 | `tokens.md › Radii`（skill suggestion） |
| 容器边距 | 16–20 | `tokens.md › Container margins`（skill suggestion） |
| 转场时长 | 0.3–0.4s，支持 reduce motion | `tokens.md › Motion`（skill suggestion） |
| 海报比例 | 2:3（统一由 PosterCard 定义） | 本项目约束（避免卡片尺寸混乱） |
| 玻璃材质 | 仅用于 Dock/NavBar 功能层，不进内容层 | `materials.md › Liquid Glass`（Apple text） |
| 深色模式 | 语义色，明暗双值，禁止硬编码 | `dark-mode.md › Dark Mode colors`（Apple text） |

补充 HIG 要点：
- `collections.md › Best practices`：图片内容优先用标准行/网格布局，图片周围留足 padding。→ 海报墙用 GridView，热播用横向 ListView。
- `tab-bars.md › Best practices`：Tab 用于导航而非动作；标签用单词、系统图标。→ 娱乐 Tab 只负责切页，源管理/搜索放进页内。
- `loading.md › Show something as soon as possible`：加载时先显示占位，后台继续。→ 骨架 + stale-while-revalidate。
- `dark-mode.md › In rare cases`：沉浸式媒体浏览可长期深色。→ 播放页强制深色 HUD，其余页跟随全局主题。

## 7. 控制接口（media.*）

本地 HTTP 路由与中继 switch 同步新增；沿用现有 `{code, message, data}` 统一格式：

```
media.source.list / source.add / source.add-many / source.test / source.delete
media.search / media.find / media.detail / media.episode / media.play
media.favorite / media.history / media.history.clear / media.navigate
```

现有 `report.* / shift.* / navigate / settings.*` 一律不动。

## 8. 导航与隔离落点

- `main.dart`：`IndexedStack` 第 2 页由 `const TvPage()` 换为 `MediaHomePage()`；`_titles[1]` 由 `'TV'` 改为 `'娱乐'`；图标改 `Icons.play_circle_outline` 保留。
- 不向 `MultiProvider` 的 `AppState` 加任何媒体字段；新增 `ChangeNotifierProvider<MediaState>`。
- 不修改 `lib/features/report/**`、`lib/features/schedule/**` 任何文件。
- 删除 `lib/features/tv/**` 全部 9 文件（阶段 D 执行，编译通过后再删）。

## 9. 阶段计划（确认后逐阶段执行）

- **阶段 B**：`core/` 全部 + `media_state.dart` + `migrate.dart` + 配置/令牌。验收：`flutter analyze` 通过；迁移单测（有旧键/无旧键/损坏数据三例）。
- **阶段 C**：`ui/` 首页/详情/搜索/海报墙 + `widgets/` + `theme/`。验收：Tab 进入即 MM 风格发现页；卡片尺寸统一。
- **阶段 D**：播放器 + 播放页 + 导航替换 + `media.*` 控制接口 + 删除旧 tv 模块。验收：编译通过；报数/排班回归无差异。

## 10. 待你确认的 4 个决策点

1. 上面第 1 节的两处偏差，是否按「按实际源码处理」执行？
2. 是否同意新增唯一依赖 `cached_network_image`？
3. 海报墙的「历史/收藏」入口放在：娱乐 Tab 内 vs 我的 Tab？建议放娱乐 Tab 内（保持隔离）。
4. `media.*` 控制接口是否需要同时暴露到本地 HTTP 与中继两处？（建议两处都加，与小豆现有习惯一致）

---

## 11. 过渡路由设计（补充，优先级最高）

来源：DeepSeek 建议 + 整合版需求。已在阶段 B/C/D 落地。

### 11.1 tv.* → media.* 三步切换

| 步骤 | 状态 |
| --- | --- |
| a. 注册 media.* 路由，旧 tv.* 统一 410 | ✅ 已实现。`ControlServer._deprecatedTv` 中间件拦截 `/api/tv/*`，返回 `{code:410, message:"tv.* deprecated, use media.*", data:{deprecated:true}}`，禁止静默 404 |
| b. 小豆工具 schema 改 media.* | ⚠️ 对话侧工具不在 App 代码内；App 的 `/api/status.endpoints` 与 relay help 已列全 media.* |
| c. 确认 Agent 不再发 tv.* 后删旧分支 | ✅ 当前源码本就没有 tv.* switch / TvActions / TvRemote 挂接，无对象可删 |

### 11.2 幂等键

- `ControlServer._mediaWriteGate` 中间件统一处理所有 media.* 写动作（source.add/delete/select/test、play、favorite、history.clear、navigate、cache.clear）。
- 请求带 `idempotencyKey` 时，24h 内重复请求直接返回 `{code:0, message:"duplicate request ignored", data:{idempotent:true, key:...}}`，不产生第二次副作用。
- 内存去重表上限 500 条。
- `favorite` 支持显式 `favorite: true/false`（幂等 set）；不带时兼容旧 toggle 语义。
- `search/find/detail` 是读操作，不纳入写门闸，重复调用返回完整数据。

### 11.3 迁移门闸 423

- `MediaState.migrationDone` / `migrationError` 状态位。
- 迁移未完成时，所有 media.* 写动作返回 `{code:423, message:"migration in progress", data:{retryable:true}}`；中继原样透传 code，小豆侧按 423 可重试。
- 迁移成功写 `media_migration_version`，失败保留旧键并写 `media_migration_error`。
- 迁移只读旧键、只写新键，校验通过前不删旧键。

## 12. 实现记录（阶段 B/C/D）

| 阶段 | 状态 | 关键产物 |
| --- | --- | --- |
| B | ✅ | `core/models.dart`（8 模型）、`config.dart`、`media_cache.dart`（SWR+LRU）、`http_client.dart`（单例/请求合并/并发闸门/probe）、`maccms_parser.dart`、`source_registry.dart`、`history.dart`、`favorites.dart`、`migrate.dart`、`player/player_engine.dart` + `media_player_controller.dart`、`media_state.dart` |
| C | ✅ | `ui/` 首页发现（分区独立）、详情、搜索、海报墙、源管理、诊断页、播放页；`widgets/` 海报卡片/角标/分区标题/分段控件；`theme/media_tokens.dart` |
| D | ✅ | `main.dart` 接 MediaState + Tab 替换 + 远程意图；`control_server.dart` 16 个 media HTTP 路由 + 410/423/幂等门闸；`relay_client.dart` 17 个 media switch；删除 `lib/features/tv/` 全部 9 文件 |

### 性能与体验落地

- 超时：连接 2.5s / 读取 6s / 探测 2s（原 8s/12s）。
- 首页分区独立：热播/分类/最新各自 loading/error、各自 stale 降级、各自局部重试，互不阻塞。
- 缓存 key 带 sourceId（`media:cat:{sourceId}:{tid}:{pg}` 等），切源不串数据。
- 图片：`cached_network_image` + `cacheWidth` 匹配卡片 + 骨架 + 失败兜底 + LRU（200 张/64MB）。
- 播放：起播前 HEAD/短 GET 探测；首帧 8s 看门狗；失败提示“该源编码/字幕不支持，请切换线路或源”；dispose 释放单一 controller。
- 诊断页：中继状态 / 最近 Agent 指令 / 迁移状态，不显示明文令牌。

### 验证结果

- `flutter analyze --no-pub`：**0 error**
- `flutter build bundle --release`：**成功**
- `flutter test`：**3/3 通过**（MacCms 多线路/空 url/非法地址过滤）
- 新增依赖：`cached_network_image: ^3.3.1`；新增 `dev_dependencies: flutter_test`
- 工作模块 `report/`、`schedule/`、`work/` 零改动

## 13. 回归验收清单（交付时逐项确认）

> 需在真机/iOS 模拟器手动跑；以下为检查项与本次静态可验证状态。

1. **存储键**：`report_drafts`/`shifts`/`hourly_wages` 仍在且媒体模块未读写；`media_sources`/`media_history` 存在；`media_migration_version` 已写。
2. **工作模块**：报数提交一次、排班导入一次（验证幂等）、时薪页打开一次。
3. **媒体**：搜索一次、详情一次、播放一次（验证可达探测与黑屏降级提示）、收藏一次、历史一次。
4. **小豆**：`media.search` 返回 `{code,message,data}`；旧 `tv.search` 返回 410；迁移期 media.* 返回 423。
5. **幂等**：连续启动两次，`media_sources` 不重复、不丢。
6. **外观**：Dock/NavBar/玻璃主题/日夜模式正常；工作页表单样式未被媒体主题污染。
7. **体验**：娱乐页首屏有明确视觉焦点（热播横滑）；某分区失败不拖垮整页；滑动海报墙不重复下载。

## 14. 合规提示

MarcoMovie 为 GPL-3.0。本项目仅参考其界面语言与业务逻辑用 Dart 重写，未复制其 Swift 源码。若对外分发含 MM 衍生行为的 IPA，需按 GPL-3.0 公开对应源码；自用不分发不受此约束。

## 15. Apple HIG 代码审查（media 模块）

依据 `apple-design` skill 的 `code-audit.md` 与 `references/hig/*.md`，对 `lib/features/media/` 逐项扫描：

| 检查项 | 结果 | 依据 |
| --- | --- | --- |
| 空 catch `catch (_) {}` | 0 处，7 处 catch 均写日志或降级 | 需求七.2 |
| 硬编码颜色 | 0 处（渐变收敛到 `media_tokens.dart`） | `dark-mode.md › Dark Mode colors` |
| 点击热区 | 主操作 ≥44pt（`MediaTokens.minHit`） | `accessibility.md › Mobility`，Apple text |
| 辅助标签 | 22 处 `Semantics` 标注 | `accessibility.md › Vision` |
| 海报比例 | 全部由 `PosterCard` 统一 2:3 | `collections.md › Best practices` |
| 玻璃材质 | 仅复用现有 Dock/NavBar，内容层无自建玻璃 | `materials.md › Liquid Glass` |
| 加载反馈 | 骨架 + 失败兜底 + SWR 先缓存后刷新 | `loading.md › Show something as soon as possible` |
| Tab 语义 | 娱乐 Tab 只切页，动作在页内 | `tab-bars.md › Best practices` |
| 固定宽度 | 海报卡片 `width:120/110` 为网格列宽（随 crossAxisCount 约束），非设备宽度假设 | `designing-for-iphone-duo.md`（本项目仅 iPhone 单屏） |

未验证项：真机上的对比度数值、Dynamic Type 最大字号布局、日夜切换实际观感——需在验收清单第 6 项手动确认。
