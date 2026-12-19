#!/usr/bin/env python3
"""Tao work 小豆控制脚本（跨网络固定中继版）。

默认直接走固定公网中继，手机在任意 Wi-Fi / 5G 都能用（App 保持前台）。
用法：
  python xiaodou_client.py ping
  python xiaodou_client.py device
  python xiaodou_client.py status
  python xiaodou_client.py schema
  python xiaodou_client.py drafts
  python xiaodou_client.py shifts
  python xiaodou_client.py fill --values '{"sales":"10320.5","adt":"233"}'
  python xiaodou_client.py addshift --name 张志超 --date 2026-12-15 --start 09:00 --end 18:00 --hours 9 --role SM --staff-id E012
  python xiaodou_client.py upshift --name 张志超 --date 2026-12-07 --start 09:00 --end 18:00 --hours 9
  python xiaodou_client.py importshifts --file shifts.json
  python xiaodou_client.py updshift --id shift_xxx --end 20:00 --hours 10
  python xiaodou_client.py delshift --id shift_xxx
  python xiaodou_client.py conflicts
  python xiaodou_client.py summary --start 2026-12-16 --end 2027-01-15
  python xiaodou_client.py export --format csv
  python xiaodou_client.py template --op save --name 早班 --start 09:00 --end 18:00
  python xiaodou_client.py template --op apply --id tpl_xxx --name 张志超 --date 2026-12-15
  python xiaodou_client.py swap --op add --from-name 张三 --to-name 李四 --date 2026-12-15
  python xiaodou_client.py navigate --tab 3
  python xiaodou_client.py tvsources
  python xiaodou_client.py tvsource --op test --source https://.../jsm.json
  python xiaodou_client.py tvsource --op add --source https://.../jsm.json
  python xiaodou_client.py tvsearch --keyword 三体
  python xiaodou_client.py tvplay --url https://.../channel.m3u8
  python xiaodou_client.py settings --nickname 某某店
  python xiaodou_client.py logs
  python xiaodou_client.py diagnostics
  python xiaodou_client.py raw --action status --params '{}'

配置：默认已内置中继地址/分享码/令牌；可用环境变量覆盖：
  TAOWORK_RELAY_BASE / TAOWORK_SHARE_CODE / TAOWORK_TOKEN
"""
import os
import json
import argparse
import urllib.request
import urllib.error
import urllib.parse

BASE = os.environ.get("TAOWORK_RELAY_BASE", "https://taowork-control-relay.app.workbuddy.host").rstrip("/")
SHARE_CODE = os.environ.get("TAOWORK_SHARE_CODE", "TQNQIFRW6R")
TOKEN = os.environ.get("TAOWORK_TOKEN", "")  # 令牌不入库：使用前 export TAOWORK_TOKEN=你的令牌
WAIT = os.environ.get("TAOWORK_WAIT", "15")


def _url(path, extra=None):
    q = {"sharecode": SHARE_CODE, "token": TOKEN}
    if extra:
        q.update(extra)
    return BASE + path + "?" + urllib.parse.urlencode(q)


def _open(url, body=None, method="GET", timeout=25):
    data = json.dumps(body, ensure_ascii=False).encode("utf-8") if body is not None else None
    headers = {"Accept": "application/json"}
    if data is not None:
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return resp.status, resp.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")
    except urllib.error.URLError as e:
        return -1, json.dumps({"ok": False, "error": "network_unreachable", "message": str(e.reason)}, ensure_ascii=False)
    except Exception as e:
        return -1, json.dumps({"ok": False, "error": "request_failed", "message": str(e)}, ensure_ascii=False)


def call(action, params=None, wait=WAIT):
    body = {"action": action, "params": params or {}}
    status, raw = _open(_url("/v1/call", {"wait": wait}), body=body, method="POST", timeout=max(25, int(wait) + 10))
    _print(status, raw)


def _print(status, raw):
    try:
        obj = json.loads(raw)
        print(json.dumps(obj, ensure_ascii=False, indent=2))
    except Exception:
        print("HTTP %s: %s" % (status, raw))


def main():
    p = argparse.ArgumentParser(description="Tao work 小豆跨网中继控制脚本")
    sub = p.add_subparsers(dest="cmd", required=True)

    sub.add_parser("ping")
    sub.add_parser("device")
    sub.add_parser("status")
    sub.add_parser("schema")
    sub.add_parser("drafts")
    sub.add_parser("shifts")
    sub.add_parser("logs")
    sub.add_parser("diagnostics")

    f = sub.add_parser("fill")
    f.add_argument("--values", required=True, help='JSON 对象，如 \'{"sales":"10320.5"}\'')

    a = sub.add_parser("addshift")
    a.add_argument("--name", required=True)
    a.add_argument("--date", required=True)
    a.add_argument("--start", default="09:00")
    a.add_argument("--end", default="18:00")
    a.add_argument("--hours", default=None)
    a.add_argument("--role", default=None, help="岗位 SM / BA / SS")
    a.add_argument("--staff-id", dest="staff_id", default=None, help="员工编号，写入并持久化")
    a.add_argument("--break", dest="break_minutes", default=None, help="休息分钟")
    a.add_argument("--on-conflict", dest="on_conflict", default=None,
                   help="重复时：reject 拒绝 / replace 覆盖（默认）/ append 追加")

    up = sub.add_parser("upshift")
    up.add_argument("--name", required=True)
    up.add_argument("--date", required=True)
    up.add_argument("--start", default="09:00")
    up.add_argument("--end", default="18:00")
    up.add_argument("--hours", default=None)
    up.add_argument("--role", default=None)
    up.add_argument("--staff-id", dest="staff_id", default=None)

    im = sub.add_parser("importshifts")
    im.add_argument("--file", required=True, help="JSON 文件：班次对象数组或 {\"shifts\":[...]}")

    u = sub.add_parser("updshift")
    u.add_argument("--id", required=True)
    u.add_argument("--name", default=None)
    u.add_argument("--date", default=None)
    u.add_argument("--start", default=None)
    u.add_argument("--end", default=None)
    u.add_argument("--hours", default=None)
    u.add_argument("--role", default=None)
    u.add_argument("--staff-id", dest="staff_id", default=None)

    d = sub.add_parser("delshift")
    d.add_argument("--id", required=True)

    sub.add_parser("conflicts")
    sm = sub.add_parser("summary")
    sm.add_argument("--start", default=None)
    sm.add_argument("--end", default=None)
    ex = sub.add_parser("export")
    ex.add_argument("--format", default="text", help="text / csv")
    ex.add_argument("--start", default=None)
    ex.add_argument("--end", default=None)

    tpl = sub.add_parser("template")
    tpl.add_argument("--op", required=True, choices=["list", "save", "apply", "delete"])
    tpl.add_argument("--id", default=None)
    tpl.add_argument("--name", default=None)
    tpl.add_argument("--start", default=None)
    tpl.add_argument("--end", default=None)
    tpl.add_argument("--date", default=None)

    sw = sub.add_parser("swap")
    sw.add_argument("--op", required=True, choices=["list", "add", "update", "delete"])
    sw.add_argument("--id", default=None)
    sw.add_argument("--from-name", dest="from_name", default=None)
    sw.add_argument("--to-name", dest="to_name", default=None)
    sw.add_argument("--date", default=None)
    sw.add_argument("--reason", default=None)
    sw.add_argument("--status", default=None)

    n = sub.add_parser("navigate")
    n.add_argument("--tab", required=True, help="0 报数 / 1 排班 / 2 我的 / 3 娱乐")

    sub.add_parser("tvsources")
    sub.add_parser("tvrefresh")
    sub.add_parser("cacheclear", help="清除缓存数据")
    sub.add_parser("dataclear", help="一键清空全部软件数据（保留控制令牌）")

    tvs = sub.add_parser("tvsource")
    tvs.add_argument("--op", choices=[
        "test", "add", "add-many", "delete", "delete-many", "clear",
        "delete-invalid", "retest",
    ], required=True)
    tvs.add_argument("--source", default=None, help="配置地址 / 接口 / JSON / M3U")
    tvs.add_argument("--sources", default=None, help="多行地址，每行一个")
    tvs.add_argument("--ids", default=None, help="批量删除的订阅源 id，逗号分隔")
    tvs.add_argument("--id", default=None, help="删除/重测订阅源时的 id")

    tvsrch = sub.add_parser("tvsearch")
    tvsrch.add_argument("--keyword", required=True)
    tvsrch.add_argument("--mode", choices=["exact", "fuzzy"], default="fuzzy")
    tvsrch.add_argument("--site-key", dest="site_key", default=None)

    tvf = sub.add_parser("tvfind")
    tvf.add_argument("--name", required=True)
    tvf.add_argument("--id", default=None)
    tvf.add_argument("--site-key", dest="site_key", default=None)

    tve = sub.add_parser("tvepisode")
    tve.add_argument("--name", required=True)
    tve.add_argument("--episode", required=True, help="第3集 / 03 / EP03")
    tve.add_argument("--id", default=None)
    tve.add_argument("--site-key", dest="site_key", default=None)
    tve.add_argument("--play", action="store_true", help="找到后直接调用系统播放器")

    tvd = sub.add_parser("tvdetail")
    tvd.add_argument("--name", required=True)
    tvd.add_argument("--id", default=None)
    tvd.add_argument("--site-key", dest="site_key", default=None)

    tvfav = sub.add_parser("tvfavorite")
    tvfav.add_argument("--name", required=True)
    tvfav.add_argument("--id", default=None)
    tvfav.add_argument("--site-key", dest="site_key", default=None)
    tvfav.add_argument("--on", choices=["true", "false"], default=None)

    sub.add_parser("tvhistory")
    sub.add_parser("tvhistoryclear")
    sub.add_parser("tvfavorites")

    tvlive = sub.add_parser("tvlivesearch")
    tvlive.add_argument("--keyword", required=True)

    tvui = sub.add_parser("tvui")
    tvui.add_argument("--action", required=True, choices=[
        "site", "filter", "history", "favorites", "orientation", "systemPlayer",
        "speed", "seek", "playback", "lock", "nextLine",
    ])
    tvui.add_argument("--speed", type=float, default=None)
    tvui.add_argument("--seconds", type=float, default=None)
    tvui.add_argument("--command", choices=["play", "pause", "toggle"], default=None)
    tvui.add_argument("--locked", choices=["true", "false"], default=None)
    tvui.add_argument("--key", default=None)
    tvui.add_argument("--name", default=None)
    tvui.add_argument("--category", default=None)
    tvui.add_argument("--year", default=None)
    tvui.add_argument("--area", default=None)
    tvui.add_argument("--tag", default=None)
    tvui.add_argument("--landscape", action="store_true")

    tvn = sub.add_parser("tvnavigate")
    tvn.add_argument("--section", choices=["vod", "live"], required=True)

    tvp = sub.add_parser("tvplay")
    tvp.add_argument("--url", default=None)
    tvp.add_argument("--site-key", dest="site_key", default=None)
    tvp.add_argument("--id", default=None)
    tvp.add_argument("--episode", default=None, help="第3集 / 03")

    s = sub.add_parser("settings")
    s.add_argument("--nickname", default=None)
    s.add_argument("--my-name", dest="my_name", default=None)
    s.add_argument("--theme", choices=["light", "dark", "toggle"], default=None,
                   help="日夜主题")
    s.add_argument("--emoji-on", dest="emoji_on", choices=["true", "false"],
                   default=None, help="随机表情开关")

    th = sub.add_parser("theme")
    th.add_argument("mode", choices=["light", "dark", "toggle"])

    em = sub.add_parser("emoji")
    em.add_argument("on", choices=["on", "off"])

    av = sub.add_parser("avatar")
    av.add_argument("value", help="emoji 字符（如 😀）或 default 重置")

    sub.add_parser("copy", help="一键复制报数文案")
    sub.add_parser("clear", help="清空当前报数数据")
    sub.add_parser("stamp", help="显示星巴克印章")

    r = sub.add_parser("raw")
    r.add_argument("--action", required=True)
    r.add_argument("--params", default="{}")

    args = p.parse_args()

    if args.cmd == "device":
        status, raw = _open(_url("/v1/device"), timeout=15)
        _print(status, raw)
        return

    if args.cmd == "ping":
        call("ping")
    elif args.cmd == "status":
        call("status")
    elif args.cmd == "schema":
        call("report.schema")
    elif args.cmd == "drafts":
        call("report.draft")
    elif args.cmd == "shifts":
        call("shift.list")
    elif args.cmd == "logs":
        call("logs")
    elif args.cmd == "diagnostics":
        call("diagnostics")
    elif args.cmd == "fill":
        try:
            values = json.loads(args.values)
        except Exception as e:
            print(json.dumps({"ok": False, "code": 1, "message": "values 不是合法 JSON: %s" % e}, ensure_ascii=False))
            return
        call("report.fill", {"values": values})
    elif args.cmd == "addshift":
        body = {"name": args.name, "date": args.date, "start": args.start, "end": args.end}
        if args.hours is not None:
            body["hours"] = args.hours
        if args.role is not None:
            body["role"] = args.role
        if args.break_minutes is not None:
            body["breakMinutes"] = args.break_minutes
        if args.staff_id is not None:
            body["staffId"] = args.staff_id
        if args.on_conflict is not None:
            body["onConflict"] = args.on_conflict
        call("shift.add", body)
    elif args.cmd == "upshift":
        body = {"name": args.name, "date": args.date, "start": args.start, "end": args.end}
        if args.hours is not None:
            body["hours"] = args.hours
        if args.role is not None:
            body["role"] = args.role
        if args.staff_id is not None:
            body["staffId"] = args.staff_id
        call("shift.upsert", body)
    elif args.cmd == "importshifts":
        try:
            with open(args.file, encoding="utf-8") as fh:
                payload = json.load(fh)
            shifts = payload if isinstance(payload, list) else payload.get("shifts", [])
        except Exception as e:
            print(json.dumps({"ok": False, "code": 1, "message": "导入文件读取失败: %s" % e}, ensure_ascii=False))
            return
        call("shift.import", {"shifts": shifts})
    elif args.cmd == "updshift":
        body = {"id": args.id}
        for k in ("name", "date", "start", "end", "hours", "role", "staff_id"):
            v = getattr(args, k)
            if v is not None:
                body["staffId" if k == "staff_id" else k] = v
        call("shift.update", body)
    elif args.cmd == "delshift":
        call("shift.delete", {"id": args.id})
    elif args.cmd == "conflicts":
        call("shift.conflicts")
    elif args.cmd == "summary":
        call("shift.summary", {"start": args.start, "end": args.end})
    elif args.cmd == "export":
        call("shift.export", {"format": args.format, "start": args.start, "end": args.end})
    elif args.cmd == "template":
        if args.op == "list":
            call("shift.template.list")
        elif args.op == "save":
            call("shift.template.save", {"name": args.name, "start": args.start, "end": args.end})
        elif args.op == "apply":
            call("shift.template.apply", {"id": args.id, "name": args.name, "date": args.date})
        elif args.op == "delete":
            call("shift.template.delete", {"id": args.id})
    elif args.cmd == "swap":
        if args.op == "list":
            call("shift.swap.list")
        elif args.op == "add":
            call("shift.swap.add", {"fromName": args.from_name, "toName": args.to_name,
                                    "date": args.date, "reason": args.reason})
        elif args.op == "update":
            body = {"id": args.id}
            if args.status is not None:
                body["status"] = args.status
            if args.reason is not None:
                body["reason"] = args.reason
            call("shift.swap.update", body)
        elif args.op == "delete":
            call("shift.swap.delete", {"id": args.id})
    elif args.cmd == "navigate":
        call("navigate", {"tab": args.tab})
    elif args.cmd == "cacheclear":
        call("cache.clear")
    elif args.cmd == "dataclear":
        call("data.clear")
    elif args.cmd == "tvsources":
        call("tv.sources")
    elif args.cmd == "tvrefresh":
        call("tv.refresh")
    elif args.cmd == "tvsource":
        op = args.op
        if op == "delete":
            call("tv.source.delete", {"id": args.id})
        elif op == "delete-many":
            ids = [x.strip() for x in (args.ids or "").split(",") if x.strip()]
            call("tv.source.delete-many", {"ids": ids})
        elif op == "clear":
            call("tv.source.clear")
        elif op == "delete-invalid":
            call("tv.source.delete-invalid")
        elif op == "retest":
            call("tv.source.retest", {"id": args.id})
        else:
            body = {}
            if args.sources:
                body["sources"] = [x.strip() for x in args.sources.split("\n") if x.strip()]
            elif args.source:
                body["source"] = args.source
            if op == "test":
                call("tv.source.test", body)
            elif op == "add-many":
                call("tv.source.add-many", body)
            else:
                call("tv.source.add", body)
    elif args.cmd == "tvsearch":
        body = {"keyword": args.keyword, "mode": args.mode}
        if args.site_key:
            body["siteKey"] = args.site_key
        call("tv.search", body)
    elif args.cmd == "tvfind":
        body = {"name": args.name}
        if args.id:
            body["id"] = args.id
        if args.site_key:
            body["siteKey"] = args.site_key
        call("tv.find", body)
    elif args.cmd == "tvepisode":
        body = {"name": args.name, "episode": args.episode, "play": args.play}
        if args.id:
            body["id"] = args.id
        if args.site_key:
            body["siteKey"] = args.site_key
        call("tv.episode", body)
    elif args.cmd == "tvdetail":
        body = {"name": args.name}
        if args.id:
            body["id"] = args.id
        if args.site_key:
            body["siteKey"] = args.site_key
        call("tv.detail", body)
    elif args.cmd == "tvfavorite":
        body = {"name": args.name}
        if args.id:
            body["id"] = args.id
        if args.site_key:
            body["siteKey"] = args.site_key
        if args.on:
            body["favorite"] = args.on == "true"
        call("tv.favorite", body)
    elif args.cmd == "tvhistory":
        call("tv.history")
    elif args.cmd == "tvhistoryclear":
        call("tv.history.clear")
    elif args.cmd == "tvfavorites":
        call("tv.favorites")
    elif args.cmd == "tvlivesearch":
        call("tv.live.search", {"keyword": args.keyword})
    elif args.cmd == "tvui":
        body = {"action": args.action}
        for key in ("key", "name", "category", "year", "area", "tag"):
            value = getattr(args, key)
            if value:
                body[key] = value
        if args.landscape:
            body["landscape"] = True
        if args.speed is not None:
            body["speed"] = args.speed
        if args.seconds is not None:
            body["seconds"] = args.seconds
        if args.command:
            body["command"] = args.command
        if args.locked:
            body["locked"] = args.locked == "true"
        call("tv.ui", body)
    elif args.cmd == "tvnavigate":
        call("tv.navigate", {"section": args.section})
    elif args.cmd == "tvplay":
        body = {}
        if args.url:
            body["url"] = args.url
        if args.site_key and args.id:
            body["siteKey"] = args.site_key
            body["id"] = args.id
        if args.episode:
            body["episode"] = args.episode
        call("tv.play", body)
    elif args.cmd == "settings":
        body = {}
        if args.nickname is not None:
            body["nickname"] = args.nickname
        if args.my_name is not None:
            body["myName"] = args.my_name
        if args.theme is not None:
            body["theme"] = args.theme
        if args.emoji_on is not None:
            body["emojiOn"] = args.emoji_on == "true"
        call("settings.update", body)
    elif args.cmd == "theme":
        call("theme.set", {"mode": args.mode})
    elif args.cmd == "emoji":
        call("emoji.set", {"on": args.on == "on"})
    elif args.cmd == "avatar":
        call("avatar.set", {"emoji": args.value})
    elif args.cmd == "copy":
        call("report.copy")
    elif args.cmd == "clear":
        call("report.clear")
    elif args.cmd == "stamp":
        call("report.stamp")
    elif args.cmd == "raw":
        try:
            params = json.loads(args.params)
        except Exception as e:
            print(json.dumps({"ok": False, "code": 1, "message": "params 不是合法 JSON: %s" % e}, ensure_ascii=False))
            return
        call(args.action, params)


if __name__ == "__main__":
    main()
