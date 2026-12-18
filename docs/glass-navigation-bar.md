# GestaltX 学习结论 + 原生透明玻璃导航栏实现方案

> 目标项目：`https://github.com/huami1314/GestaltX`
> 落地工程：`taowork_flutter/`（Flutter + 原生 UIKit 混合，可自签 IPA）
> 日期：2026-12-15

---

## 一、GestaltX 是什么

一个 **iOS / iPadOS 27.x 的 MobileGestalt 编辑器**（SwiftUI，GPLv3，作者 huamidev）。
核心原理是借助 [worse_query](https://github.com/forcequitOS/worse_query) 在 iOS 27 上取得 SystemGroup 访问权限，
读写系统 `MobileGestalt` 缓存的 `CacheExtra` 字段，从而开关一批系统能力标记。

### 1.1 完整功能清单（按 README / Capabilities.swift / ContentView.swift 归类）

| 分类 | 功能 |
| --- | --- |
| Display | 灵动岛能力与布局、全天候显示 AOD、AOD Vibrancy、高亮度 AOD、AOD flipbook、HDR 照片显示、壁纸视差、**Liquid Glass 低性能渲染标记**、实验性 PWM / DisplayPort 标记 |
| Device | 机型名称、开机/关机音、充电上限、轻点唤醒、Camera Control、Action Button、碰撞检测 SOS、Audio Mix、FaceTime 空间音频 |
| iPad | Apple Pencil 设置、Stage Manager 能力、iPad 应用兼容性 |
| Intelligence | 独立区域码选项、Apple Intelligence 能力标记、端侧 Siri、Audio Intelligence、Personal Translator、照片 Clean Up、手写合成、常驻 Hey Siri、销售区域选项（用于国行设备尝试激活） |
| Advanced | Apple 内部特性标记、系统级 InternalBuild（需显式确认）、内部设置包、Security Research Device 标记 |
| Field editor (MG Control) | 读取/搜索/新增/编辑/删除 `CacheExtra` 字段；本地 plist 导入导出；String/Integer/Real/Boolean/Data/Date/Array/Dictionary 八种类型 |
| Changes | 自动与手动重读、修改前后 staged 审阅、写入后回读校验、按 preset 逐项还原 |
| Backups | 编辑设备前自动初始备份、每次写入前备份、原始值记录、打开/导出/恢复/删除；`Restore Hardware Identity` 修复硬件伪装导致的 Face ID / 听写损坏 |
| Logs & respring | 真实 exploit 阶段日志、手动 NeoSpring respring |
| 分享扩展 | ShareExtension 接收 plist / 壁纸 / 启动图 / 铃声，经 App Group 交给主 App；设备绑定校验与二次确认 |
| Customization | 系统设置、壁纸、启动画面应用清单、App 音频库、拨号主题 DialerThemer、通知音捕获、铃声编解码 |
| 设备连接 | 配对与设备连接、设备控制台、回环路由、后台任务 |
| 工程化 | 11 种语言本地化（含 RTL 波斯语）、欢迎页、Star 提示、版本兼容检查、变更日志、第三方声明、GPLv3 |

### 1.2 UI 结构（ContentView.swift 实测）

```swift
TabView(selection: $selectedTab) {
    NavigationStack { tools }        .tabItem { Label("Tools", ...) }      .tag(0)
    NavigationStack { FieldsView() }  .tabItem { Label("MG Control", ...) } .tag(1)
    NavigationStack { BackupsView() } .tabItem { Label("Backups", ...) }    .tag(2)
    NavigationStack { AboutView() }   .tabItem { Label("About", ...) }      .tag(3)
}
```

- 每个 tab 独立 `NavigationStack`；页面为 `List` / `Form` + `Section` + `NavigationLink`。
- 标题：`.navigationTitle("GestaltX")`，子页 `.navigationBarTitleDisplayMode(.inline)`。
- 工具按钮：`.toolbar { ToolbarItem(placement: .topBarTrailing) { if model.isBusy { ProgressView() } } }`，
  以及 `.cancellationAction` / `.confirmationAction` 的 Cancel / Stage / Done。
- sheet：`ChangeReviewView`、`WelcomeView`、`StarPromptView`、`ShareSheet` 等。

### 1.3 关键结论：玻璃不是它写的

对全仓库做代码搜索确认：

- **没有** `.glassEffect()`、`GlassEffectContainer`、`glassEffectID`、`UIGlassEffect`、
  `UIVisualEffectView`、`UINavigationBarAppearance`、`scrollEdgeAppearance`、
  `backdrop-filter` 或任何自定义 blur / material 代码。
- 全文出现 "Glass" 的地方只有两类：README/本地化文案，以及 `Capabilities.swift` 里的
  `Liquid Glass Low-Power Rendering` 预设（对应 MobileGestalt key `SAGvsp6O6kAQ4fEfDJpC4Q`）——
  那是一个**系统能力开关**，不是 UI 代码。

**所以"GestaltX 的原生透明玻璃导航栏"= iOS 26/27 系统给 SwiftUI `NavigationStack` / `UINavigationBar`
自动施加的 Liquid Glass 材质。** 它之所以"原生"，是因为：

1. 用 Xcode 26+ / iOS 26 SDK 编译并链接；
2. 不设置自定义 `UINavigationBarAppearance`、不改 `isTranslucent`、不铺背景色，
   系统就会用新的 glass appearance 渲染导航栏与标签栏；
3. 内容滚动穿过导航栏时，系统自动完成 scrollEdge → 标准 glass 的材质/分隔线过渡；
4. `.toolbar` 按钮自动成为玻璃胶囊（`.buttonStyle(.glass)` 系的系统默认）；
5. 系统自动遵循 `Reduce Transparency` / `Increase Contrast` 无障碍设置。

### 1.4 与本项目相关的可借鉴项 / 不相关项

| 可借鉴（已落地或本次落地） | 不相关（明确不做） |
| --- | --- |
| 系统原生玻璃优先，不自己糊模糊图层 | MobileGestalt 读写 / 系统能力开关（需 iOS 27 漏洞，改动系统文件有变砖风险，且与报数工时业务无关） |
| `TabView` + 每 tab 独立导航栈的层级 | 硬件身份恢复、respring、设备配对、分享扩展 |
| `.toolbar` 右侧忙碌指示（ProgressView） | 拨号主题、壁纸/启动图/铃声定制 |
| staged 变更审阅、写入后回读校验、自动备份 | 11 语言本地化（本项目仅中文） |
| 欢迎页、版本兼容检查、Reduce Transparency 降级 | 内部构建标记、SRD 等危险开关 |

---

## 二、为什么 Flutter 不能"直接用系统导航栏"

`Scaffold.appBar` 是 Flutter 引擎用 Skia/Impeller 自绘的 widget，不是 `UINavigationBar`，
iOS 不会给它任何 Liquid Glass。目前工程里底部 dock 已经走通了一条正确路线：
**原生 `UIGlassEffect` + `UIVisualEffectView` 通过 `UiKitView` / PlatformView 嵌进 Flutter 树**
（`ios/Runner/GlassDock.swift` ↔ `lib/widgets/glass_dock.dart`）。

导航栏沿用同一条路线，是 Flutter 工程里能达到"与 GestaltX 同款原生玻璃"的唯一忠实做法。
另一种做法是把整个 FlutterViewController 塞进 `UINavigationController`，但会与现有
`Scaffold` / `IndexedStack` / 悬浮 dock 冲突，且无法自定义大标题与滚动进度，故不采用。

---

## 三、实现方案

### 3.1 组件与文件

| 文件 | 职责 |
| --- | --- |
| `ios/Runner/GlassNavigationBar.swift`（新增） | `GlassNavigationBarFactory` + `GlassNavigationBarPlatformView`：原生玻璃栏 |
| `ios/Runner/NativeBridge.swift`（改） | 注册新 PlatformViewFactory，转发 `navAction` 事件 |
| `lib/widgets/glass_nav_bar.dart`（新增） | `GlassNavigationBar` widget：iOS 走 `UiKitView`，其他平台 BackdropFilter 降级 |
| `lib/core/native_service.dart`（改） | 新增 `setNavTitle` / `setNavScrollProgress` / `setNavTheme` / `setNavBusy` 与 `navActions` 流 |
| `lib/main.dart`（改） | 移除 `AppBar`，改为 `GlassNavigationBar`；`NotificationListener` 上报滚动进度 |

### 3.2 玻璃分层（对齐系统 Liquid Glass 的四层）

```
┌─ 顶部高光 hairline: rgba(255,255,255,.55)  0.5pt ─┐
│  UIVisualEffectView(UIGlassEffect(style:.regular)) │  ← 系统材质，负责折射/高光/自适应
│  isInteractive = true（按压形变与高光响应）        │
│  tint overlay（极淡，随深浅色）                    │
│  ├─ largeTitle UILabel (34pt / semibold / -0.4 字距)│
│  ├─ inlineTitle UILabel (17pt / semibold, 滚动淡入) │
│  └─ trailing 玻璃胶囊按钮（ToolbarItem 等价物）     │
└─ 底部发丝线 rgba(120,120,128,.20)，随滚动淡入 ────┘
```

- iOS 26+：`UIGlassEffect(style: .regular)`，`isInteractive = true`；
  按钮用独立 `UIVisualEffectView(UIGlassEffect)` 做胶囊，等价于 SwiftUI `.toolbar` 的玻璃按钮。
- iOS 14–25 降级：`UIBlurEffect(style: .systemUltraThinMaterial)` + 极淡 tint + inset 上下高光，
  近似 `backdrop-filter: blur(18px) saturate(175%)` 的观感（与小程序端统一）。
- `UIAccessibility.isReduceTransparencyEnabled` → 纯实色 `systemBackground` + 发丝线，
  不使用任何模糊；`isDark` 由 Flutter 主题同步。

### 3.3 滚动行为（复刻系统 scrollEdge → 标准）

Flutter 侧用 `NotificationListener<ScrollNotification>` 取 `metrics.pixels`，
归一化成 `progress ∈ [0,1]`（0～72pt 逻辑像素区间），通过 MethodChannel 下发：

| progress | largeTitle | inlineTitle | 底部发丝线 | 玻璃 tint |
| --- | --- | --- | --- | --- |
| 0（顶部） | 显示，字号 34 | 隐藏 | 透明 | 极淡（透出内容色） |
| 0→1 | 上移+缩小淡出 | 淡入 | 渐显 | 逐渐加深到系统标准 |
| 1（已滚动） | 隐藏 | 显示 | 可见 | 标准玻璃 |

动画统一 `UIView.animate` spring（damping 0.86，initialVelocity 0.3，0.32s），
与 dock 选中态的 `cubic-bezier(.34,1.56,.64,1)` 回弹手感保持同一动效语言；
只动画 transform / alpha，不逐帧重建 effect，避免掉帧。

### 3.4 通信协议

PlatformView `com.taowork/glass_nav_bar`，创建参数：
`{title, isDark, busy}`。

Flutter → 原生（`com.taowork/glass_nav_bar` MethodChannel）：
- `setTitle(String)`：切 tab 时更新标题（带 0.24s crossfade）
- `setScrollProgress(Double)`：滚动进度
- `setTheme(Bool isDark)`：深浅色
- `setBusy(Bool)`：toolbar 忙碌指示（对应 GestaltX 的 `ProgressView()`）

原生 → Flutter：`NativeBridge` 的 `com.taowork/native` 通道，`navAction` 携带
`"theme"` / `"capture"` 等字符串，Flutter 侧 `NativeService.navActions` 广播流消费。

### 3.5 布局与安全区

- 玻璃栏自身高度 = `safeAreaTop + 44pt（inline 区）+ largeTitle 区（约 52pt × (1-progress)）`；
  为避免 PlatformView 尺寸频繁变化导致 Flutter 重排，**容器高度固定**，内部用 transform 做折叠。
- Flutter 侧把 `GlassNavigationBar` 放在 `Stack` 顶层，`body` 顶部留 `topInset` padding，
  内容从玻璃栏下方开始并能滚到栏下，保证玻璃"透出内容"的前提成立（关键：玻璃必须覆盖在内容之上）。
- 底部悬浮 dock 保持不变，形成"顶部原生玻璃导航栏 + 底部原生玻璃 dock"的完整系统玻璃框架。

### 3.6 边界与风险

1. `UIGlassEffect` 仅在 iOS 26 SDK（Xcode 26）可用，故 CI 固定 `macos-26-intel` + Flutter 3.35；
   低版本走 `UIBlurEffect` 分支，用 `#available(iOS 26.0, *)` 保护，不会在 iOS 14 上崩溃。
2. PlatformView 是原生 UIView 嵌入 Flutter 合成层，其上不能叠 Flutter 的 `BackdropFilter`
   （模糊采样不到原生视图），所以主题切换按钮必须画在原生侧，再回传事件。
3. 玻璃后面必须有内容才有意义；空白实色背景下观感等同普通磨砂，属于正常现象。
4. 免费自签无 App Group 描述文件，本次改动不涉及小组件数据链路，不引入新 entitlements。

---

## 四、验收清单

- [ ] iOS 26+ 设备：顶部导航栏为系统 `UIGlassEffect` 材质，滚动时大标题折叠、发丝线渐显
- [ ] 右侧按钮为玻璃胶囊，点击有原生按压高光与回弹
- [ ] 切 tab 标题 crossfade；深浅色切换实时同步
- [ ] iOS 14–25 降级为 ultraThinMaterial，无崩溃
- [ ] Reduce Transparency 开启时为实色
- [ ] 报数 / 排班·工时 / 我的 三页功能与小程序一致，无回归
- [ ] 构建脚本与 CI 复制新 Swift 文件，产出可自签 IPA
