"""Apple 那邊看到的：這個 build 用哪個 SDK 打包、最低系統（只查，不改任何東西）。
2027 年 4 月起要 iOS 27 SDK 以上才能上傳（ITMS-90725）。
用法：python3 ci/build_info.py --app <App ID> --build <版號>"""
import argparse

from asc import ApiError, call, summary

p = argparse.ArgumentParser()
p.add_argument("--app", required=True)
p.add_argument("--build", required=True)
args = p.parse_args()
try:
    r = call("GET", "/builds", query={"filter[app]": args.app, "filter[version]": args.build, "include": "buildBundles", "limit": 1})
    for b in r.get("data", []):
        summary(f"- Apple 看到的最低系統：iOS {b['attributes'].get('minOsVersion')}")
    for b in r.get("included", []):
        a = b.get("attributes", {})
        summary(f"- Apple 看到的 SDK：{a.get('sdkBuild')}（系統 {a.get('platformBuild')}）")
except ApiError as e:
    print(f"查不到 build 的 SDK：{e}")
