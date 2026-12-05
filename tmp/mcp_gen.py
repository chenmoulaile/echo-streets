r"""调用用户给的 Gradio MCP 生图（JSON-RPC over HTTP，响应是 SSE 包裹的 JSON）。

用法:
  py -3 tmp/mcp_gen.py <输出前缀> <prompt> [negative_prompt] [ratio] [transparent]

为什么自己解析 SSE: 服务端对 POST 返回 `event: message` + `data: {...}` 两行，
不是纯 JSON；urllib 拿到的就是这两行文本。
"""
import base64
import json
import os
import re
import sys
import urllib.request

URL = "https://studio-liudef07-qwen-image-212.api-inference.modelscope.net/gradio_api/mcp/"
# token 只从环境变量读，不落盘：用户级 MODELSCOPE_MCP_TOKEN（已用
# [Environment]::SetEnvironmentVariable(..., 'User') 写入），本进程没继承到就报错退出。
TOKEN = os.environ.get("MODELSCOPE_MCP_TOKEN", "").strip()
OUT_DIR = r"D:\mygame\trae-images"


def rpc(method: str, params: dict, rid: int = 1) -> dict:
    body = json.dumps({"jsonrpc": "2.0", "id": rid, "method": method, "params": params})
    req = urllib.request.Request(URL, data=body.encode("utf-8"), headers={
        "Authorization": "Bearer " + TOKEN,
        "Content-Type": "application/json",
        "Accept": "application/json, text/event-stream",
    })
    with urllib.request.urlopen(req, timeout=900) as resp:
        raw = resp.read().decode("utf-8", "replace")
    for line in raw.splitlines():
        if line.startswith("data:"):
            return json.loads(line[5:].strip())
    return json.loads(raw)


def save_b64(data: str, path: str) -> None:
    with open(path, "wb") as f:
        f.write(base64.b64decode(data))


def download(url: str, path: str) -> None:
    req = urllib.request.Request(url, headers={"Authorization": "Bearer " + TOKEN})
    with urllib.request.urlopen(req, timeout=900) as resp:
        with open(path, "wb") as f:
            f.write(resp.read())


def walk(node, out_prefix: str, saved: list) -> None:
    """在结果里找图片：base64 数据、data: URL、http(s) 图片链接、Gradio FileData。"""
    if isinstance(node, dict):
        for key, val in node.items():
            if key in ("data", "image", "value") and isinstance(val, str):
                if val.startswith("data:image/"):
                    ext = val.split(";")[0].split("/")[1]
                    p = "%s_%d.%s" % (out_prefix, len(saved), ext)
                    save_b64(val.split(",", 1)[1], p)
                    saved.append(p)
                elif re.match(r"^[A-Za-z0-9+/=\s]{200,}$", val):
                    p = "%s_%d.png" % (out_prefix, len(saved))
                    save_b64(val, p)
                    saved.append(p)
            if key in ("url", "path") and isinstance(val, str) and re.search(r"\.(png|jpe?g|webp)(\?|$)", val):
                url = val if val.startswith("http") else URL.rsplit("/gradio_api/", 1)[0] + "/gradio_api/file=" + val
                p = "%s_%d.png" % (out_prefix, len(saved))
                try:
                    download(url, p)
                    saved.append(p)
                except Exception as exc:  # noqa: BLE001
                    print("[warn] 下载失败 %s: %s" % (url, exc))
            walk(val, out_prefix, saved)
    elif isinstance(node, list):
        for item in node:
            walk(item, out_prefix, saved)


def main() -> None:
    if not TOKEN:
        print("[mcp] 环境变量 MODELSCOPE_MCP_TOKEN 未设置。"
              "新开一个 shell（用户级环境变量不会回灌到已开的进程）后重试。")
        sys.exit(2)
    out_prefix = os.path.join(OUT_DIR, sys.argv[1])
    prompt = sys.argv[2]
    negative = sys.argv[3] if len(sys.argv) > 3 else ""
    ratio = sys.argv[4] if len(sys.argv) > 4 else "16:9（2752×1536）"
    transparent = (sys.argv[5] if len(sys.argv) > 5 else "1") == "1"
    args = {
        "prompt": prompt,
        "negative_prompt": negative,
        "ratio": ratio,
        "steps": 40,
        "cfg": 1.0,
        "seed": -1,
        "transparent": transparent,
    }
    print("[mcp] tools/call generate ratio=%s transparent=%s" % (ratio, transparent))
    result = rpc("tools/call", {"name": "generate", "arguments": args})
    with open(out_prefix + "_result.json", "w", encoding="utf-8") as f:
        json.dump(result, f, ensure_ascii=False, indent=1)
    saved: list = []
    walk(result, out_prefix, saved)
    # 结果里没有可解析的图片时，把结构打印出来（不含 base64 正文）
    def brief(node, depth=0):
        if isinstance(node, dict):
            return {k: brief(v, depth + 1) for k, v in node.items()}
        if isinstance(node, list):
            return [brief(v, depth + 1) for v in node[:4]]
        if isinstance(node, str) and len(node) > 160:
            return node[:160] + "...<%d chars>" % len(node)
        return node
    print("[mcp] saved=%s" % saved)
    print("[mcp] structure=%s" % json.dumps(brief(result), ensure_ascii=False)[:2000])


if __name__ == "__main__":
    main()
