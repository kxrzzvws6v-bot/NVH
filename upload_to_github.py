#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""通过 GitHub REST API 把 NVHiOS 目录上传到仓库（绕过被封的 git push）。
用法:
  python3 upload_to_github.py <TOKEN>           # 上传全部文件
  python3 upload_to_github.py <TOKEN> dispatch  # 上传后再触发打包工作流
令牌只在本次运行使用，不写入任何文件。
"""
import base64
import json
import sys
import time
import urllib.request
import urllib.error
from pathlib import Path

OWNER = "kxrzzvws6v-bot"
REPO = "NVH"
BRANCH = "main"
SRC = Path("C:/Users/UserX/WorkBuddy/2026-12-15-17-54-39/NVHiOS")
API = f"https://api.github.com/repos/{OWNER}/{REPO}"

token = sys.argv[1] if len(sys.argv) > 1 else None
do_dispatch = "dispatch" in sys.argv[2:]
if not token or not token.startswith("ghp_"):
    print("ERROR: 请提供以 ghp_ 开头的令牌")
    sys.exit(1)

HEADERS = {
    "User-Agent": "NVH-Uploader",
    "Accept": "application/vnd.github+json",
    "Authorization": f"Bearer {token}",
    "X-GitHub-Api-Version": "2022-11-28",
}


def api(method, path, body=None):
    url = path if path.startswith("http") else f"{API}{path}"
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(url, data=data, headers=HEADERS, method=method)
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return r.status, json.loads(r.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")


# 1. 确认令牌有效
status, me = api("GET", "https://api.github.com/user")
if status != 200:
    print(f"ERROR: 令牌无效 (HTTP {status}): {me}")
    sys.exit(1)
print(f"令牌有效，登录用户: {me.get('login')}")

# 2. 收集所有要上传的文件（排除 .git）
files = sorted(
    p for p in SRC.rglob("*")
    if p.is_file() and ".git" not in p.parts
)
print(f"共 {len(files)} 个文件待上传")

# 3. 逐个上传（Contents API 会自动创建路径和目录）
ok, fail = 0, []
for p in files:
    rel = p.relative_to(SRC).as_posix()
    content = base64.b64encode(p.read_bytes()).decode("ascii")
    body = {
        "message": f"Add {rel}",
        "content": content,
        "branch": BRANCH,
    }
    status, resp = api("PUT", f"/contents/{rel}", body)
    if status in (200, 201):
        ok += 1
        print(f"  OK   {rel}")
    else:
        fail.append((rel, status, resp))
        print(f"  FAIL {rel} (HTTP {status})")

print(f"\n上传完成: {ok}/{len(files)} 成功")
if fail:
    print("失败明细:")
    for rel, status, resp in fail:
        print(f"  {rel}: HTTP {status} - {str(resp)[:200]}")
    sys.exit(2)

# 4. 可选：触发打包工作流
if do_dispatch:
    print("\n触发打包工作流...")
    status, resp = api("POST", "/actions/workflows/build-ipa.yml/dispatches", {"ref": BRANCH})
    if status in (200, 201, 204):
        print("  打包已触发，稍后可在 Actions 页看到 NVHApp-unsigned 制品")
    else:
        print(f"  触发失败 (HTTP {status}): {str(resp)[:300]}")
