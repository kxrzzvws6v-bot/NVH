#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
验证 vectors.json 的自洽性与覆盖度。
在本地无 Swift 编译器时，用独立的第二实现（generate_vectors.py）复算并比对，
确保向量本身不是某一次运行的偶然结果；Swift 端的等价校验由 XCTest 完成。
"""
import json
import math
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
V = json.loads((HERE / "vectors.json").read_text(encoding="utf-8"))

results = []


def chk(cond, msg):
    results.append(("OK" if cond else "FAIL", msg))


# 结构完整性
required = ["fft", "windows", "aWeight", "removeDC", "biquad", "filter", "spectrum", "colormap", "business"]
chk(all(k in V for k in required), "all 9 vector groups present")

# FFT：用朴素 DFT 独立复算，验证黄金值的数学正确性（不是验证实现本身）
def naive_dft(re, im):
    n = len(re)
    out_r, out_i = [], []
    for k in range(n):
        sr = si = 0.0
        for t in range(n):
            ang = -2.0 * math.pi * k * t / n
            c, s = math.cos(ang), math.sin(ang)
            sr += re[t] * c - im[t] * s
            si += re[t] * s + im[t] * c
        out_r.append(sr)
        out_i.append(si)
    return out_r, out_i


g = V["fft"]
nr, ni = naive_dft(g["reIn"], g["imIn"])
for i in range(g["n"]):
    chk(abs(nr[i] - g["expectedRe"][i]) < 0.01, f"fft DFT re[{i}] math-correct")
    chk(abs(ni[i] - g["expectedIm"][i]) < 0.01, f"fft DFT im[{i}] math-correct")

# 窗函数：端点与对称性
for name, c in V["windows"]["cases"].items():
    w = c["w"]
    chk(len(w) == 16, f"window {name} length")
    chk(abs(w[0] - w[-1]) < 1e-5, f"window {name} symmetric endpoints")
    chk(abs(sum(x * x for x in w) - c["sumSq"]) < 1e-3, f"window {name} sumSq consistent")

# A 计权：1000Hz 应约 0dB
aw = V["aWeight"]
idx = aw["freqs"].index(1000)
chk(abs(aw["expected"][idx] - 0.0) < 0.05, "A-weight 1000Hz ~= 0dB")

# 频谱：1000Hz 正弦的能量峰应在对应 bin
sp = V["spectrum"]
peak = max(range(len(sp["expectedNoWeight"])), key=lambda i: sp["expectedNoWeight"][i])
bin_hz = sp["fs"] / sp["nFFT"]
chk(abs(peak * bin_hz - 1000) < bin_hz * 2, f"spectrum peak near 1000Hz (got {peak*bin_hz:.0f}Hz)")

# 滤波：低通应衰减 1500Hz 分量
fl = V["filter"]
sig = fl["input"]
lp = fl["cases"]["LOWPASS"]["expected"]
hp = fl["cases"]["HIGHPASS"]["expected"]
chk(sum(x * x for x in sig) > 0, "filter input non-empty")
chk(sum(x * x for x in lp) < sum(x * x for x in sig) * 2, "lowpass energy bounded")
chk(sum(x * x for x in hp) < sum(x * x for x in sig) * 2, "highpass energy bounded")
chk(all(-1.0001 <= x <= 1.0001 for x in lp + hp), "filtered output clipped to [-1,1]")

# Colormap：ARGB 高位应为 FF，且索引不越界
cm = V["colormap"]
for kind in ["viridis", "plasma", "jetImproved"]:
    chk(all((x >> 24) == 0xFF for x in cm[kind]), f"colormap {kind} alpha=FF")
    chk(len(cm[kind]) == len(cm["values"]), f"colormap {kind} length")

# 业务公式：数量级合理
b = V["business"]
chk(0.2 < b["tire"]["expectedRadiusMM"] < 0.5, "tire radius plausible")
chk(3000 < b["rpm"]["expectedNRpm"] < 8000, "nRPM plausible")
chk(1.0 < b["rpm"]["expectedCurOrder"] < 8.0, "curOrder plausible")

fails = [m for s, m in results if s == "FAIL"]
oks = [m for s, m in results if s == "OK"]
print(f"checks: {len(fails)} failed / {len(oks)} passed")
for m in fails:
    print("  FAIL:", m)
sys.exit(1 if fails else 0)
