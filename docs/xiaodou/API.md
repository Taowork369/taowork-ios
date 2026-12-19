# Tao work 小豆控制接口（跨网络固定中继版）

App 启动后会**主动向外**连接一个固定公网 HTTPS 中继，小豆/脚本只需要访问这个固定地址，
**不需要手机与电脑/云主机在同一 Wi-Fi，也不需要任何内网穿透**。手机连 5G、换任意 Wi-Fi、
在运营商 NAT 后面都能连通（App 需在前台；退到后台会被 iOS 挂起，回前台自动重连）。

## 固定连接参数（直接照抄给脚本即可）

| 项 | 值 |
|---|---|
| 中继地址 | `https://taowork-control-relay.app.workbuddy.host` |
| 分享码 | `TQNQIFRW6R` |
| 令牌 | `<你的令牌>`（不入库；向应用开发者索取，或运行时 `export TAOWORK_TOKEN=...`） |

> 发布网关会校验 `sharecode` 并剥离 `Authorization` 请求头，所以**令牌放在 query 里**：
> `?sharecode=<分享码>&token=<令牌>`。脚本 `xiaodou_client.py` 已封装好，无需手动拼。
>
> 下面的 curl 示例用 shell 变量代替敏感值，运行前先设置：
> ```bash
> export RELAY=https://taowork-control-relay.app.workbuddy.host
> export SHARE=TQNQIFRW6R
> export TAOWORK_TOKEN=<你的令牌>; TOKEN=$TAOWORK_TOKEN
> ```

## 架构

```
小豆 / 脚本 ──POST /v1/call?wait=15──▶ 固定公网中继 ◀──GET /v1/app/poll(长轮询，App 主动外连)── 手机 App
                                              │
                                              └── 执行：本机 ControlServer（0.0.0.0:18888 仅本地回环转发）
```

- App 侧：前台每 15 秒长轮询一次 `/v1/app/poll`，拿到指令后在本机执行，再 `POST /v1/app/result` 回传结果。断网/切 Wi-Fi/切 5G 后自动重连。
- 小豆侧：最简只需 `POST /v1/call?wait=15`，一个请求同时下发指令并等待 App 的结果（正常 1 秒内返回）。
- 若 `state=pending` 表示 App 不在前台或未联网，指令最多保留 2 分钟，稍后用 `/v1/result?id=...` 取回。

## 统一返回格式

```json
{ "ok": true, "id": "c_xxx", "action": "status", "state": "done", "code": 0, "message": "ok", "data": {} }
```

- `ok=true` 且 `code=0` 成功；`code=1` 参数/业务错误。
- `state`: `done` 已完成；`pending` 仍在排队（App 未在线，稍后查）。
- 错误：HTTP 401 令牌不对；HTTP 400 `不支持的 action`/`params 必须是对象`；HTTP 404 未知指令。

## 小豆侧接口

### GET /health（无需令牌）
```bash
curl "https://taowork-control-relay.app.workbuddy.host/health?sharecode=TQNQIFRW6R"
```
返回 `{ok, service, version, time, appOnline}`。

### GET /v1/device
查看 App 是否在线：`{ok, online, lastSeenAgoMs, lastResultAgoMs, pendingCommands, ...}`。
```bash
curl "$RELAY/v1/device?sharecode=$SHARE&token=$TOKEN"
```

### POST /v1/call?wait=15  （推荐：一步下发并等结果）
```bash
curl -X POST "$RELAY/v1/call?sharecode=$SHARE&token=$TOKEN&wait=15" \
  -H "Content-Type: application/json" \
  -d '{"action":"status","params":{}}'
```

### POST /v1/command 与 GET /v1/result（两步版）
- `POST /v1/command` body `{"action":"shift.add","params":{...}}` → 返回 `{ok, id, state:"pending"}`。
- `GET /v1/result?id=<id>&wait=15` → 查询/等待结果。

### 可用 action 与 params

| action | 说明 | params 示例 |
|---|---|---|
| `ping` | 测试 App 是否响应（不读写数据） | `{}` |
| `status` | 读取运行状态 | `{}` |
| `report.schema` | **读取报数字段清单**（key、标签、分组、别名、自定义类目） | `{}` |
| `report.draft` | 读取报数草稿列表 | `{}` |
| `report.history` | 读取历史报数列表 | `{}` |
| `report.fill` | 按字段 key 填入报数：写入草稿并实时同步到报数页（未知键会报错不写入） | `{"values":{"sales":"10320.5","adt":"233","foodStore":"20"}}` |
| `shift.list` | 读取班次列表 | `{}` |
| `shift.add` | 新增班次（带校验/冲突检测；**默认重复即覆盖**，不会新增重复记录） | `{"name":"张志超","date":"2026-12-15","start":"09:00","end":"18:00","hours":9,"role":"SM","staffId":"E012","onConflict":"replace"}` |
| `shift.upsert` | **幂等写入**：按 id 或「姓名+日期+起止」找到旧班次就覆盖，否则新增。批量导入优先用 | `{"name":"张志超","date":"2026-12-07","start":"09:00","end":"18:00","hours":9,"role":"SM","staffId":"E012"}` |
| `shift.import` | **批量幂等导入**，整批返回每条是 updated / added | `{"shifts":[{"name":"张志超","date":"2026-12-07","start":"09:00","end":"18:00","hours":9,"staffId":"E012"}, ...]}` |
| `shift.update` | 按 id 修改班次（未传字段保持原值） | `{"id":"shift_xxx","name":"张志超","end":"20:00","hours":10,"staffId":"E012"}` |
| `shift.delete` | 按 id 删除班次 | `{"id":"shift_xxx"}` |
| `shift.conflicts` | 检查全部班次的冲突/重复（只读） | `{}` |
| `shift.summary` | 周期汇总：出勤人数、岗位分布、总工时 | `{"start":"2026-12-16","end":"2027-01-15"}` |
| `shift.export` | 导出排班文本 / CSV | `{"format":"csv","start":"2026-12-16","end":"2027-01-15"}` |
| `shift.template.save` | 保存班次模板（早/中/晚班） | `{"name":"早班","start":"09:00","end":"18:00"}` |
| `shift.template.apply` | 套用模板到指定日期+姓名 | `{"id":"tpl_xxx","name":"张志超","date":"2026-12-15"}` |
| `shift.template.list` | 读取模板列表 | `{}` |
| `shift.template.delete` | 删除模板 | `{"id":"tpl_xxx"}` |
| `shift.swap.add` | 记录换班 | `{"fromName":"张三","toName":"李四","date":"2026-12-15","reason":"调休"}` |
| `shift.swap.update` | 更新换班状态/原因 | `{"id":"swap_xxx","status":"confirmed"}` |
| `shift.swap.list` | 读取换班记录 | `{}` |
| `shift.swap.delete` | 删除换班记录 | `{"id":"swap_xxx"}` |
| `navigate` | 切换底部标签（App 前台立即生效） | `{"tab":"0"}`（0 报数 / 1 排班·工时 / 2 我的 / 3 娱乐；也接受 report/shift/profile/tv） |
| `tv.sources` | 读取娱乐页订阅源、点播站点、直播频道数（只读） | `{}` |
| `tv.source.test` | **先检测不写入**：实际请求源地址，返回可用站点/失效原因 | `{"source":"https://.../jsm.json"}` |
| `tv.source.add` | 检测通过后加入；多条用 sources 数组，失效源会被拒绝并逐条说明 | `{"source":"https://.../jsm.json"}` 或 `{"sources":["url1","url2"]}` |
| `tv.source.add-many` | 多行地址 / 文本文件一键批量导入（逐条检测，失效不入库） | `{"sources":["url1","url2"]}` 或 `{"text":"url1\nurl2"}` |
| `tv.source.delete` | 删除订阅源及其贡献的站点 | `{"id":"src_xxx"}` |
| `tv.source.delete-many` | 批量删除选中订阅源 | `{"ids":["src_1","src_2"]}` |
| `tv.source.clear` | 清空全部订阅源、站点、直播频道 | `{}` |
| `tv.source.delete-invalid` | 只清理检测失效的源 | `{}` |
| `tv.source.retest` | 重新检测单条源并按结果重建站点 | `{"id":"src_xxx"}` |
| `tv.search` | 影片搜索，支持精准/模糊（含本地历史与收藏） | `{"keyword":"三体","mode":"exact","siteKey":"","limit":60}` |
| `tv.search.exact` | 精准搜索别名（自动 mode=exact） | `{"keyword":"三体"}` |
| `tv.search.fuzzy` | 模糊搜索别名（自动 mode=fuzzy） | `{"keyword":"三体"}` |
| `tv.find` | **寻找片源**：跨站点找详情、线路、集数，并标记当前 iPhone 是否支持 | `{"name":"三体","id":"","siteKey":"","limit":8}` |
| `tv.episode` | **精准定位某影片第几集**；`play:true` 时直接调用系统播放器播放 | `{"name":"三体","episode":"第3集","play":true}` |
| `tv.detail` | 打开影片详情页（与手动点封面一致） | `{"name":"三体","siteKey":"xxx","id":"123"}` |
| `tv.favorite` | 收藏 / 取消收藏；不传 favorite 则切换 | `{"name":"三体","favorite":true}` |
| `tv.history` | 读取继续观看；`?clear=1` 清空 | `{}` |
| `tv.history.clear` | 清空继续观看 | `{}` |
| `tv.favorites` | 读取收藏列表 | `{}` |
| `tv.live.search` | 按频道名 / 分组搜索直播频道 | `{"keyword":"央视"}` |
| `tv.ui` | 驱动界面：切站点、筛选、横屏、播放器全部手动控制 | `{"action":"site","key":"xxx"}` / `{"action":"filter","category":"电影","year":"2025"}` / `{"action":"orientation","landscape":true}` / `{"action":"speed","speed":1.5}` / `{"action":"seek","seconds":30}` / `{"action":"playback","command":"pause"}` / `{"action":"lock","locked":true}` / `{"action":"nextLine"}` / `{"action":"systemPlayer"}` |
| `tv.play` | 播放直播地址，或按站点+影片 ID 播放指定集（默认首集） | `{"url":"https://.../channel.m3u8"}` 或 `{"siteKey":"xxx","id":"123","episode":"第3集"}` |
| `tv.navigate` | 切换娱乐页板块 | `{"section":"vod"}` / `{"section":"live"}` |
| `tv.refresh` | 刷新全部直播频道 | `{}` |
| `cache.clear` | 清除缓存（图片、站点响应、源检测），不删用户数据 | `{}` |
| `data.clear` | 一键清空全部软件数据（保留小豆控制令牌，清空后仍可远程控制） | `{}` |
| `settings.update` | 修改设置（含主题/表情/头像/时薪/动作） | `{"nickname":"某某店","theme":"dark","emojiOn":true,"avatar":"😀"}` |
| `theme.set` | 日夜切换 | `{"mode":"light"/"dark"/"toggle"}` |
| `emoji.set` | 随机表情开关 | `{"on":true}` |
| `avatar.set` | 更换头像（emoji 预设；`default` 重置） | `{"emoji":"😀"}` |
| `report.copy` | 一键复制报数文案 | `{}` |
| `report.clear` | 清空当前报数数据 | `{}` |
| `report.stamp` | 显示星巴克印章 | `{}` |
| `report.quickcopy` | 复制一句话快速摘要（门店+日期+关键指标） | `{}` |
| `openwecom` | 复制文案并跳转企业微信 | `{}` |
| `diagnostics` | 只读诊断（不写业务数据） | `{}` |
| `storage.restore` | 从最近备份还原指定键 | `{"key":"report_drafts"}` |
| `logs` | 最近 100 条本机调用日志 | `{}` |

> 注：旧本地 `/api/*` 接口仍保留在 App 本机 `0.0.0.0:18888` 供同 Wi-Fi 调试，但**小豆请统一用上面的中继 `/v1/*`**。

## 报数字段 key（`report.schema` 实时返回）

报数 `values` 是 `Map<String, String>`，键名区分大小写；`report.fill` 也接受标签/别名并自动归一，但推荐直接用 key：

| key | 标签 | 分组 |
|---|---|---|
| `comps` | Comps（%） | 基础数据 |
| `fp` | FP（%） | 基础数据 |
| `sales` | Sales | 基础数据 |
| `adt` | ADT | 基础数据 |
| `at` | AT | 基础数据 |
| `posAdt` | POS ADT | 基础数据 |
| `mopAdt` | MOP ADT | 基础数据 |
| `sr` | SR usd/upt | 其他数据（显示值 = 手填/ADT×1000） |
| `foodUsd` | Food USD/upt | 其他数据（显示值 = 手填/ADT×1000） |
| `foodStore` | **Food in store upt** | 其他数据（显示值 = 手填/POS ADT×1000） |
| `mer` | MER | 其他数据 |
| `cupMix` | 升杯/加类 | 其他数据 |
| `mopScan` | Mop 扫码率（%） | 其他数据 |
| `ext` | 延伸服务 | 其他数据 |
| `lto` | lto | 其他数据 |
| `bev1` | Bev 数值1 | 其他数据（Bev apu = bev1/bev2） |
| `bev2` | Bev 数值2 | 其他数据 |

- 只读派生项：`bevApu`（前端自动计算，不要填）。
- 自定义类目：`report.schema` 的 `custom_fields` 给出 `key`（= 类目 id）、`rule`、`value_keys`；`direct`/`percent`/`base` 填 `values[id]`，`ratio` 填 `values[id+"1"]` 与 `values[id+"2"]`；`base` 规则另需保证 `values[base]`（基数 key）有值。
- 草稿/历史条目结构：`{id, createdAt, values: Map<String,String>, images: [], source?}`，本地存储键 `report_drafts`、`report_history`；自定义类目定义键 `report_custom_fields`。

## 脚本用法

`docs/xiaodou/xiaodou_client.py` 已默认指向中继，只需 Python 3 标准库，无需安装依赖：

```bash
python xiaodou_client.py ping
python xiaodou_client.py device
python xiaodou_client.py status
python xiaodou_client.py schema
python xiaodou_client.py drafts
python xiaodou_client.py shifts
python xiaodou_client.py fill --values '{"sales":"10320.5","adt":"233"}'
python xiaodou_client.py addshift --name 张志超 --date 2026-12-15 --start 09:00 --end 18:00 --hours 9
python xiaodou_client.py navigate --tab 0
python xiaodou_client.py settings --nickname 某某店 --theme dark --emoji-on true
python xiaodou_client.py theme toggle
python xiaodou_client.py emoji on
python xiaodou_client.py avatar 😀
python xiaodou_client.py copy
python xiaodou_client.py clear
python xiaodou_client.py logs
```

可用环境变量覆盖默认值：`TAOWORK_SHARE_CODE`、`TAOWORK_TOKEN`、`TAOWORK_RELAY_BASE`（默认已写好，无需设置）。

## 联调顺序

1. 手机打开 Tao work 并保持前台（「我的 → 外部控制 · 小豆」应显示 **在线**）。
2. `python xiaodou_client.py device` —— 确认 `online: true`。
3. `python xiaodou_client.py ping` —— App 返回 pong。
4. `python xiaodou_client.py status` —— 读状态。
5. `fill` / `addshift` / `navigate` —— 测写入与切页。

## 能力边界

- 能控制：App 暴露的接口（读写报数草稿/班次/设置、切换标签、诊断/备份还原）。
- 不能：直接点击任意界面控件、读剪贴板/通讯录；iOS 在 App 退后台或锁屏后会挂起网络与定时器，此时指令会在中继排队（2 分钟），App 回前台后立即补执行。
- 中继是单实例内存队列，重启会清空未完成指令与结果缓存（不影响 App 本地数据）。
