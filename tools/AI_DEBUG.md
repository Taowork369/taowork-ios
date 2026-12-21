# Tao work AI 远程调试桥

让 AI 经「小豆」跨网中继直接验收真机：截图、读 UI 树、点击、执行任意小豆指令、
读日志/崩溃/挂起、看性能指标。App 侧零第三方依赖，iOS 15 / Swift 5.10 兼容。

## 1. 接线方式

线上中继只放行固定 action 白名单，因此所有调试能力统一走：

```
POST {relay}/v1/call?sharecode=...&token=...
{ "action": "diagnostics", "params": { "debug": "<子命令>", ... } }
```

- 鉴权必须放在 **query**（`sharecode` + `token`）；Bearer header 会被公网网关剥掉。
- 返回体限制 45KB，截图 base64 预算默认 42000 字符；超预算自动降质/缩放。
- token 从 `taowork_relay_v2/server.js` 读取，禁止写进代码库或文档。

## 2. Node 客户端

```bash
node tools/ai_debug.mjs help
node tools/ai_debug.mjs device                  # 设备在线状态
node tools/ai_debug.mjs wait-online --timeout 180
node tools/ai_debug.mjs ping                    # 白名单 action 心跳
node tools/ai_debug.mjs perf                    # 启动耗时/内存/条目数/指令数
node tools/ai_debug.mjs shot --scale .35 --out ai-debug/shots/home.jpg
node tools/ai_debug.mjs ui --max 120            # UI 树 + hook IDs
node tools/ai_debug.mjs tap --id home.tv        # hook 优先，其次 UIView / AX
node tools/ai_debug.mjs logs --tail 80          # 环形日志 + 主线程挂起 + 上次会话
node tools/ai_debug.mjs crash                   # 上次异常退出 / NSException 栈
node tools/ai_debug.mjs note --text "开始验收首页"
node tools/ai_debug.mjs exec --action status --params '{}'
node tools/ai_debug.mjs raw --action tv.refresh --params '{}'
```

截图落在 `ai-debug/shots/`。`exec` 可透传所有小豆 action（防递归：不允许再调
`diagnostics + debug`）。设备离线时指令在服务端排队，上线后自动下发。

## 3. 调试子命令

| 子命令 | 能力 | 关键参数 |
| --- | --- | --- |
| `screenshot` | 真机截图（JPEG base64） | `scale` `quality` `budget` `crop=x,y,w,h` |
| `ui` | UIKit + Accessibility 元素树、路由摘要、hook 列表 | `max` |
| `tap` | 点击控件：hook → UIControl → AX | `id` `label` `exact` `index` |
| `exec` | 执行任意小豆指令 | `action` `params` |
| `logs` | 环形日志 + 挂起记录 + 上次会话判定 | `tail` `since` |
| `perf` | 内存、启动耗时、条目/源/班次数量、中继状态 | — |
| `crash` | 上次异常退出分类、NSException 栈 | `clear` |
| `note` | 写入一条带时间戳的注释日志 | `text` |

## 4. UI hook ID（tap 直接可用）

```
tab.0 tab.1 tab.2
home.report home.comingSoon home.tv home.music
profile.theme
live.playFirst live.clearSearch
wallpaper.all wallpaper.next
```

hook 注册在对应页面的 `onAppear`，由 `DebugRegistry` 主线程串行分发；
`tab.*` 在 `ContentView.onAppear` 注册一次。没有 hook 时 `tap` 回退到
`accessibilityIdentifier` / accessibilityLabel 匹配。

## 5. 稳定性设计

- `DebugLog` 环形缓冲 400 条，NSLock 保护；不记录 params/data 内容，避免泄露报数数据。
- `HangWatch` 每 0.5s ping 主线程，1.5s 未响应记一次阻塞与当时路由，最多留 20 条。
- `SessionTracker` 用 2s 心跳写 UserDefaults；下次启动若仍标 active 则判定异常退出，
  区分前台崩溃与后台被杀，并保存 NSException 栈（截断 6000 字符）。
- 截图在渲染cale 0.1–1.0 / 质量 0.2–0.9 区间内自动收敛到预算，最多 4 轮。
- 所有子命令切到主线程执行，避免与小豆 reload 写 `@Published` 竞态。

## 6. 真机验收顺序

1. 安装新 IPA，打开 App 保持前台亮屏，`wait-online`。
2. `perf` 记录 launchMs / memFootprintMB；`logs` 看有无 hang。
3. `shot` 首页，`ui` 取 hook；依次 `tap home.tv`、`tab.0/1/2` 截图核对。
4. `exec --action source/add` 导入多源，观察 `logs` 中 cmd 耗时与 hang 数。
5. `tap home.report`、`live.playFirst`、`wallpaper.next` 覆盖各板块。
6. 播放横屏片源后退出，`perf` + 截图确认比例恢复、能返回详情页。
7. `crash` 核对无 foreground-crash；有问题用 `logs --tail 200` 定位。
