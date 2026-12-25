#!/usr/bin/env python3
"""Public YouTube channel numbers for a desktop widget. Standard library only.

  youtube_stats.py setup            ask for the API key and the channels, once per PC
  youtube_stats.py fetch            print the numbers as JSON, from the cache while it is fresh
  youtube_stats.py fetch --max-age 60   accept a cache of at most 60 seconds (never less than 30)

Setup writes ~/.config/youtube-stats/config.json, readable only by you. The key is a plain Google API
key: it reads public data only and can't sign in, upload or change anything. It travels in a request
header, so it doesn't show up in the process list, in URLs or in error messages.

Total views are the sum of the public videos when that is higher than the channel's own counter, which
lags by a day or more. YouTube has no "last 24 hours" number for an API key, so the script keeps its own
samples and compares with them; `gained_hours` says how far back that comparison really goes.

YouTube's servers don't agree with each other: two requests a minute apart can return 1,081 and then 856
views. Every count is therefore the highest one seen in the last 6 hours, so numbers don't jump back.
"""
import argparse
import fcntl
import getpass
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

HOME = Path.home()
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config") / "youtube-stats/config.json"
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or HOME / ".cache") / "youtube-stats"
API = "https://www.googleapis.com/youtube/v3/"

CHANNEL_ID = re.compile(r"UC[\w-]{22}", re.A)
VIDEO_ID = re.compile(r"[\w-]{11}", re.A)
HANDLE = re.compile(r"@[\w.\-·]{3,30}")
MIN_AGE = 30            # seconds; opening the widget over and over must not eat the daily quota
MAX_CHANNELS = 10
MAX_PAGES = 20          # 50 videos each
MAX_BYTES = 5_000_000
DAY = 86400
SETTLE = 6 * 3600       # see "don't agree with each other" above


class StatsError(Exception):
    """A message that is safe to show in the widget."""


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):  # the key header must not follow a redirect to another host
        return None


opener = urllib.request.build_opener(NoRedirect)


def private_write(path, content):
    """Replace a file in one step; only the owner can read it."""
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    tmp = path.with_name(f"{path.name}.{os.getpid()}.tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(content)
        os.replace(tmp, path)
    except BaseException:
        tmp.unlink(missing_ok=True)
        raise


# ---------------------------------------------------------------- YouTube
def api(key, resource, **params):
    req = urllib.request.Request(API + resource + "?" + urllib.parse.urlencode(params), headers={"X-Goog-Api-Key": key})
    try:
        with opener.open(req, timeout=20) as r:
            return json.loads(r.read(MAX_BYTES))
    except urllib.error.HTTPError as e:
        body = e.read(MAX_BYTES).decode(errors="replace")
        if "quotaExceeded" in body:
            raise StatsError("Daily YouTube limit reached") from None
        if "API_KEY_INVALID" in body or "API key expired" in body:
            raise StatsError("YouTube rejected the API key") from None
        if e.code == 403:
            raise StatsError("The API key isn't allowed to use the YouTube Data API") from None
        raise StatsError(f"YouTube answered with error {e.code}") from None
    except (urllib.error.URLError, TimeoutError, ConnectionError):
        raise StatsError("Can't reach YouTube") from None
    except ValueError:
        raise StatsError("YouTube sent an unreadable answer") from None


def upload_ids(key, playlist):
    ids, page = [], {}
    for _ in range(MAX_PAGES):
        try:
            r = api(key, "playlistItems", part="contentDetails", playlistId=playlist, maxResults=50, **page)
        except StatsError as e:
            if "error 404" in str(e):  # a channel without uploads has no playlist yet
                break
            raise
        ids += [i["contentDetails"]["videoId"] for i in r.get("items", [])]
        if not r.get("nextPageToken"):
            break
        page = {"pageToken": r["nextPageToken"]}
    return [i for i in ids if VIDEO_ID.fullmatch(i)]


def count(stats, name):
    return int(stats[name]) if name in stats else None  # hidden counts are missing


def avatar(channel_id, url):
    """Keep the logo next to the numbers, so the widget itself never loads anything from the web."""
    path = CACHE / f"{channel_id}.img"
    if path.exists() and time.time() - path.stat().st_mtime < 7 * DAY:
        return str(path)
    host = urllib.parse.urlsplit(url)
    if host.scheme == "https" and (host.hostname or "").endswith((".ggpht.com", ".googleusercontent.com")):
        try:
            with opener.open(url, timeout=10) as r:
                img = r.read(MAX_BYTES)
            if img.startswith((b"\x89PNG\r\n", b"\xff\xd8\xff")) or img[8:12] == b"WEBP":
                private_write(path, img)
        except OSError:
            pass  # an old logo or none is fine
    return str(path) if path.exists() else ""


def read_channels(key, wanted):
    found = {c["id"]: c for c in api(key, "channels", part="snippet,statistics,contentDetails",
                                     id=",".join(wanted), maxResults=50).get("items", [])}
    out = []
    for cid in wanted:
        c = found.get(cid)
        if not c:
            continue
        ids = upload_ids(key, c["contentDetails"]["relatedPlaylists"]["uploads"])
        videos = []
        for i in range(0, len(ids), 50):
            videos += api(key, "videos", part="snippet,statistics", id=",".join(ids[i:i + 50])).get("items", [])
        newest = max(videos, key=lambda v: v["snippet"]["publishedAt"], default=None)
        views = [count(v.get("statistics", {}), "viewCount") or 0 for v in videos]
        out.append({
            "id": cid, "title": c["snippet"]["title"],
            "avatar": avatar(cid, c["snippet"]["thumbnails"].get("medium", {}).get("url", "")),
            "subscribers": None if c["statistics"].get("hiddenSubscriberCount") else count(c["statistics"], "subscriberCount"),
            "views": max(sum(views), count(c["statistics"], "viewCount") or 0),
            "videos": len(videos),
            "newest": newest and {
                "id": newest["id"], "title": newest["snippet"]["title"], "published": newest["snippet"]["publishedAt"],
                "views": count(newest.get("statistics", {}), "viewCount"),
                "likes": count(newest.get("statistics", {}), "likeCount"),
            },
        })
    if not out:
        raise StatsError("YouTube doesn't know these channels")
    return out


# ---------------------------------------------------------------- 24-hour change
def gained(samples, views, now):
    """(views gained, hours that covers). Aims at 24 hours; while the samples are younger, uses the oldest.

    `samples` is [(time, views), ...] in time order. Between two samples (PC was off) it assumes even growth.
    """
    target = now - DAY
    before = [s for s in samples if s[0] <= target]
    after = [s for s in samples if s[0] > target]
    if not before:
        if not after or now - after[0][0] < 600:
            return None, None
        return views - after[0][1], (now - after[0][0]) / 3600
    t0, v0 = before[-1]
    t1, v1 = after[0] if after else (now, views)
    base = v0 + (v1 - v0) * (target - t0) / (t1 - t0)
    return round(views - base), 24


def settle(channel, samples, now):
    """Replace the counts in `channel` with the highest recent ones; returns the new sample."""
    recent = [s for s in samples if s["time"] > now - SETTLE]
    newest = channel["newest"] or {"id": None, "views": None, "likes": None}
    raw = {"views": channel["views"], "newest": newest["id"], "newest_views": newest["views"], "likes": newest["likes"]}
    channel["views"] = max([raw["views"]] + [s["raw"]["views"] for s in recent])
    same = [s["raw"] for s in recent if s["raw"]["newest"] == newest["id"]]
    for field, name in (("views", "newest_views"), ("likes", "likes")):
        if newest[field] is not None:
            newest[field] = max([newest[field]] + [x[name] for x in same if x[name] is not None])
    return {"time": now, "raw": raw, "views": channel["views"]}


# ---------------------------------------------------------------- commands
def load_json(path, default):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return default


def load_config():
    if not CONFIG.exists():
        raise StatsError("Not set up")
    if CONFIG.stat().st_mode & 0o077:
        CONFIG.chmod(0o600)
    cfg = load_json(CONFIG, {})
    key, ids = cfg.get("api_key"), cfg.get("channels")
    if not isinstance(key, str) or not key or not isinstance(ids, list):
        raise StatsError("The settings file is damaged, run setup again")
    ids = [i for i in ids if isinstance(i, str) and CHANNEL_ID.fullmatch(i)][:MAX_CHANNELS]
    if not ids:
        raise StatsError("No channels set, run setup again")
    return key, ids


def fetch(max_age):
    """The cached numbers, refreshed first if they are older than max_age seconds. Never raises StatsError:
    the last good numbers stay, with the reason in `error`."""
    CACHE.mkdir(parents=True, exist_ok=True, mode=0o700)
    with open(CACHE / "lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)  # two widgets on one desktop share one request
        stats_file, samples_file = CACHE / "stats.json", CACHE / "samples.json"
        try:
            key, ids = load_config()
        except StatsError as e:
            return {"configured": CONFIG.exists(), "error": str(e), "updated": 0, "channels": []}
        last = load_json(stats_file, {})
        channels = [c for c in last.get("channels", []) if c.get("id") in ids]
        now = time.time()
        fresh = 0 <= now - last.get("updated", 0) < max(max_age, MIN_AGE)
        if fresh and last.get("asked") == ids:
            return last
        try:
            channels = read_channels(key, ids)
        except StatsError as e:
            return {**last, "configured": True, "error": str(e), "updated": last.get("updated", 0), "channels": channels}
        old = load_json(samples_file, {})
        samples = {}
        for c in channels:
            mine = [s for s in old.get(c["id"], []) if now - 3 * DAY < s["time"] < now]
            sample = settle(c, mine, now)
            c["gained"], c["gained_hours"] = gained([(s["time"], s["views"]) for s in mine], c["views"], now)
            samples[c["id"]] = mine + [sample]
        result = {"configured": True, "error": "", "updated": now, "asked": ids, "channels": channels}
        private_write(samples_file, json.dumps(samples).encode())
        private_write(stats_file, json.dumps(result).encode())
        return result


def setup():
    print("You need an API key from Google Cloud (APIs & Services > Credentials > Create credentials > API key),\n"
          "restricted to \"YouTube Data API v3\". It only reads public data.\n")
    key = getpass.getpass("API key (stays hidden while you paste it): ").strip()
    if not re.fullmatch(r"[\w-]{20,100}", key, re.A):
        raise StatsError("That doesn't look like an API key")
    ids = []
    print("\nChannels, one per line, as @handle or channel ID (UC...). Empty line when you're done.")
    while len(ids) < MAX_CHANNELS:
        text = input("Channel: ").strip()
        if not text:
            break
        if CHANNEL_ID.fullmatch(text):
            query = {"id": text}
        elif HANDLE.fullmatch(text):
            query = {"forHandle": text}
        else:
            print("  Please enter a @handle or a channel ID.")
            continue
        items = api(key, "channels", part="snippet", **query).get("items", [])
        if not items:
            print("  YouTube doesn't know that channel.")
        elif items[0]["id"] not in ids:
            ids.append(items[0]["id"])
            print("  Added", items[0]["snippet"]["title"])
    if not ids:
        raise StatsError("No channels entered, nothing saved")
    private_write(CONFIG, json.dumps({"api_key": key, "channels": ids}, indent=2).encode() + b"\n")
    print(f"\nSaved to {CONFIG} (only you can read it).")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("setup")
    sub.add_parser("fetch").add_argument("--max-age", type=int, default=840, metavar="SECONDS")
    args = ap.parse_args()
    if args.cmd == "fetch":
        print(json.dumps(fetch(args.max_age)))
        return
    try:
        setup()
    except StatsError as e:
        sys.exit(f"{e}.")
    except (KeyboardInterrupt, EOFError):
        sys.exit("\nCancelled, nothing saved.")


if __name__ == "__main__":
    main()
