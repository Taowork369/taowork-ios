# 学习 WCDuoGlass：它做了什么，以及我们把什么加进了 Tao work

> 来源：`https://github.com/PIE-xu/WCDuoGlass`（GPL-3.0）
> 日期：2026-12-15

## 一、它到底实现了什么

**一句话**：在普通直板 iPhone 上，通过改写微信自己留在本地的 AB 实验缓存，
让微信 8.0.81 显示原本只给 iPhone Duo 的液态玻璃界面。不注入 dylib、不重签微信、不越狱，
但依赖 iOS 沙盒漏洞。

### 1. 判定链（逆向微信 8.0.81 得到）

```objc
+[WCUIConfig isLiquidGlassRedesignEnabled]
  = [DeviceInfo isiPhoneDuo] || [[WCLiquidGlassRedesignState sharedState] enabled]
```
`enabled` 在冷启动进主界面时由 `-[CAppViewControllerManager openMainFrameFirstStep:]`
调用 `+[WCUIConfig updateLiquidGlassRedesignForAccountLogin:]` 读取，来自实验 key
`clicfg_ios26_redesign_enabled`：
`getExpt:withBoolDef:` → `getStringExpt:` → `getAppExpt:` → `MMExptItem.exptArgs`。

该 key 在未灰度账号的本地缓存里**根本不存在**，所以必须能「插入新条目」，而不只是改已有值。

### 2. 数据落点

```
<微信 Data 容器>/Library/WechatPrivate/<MD5(用户名)>/mmexpt/
  exptappkey.cache    key -> exptId           （两个 map 都要写）
  exptappitem.cache   exptId -> MMExptItem
```
`WechatPrivate` 来自 `+[CUtility GetLibraryCachePath]`，名字带 Cache 但实际在
`NSLibraryDirectory` 下，**不在** `Library/Caches`。

### 3. PBCoder 容器格式（项目自己写编码器）

字典容器不是普通 protobuf message：
```
[varint 容器长度头]                    ← 必须存在，解码时值被忽略
  [varint klen][key][varint vsize][value]   ← 重复到文件尾
```
`MMExptItem` 本身是标准 protobuf（13 字段，field 6 = `exptArgs`），
`startTimeSec = 0 / endTimeSec = 0` 满足 `isReady` 且永不过期。

### 4. 配套能力

| 模块 | 作用 |
| --- | --- |
| `worse_query.{h,m}` | 沙盒扩展 token，GPL-3.0 原样引用 |
| `WCSandbox` | 容器探测、inode 反查、mmexpt 目录两阶段定位 |
| `PBWire` | protobuf 线格式解析与重编码 |
| `ExptStore` | 扫描、改写、备份、还原、校验 |
| `ExptInsert` | 插入/幂等写入/还原/hexdump 诊断/写入验证 |
| `AppModel` + `ContentView` | SwiftUI 开关页、诊断页 |

**两阶段定位**：Phase 0 直接 `stat` 5 条候选路径（毫秒级命中即返回，不进全树扫描）；
未命中才走 DFS 兜底（优先级排序、重型媒体目录延后、预算 2,000,000 条目 / 40 秒）。
还修过「扫描没跑完却谎报 mmexpt 不存在」的假阴性问题。

**安全设计**（本项目最值得学的部分）：
1. 结构校验闸门：写入前必须能完整解析原文件（带头/无头两种形态都试且恰好用完字节），否则拒绝；
2. 自动备份：改写前存到 `Documents/Backups/<时间戳>/`，最多 10 份；
3. 写后回读校验：不一致自动从备份还原；
4. 诊断全只读：hexdump、验证、扫描都不写数据；
5. 开关幂等：反复开关不堆积重复条目；关闭时还原到第一次修改前的状态（原始状态记在 UserDefaults）。

## 二、为什么不能把它整体「加入我们的软件」

| 原因 | 说明 |
| --- | --- |
| 业务无关 | 它是给**微信**开液态玻璃，我们的软件是报数 / 排班·工时工具，加进来没有任何用户价值 |
| 依赖沙盒逃逸 | 靠 `worse_query` / `container_query` 绕过系统安全机制，Apple 已在 iOS 27.3 beta 2 修补 |
| 改写第三方私有数据 | 写微信 `mmexpt` 缓存，README 自己声明有设备异常、微信数据损坏、账号风控风险 |
| 许可传染 | `worse_query` 是 GPL-3.0，原样引用会让整个工程按 GPL-3.0 授权 |
| 与自签形态冲突 | 它要求保留 **App Groups** 能力；我们的可自签 IPA 无描述文件，刚刚移除了 App Group entitlements |
| 我们要的玻璃已有 | 上一轮已用 `UIGlassEffect` + `UIVisualEffectView` 在 App 内原生实现了同款系统玻璃（见 `docs/glass-navigation-bar.md`），不需要靠改微信实验开关 |

**结论**：不搬沙盒扩展、不改微信私有数据、不引入 GPL 代码；只学它的**数据层安全设计**，
用于我们自己的本地存储与「保存无反馈」这类问题。

## 三、已落地到 Tao work 的部分

新增 `lib/core/safe_store.dart`（`SafeStore`），逐条对应上面的安全设计：

| WCDuoGlass 概念 | 我们的实现 |
| --- | --- |
| 结构校验闸门 | `_validate()`：原值必须能完整解析为 Map/List 或为空，否则拒绝写入 |
| 自动备份 | `_backup()`：写前留原始字节，索引 `tw_backups_index`，最多 10 份 |
| 写后回读校验 | `_write()`：写后逐字节比对，不一致自动 `_restoreFrom()` 还原 |
| 诊断全只读 | `diagnose()` / `diagnostics()`：只读返回存在性、字节数、可解析性、条目数、备份数、结论 |
| 诚实日志 | `_events` 只追加记录每步结果，失败如实写原因，不谎报成功 |
| 幂等开关 | `original == encoded` 直接返回，不重复备份/写盘 |
| 还原原始状态 | `restore(key)` 从最近备份还原并回读校验 |
| 两阶段定位思想 | 诊断先直接读 4 个已知业务键，再列备份索引，不做无谓全树扫描 |

接入点：
- `AppState.setHourlyWage` / `removeHourlyWage` 改用 `SafeStore.writeJson`；
  写入失败时把内存状态回退到磁盘真实值，避免界面显示与磁盘不一致。
- `ControlServer._fillReport` / `_addShift` 改用 `SafeStore.writeJsonList`，
  响应里返回 `verified` / `restored` 与真实结果文案（解决「保存无反馈」）。
- 新增只读接口 `GET /api/diagnostics`，以及受限白名单接口 `POST /api/storage/restore`。

## 四、边界

- 本落地只作用于**本 App 自己的 SharedPreferences 数据**，不读取、不改写任何其他 App 的文件。
- 不包含沙盒扩展、protobuf/PBCoder、微信实验缓存逻辑，未引入任何 GPL 代码。
- 玻璃 UI 由 `UIGlassEffect` 原生提供，与此项目的数据层开关无关。
