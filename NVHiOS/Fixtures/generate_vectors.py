#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
NVHCore 黄金测试向量生成器（独立参考实现）。

重要：本文件从算法定义独立实现，不 import 也不复制 Swift 源码，
用于交叉验证 Swift 翻译是否与原始 Kotlin 数值语义一致。

Kotlin 语义要点：
  - Float 运算逐步舍入到 float32（用 r() 模拟）
  - cos/sin/sqrt/log10 对 Double 入参返回 Double，结果再转 float32
  - FloatArray.sum() 以 Float 累加；FloatArray.average() 以 Double 累加
"""
import json
import math
import struct
from pathlib import Path

HERE = Path(__file__).resolve().parent


def r(x):
    """舍入到 IEEE754 float32"""
    return struct.unpack("<f", struct.pack("<f", float(x)))[0]


def fsum(xs):
    """模拟 FloatArray.sum()：Float 累加"""
    s = r(0)
    for x in xs:
        s = r(s + r(x))
    return s


def faverage(xs):
    """模拟 FloatArray.average()：Double 累加"""
    s = 0.0
    for x in xs:
        s += float(x)
    return s / len(xs)


# ---------------- FFT Plan ----------------

class FFTPlan:
    def __init__(self, n):
        self.n = n
        bitrev = [0] * n
        j = 0
        for i in range(n):
            bitrev[i] = j
            m = n >> 1
            while m >= 1 and j >= m:
                j -= m
                m >>= 1
            j += m
        self.bitrev = bitrev
        cos_t, sin_t = [], []
        length = 2
        while length <= n:
            half = length // 2
            ct = [r(0)] * half
            st = [r(0)] * half
            ang = -2.0 * math.pi / length
            wr = r(math.cos(ang))
            wi = r(math.sin(ang))
            w_re, w_im = r(1), r(0)
            for k in range(half):
                ct[k] = w_re
                st[k] = w_im
                tmp = r(r(w_re * wr) - r(w_im * wi))
                w_im = r(r(w_re * wi) + r(w_im * wr))
                w_re = tmp
            cos_t.append(ct)
            sin_t.append(st)
            length <<= 1
        self.cos_t = cos_t
        self.sin_t = sin_t

    def execute(self, re, im):
        n = self.n
        assert len(re) == len(im) == n
        for i in range(n):
            j = self.bitrev[i]
            if i < j:
                re[i], re[j] = re[j], re[i]
                im[i], im[j] = im[j], im[i]
        length = 2
        stage = 0
        while length <= n:
            ct, st = self.cos_t[stage], self.sin_t[stage]
            half = length // 2
            i = 0
            while i < n:
                for k in range(half):
                    uR, uI = re[i + k], im[i + k]
                    vR = r(r(re[i + k + half] * ct[k]) - r(im[i + k + half] * st[k]))
                    vI = r(r(re[i + k + half] * st[k]) + r(im[i + k + half] * ct[k]))
                    re[i + k] = r(uR + vR)
                    im[i + k] = r(uI + vI)
                    re[i + k + half] = r(uR - vR)
                    im[i + k + half] = r(uI - vI)
                i += length
            length <<= 1
            stage += 1


# ---------------- Engine ----------------

WINDOWS = ["HANNING", "FLAT_TOP", "KAISER", "BLACKMAN_HARRIS"]


def build_window(n, kind):
    w = [r(0)] * n
    if kind == "HANNING":
        for i in range(n):
            t = 2.0 * math.pi * i / (n - 1)
            w[i] = r(0.5 * (1.0 - math.cos(t)))
    elif kind == "FLAT_TOP":
        a0, a1, a2, a3, a4 = [r(x) for x in (0.21557895, 0.41663158, 0.27726316, 0.08357895, 0.00694737)]
        for i in range(n):
            t = 2.0 * math.pi * i / (n - 1)
            w[i] = r(a0 - a1 * math.cos(t) + a2 * math.cos(2 * t) - a3 * math.cos(3 * t) + a4 * math.cos(4 * t))
    elif kind == "KAISER":
        beta = 7.0
        i0b = bessel_i0(beta)
        for i in range(n):
            ratio = 2.0 * i / (n - 1) - 1.0
            w[i] = r(bessel_i0(beta * math.sqrt(1.0 - ratio * ratio)) / i0b)
    elif kind == "BLACKMAN_HARRIS":
        for i in range(n):
            t = 2.0 * math.pi * i / (n - 1)
            w[i] = r(0.35875 - 0.48829 * math.cos(t) + 0.14128 * math.cos(2 * t) - 0.01168 * math.cos(3 * t))
    s = fsum(w)
    sq = fsum([r(x * x) for x in w])
    return w, s, sq


def bessel_i0(x):
    total = 1.0
    term = 1.0
    hx = x / 2.0
    for k in range(1, 21):
        term *= (hx / k) ** 2
        total += term
        if term < 1e-12:
            break
    return total


def a_weight(f):
    f = r(f)
    if f < 15:
        return r(-60)
    f2 = r(f * f)
    f4 = r(f2 * f2)
    c12194 = r(math.pow(12194.0, 2))
    c20_6 = r(math.pow(20.6, 2))
    c107_7 = r(math.pow(107.7, 2))
    c737_9 = r(math.pow(737.9, 2))
    a = r(c12194 * f4)
    b0 = r(f2 + c20_6)
    b1 = r(math.sqrt(r(r(f2 + c107_7) * r(f2 + c737_9))))
    b2 = r(f2 + c12194)
    ra = r(a / r(r(b0 * b1) * b2))
    ra = max(ra, r(1e-10))
    return r(r(20 * r(math.log10(ra))) + 2)


def compute_spectrum(frame, window, s1, fs, n_bins, apply_a, plan):
    n = len(frame)
    re = [r(r(frame[i]) * r(window[i])) for i in range(n)]
    im = [r(0)] * n
    plan.execute(re, im)
    out = []
    for c in range(n_bins):
        f = r(c * r(r(fs) / r(n)))
        s = r(1) if (c == 0 or c == n // 2) else r(2)
        mag = r(r(s * r(math.sqrt(r(r(re[c] * re[c]) + r(im[c] * im[c]))))) / r(s1))
        mag = max(mag, r(1e-12))
        db = r(20 * r(math.log10(mag)))
        out.append(r(db + a_weight(f)) if apply_a else db)
    return out


def remove_dc(signal):
    mean = r(faverage(signal))
    return [r(r(x) - mean) for x in signal]


def biquad(x, b0, b1, b2, a1, a2):
    n = len(x)
    y = [r(0)] * n
    if n >= 1:
        y[0] = r(b0 * x[0])
    if n >= 2:
        y[1] = r(r(r(b0 * x[1]) + r(b1 * x[0])) - r(a1 * y[0]))
    for i in range(2, n):
        y[i] = r(r(r(r(b0 * x[i]) + r(b1 * x[i - 1])) + r(b2 * x[i - 2])) - r(r(a1 * y[i - 1]) + r(a2 * y[i - 2])))
    return y


FILTERS = ["NONE", "LOWPASS", "HIGHPASS", "BANDPASS"]


def apply_filter(signal, fs, kind, cutoff1, cutoff2):
    if kind == "NONE":
        return [r(x) for x in signal]
    hi = r(r(fs) * r(0.45))
    fc = r(min(max(r(cutoff1), r(20)), hi))
    norm = r(r(r(2 * r(math.pi)) * fc) / r(fs))
    qs = [r(x) for x in (0.5176, 0.7071, 1.9319)]
    out = [r(x) for x in signal]
    if kind in ("LOWPASS", "HIGHPASS"):
        for q in qs:
            w0 = r(math.tan(r(norm / 2)))
            w0sq = r(w0 * w0)
            a0 = r(r(r(1) + r(w0 / q)) + w0sq)
            a1 = r(r(2 * r(w0sq - 1)) / a0)
            a2 = r(r(1 - r(w0 / q)) + w0sq) / a0
            a2 = r(a2)
            if kind == "LOWPASS":
                b0 = r(w0sq / a0)
                out = biquad(out, b0, r(2 * b0), b0, a1, a2)
            else:
                b0 = r(1 / a0)
                out = biquad(out, b0, r(-2 * b0), b0, a1, a2)
    else:
        fc2 = r(min(max(r(cutoff2), r(20)), hi))
        tmp = [r(x) for x in signal]
        for q in qs:
            w0 = r(math.tan(r(r(math.pi) * fc2) / r(fs)))
            w0sq = r(w0 * w0)
            a0 = r(r(r(1) + r(w0 / q)) + w0sq)
            b0 = r(w0sq / a0)
            a1 = r(r(2 * r(w0sq - 1)) / a0)
            a2 = r(r(1 - r(w0 / q)) + w0sq) / a0
            a2 = r(a2)
            tmp = biquad(tmp, b0, r(2 * b0), b0, a1, a2)
        for q in qs:
            w0 = r(math.tan(r(r(math.pi) * fc) / r(fs)))
            w0sq = r(w0 * w0)
            a0 = r(r(r(1) + r(w0 / q)) + w0sq)
            b0 = r(1 / a0)
            a1 = r(r(2 * r(w0sq - 1)) / a0)
            a2 = r(r(1 - r(w0 / q)) + w0sq) / a0
            a2 = r(a2)
            tmp = biquad(tmp, b0, r(-2 * b0), b0, a1, a2)
        out = tmp
    in_sq = fsum([r(r(x) * r(x)) for x in signal])
    rms_in = r(math.sqrt(r(in_sq / r(len(signal)))))
    out_sq = fsum([r(r(x) * r(x)) for x in out])
    rms_out = r(math.sqrt(r(out_sq / r(len(out)))))
    gain = r(min(max(r(rms_in / rms_out), r(0.5)), r(3))) if rms_out > r(1e-6) else r(1)
    return [r(min(max(r(x * gain), r(-1)), r(1))) for x in out]


# ---------------- Colormap（从原 Kotlin 数据读取，避免手抄） ----------------

def load_colormap_arrays():
    src = Path("C:/Users/UserX/Desktop/新建 文本文档.txt").read_text(encoding="utf-8")
    import re
    def grab(name):
        m = re.search(r"val " + name + r" = intArrayOf\((.*?)\)", src, re.S)
        return [int(x) for x in re.findall(r"-?\d+", m.group(1))]
    return grab("VIRIDIS_R"), grab("VIRIDIS_G"), grab("VIRIDIS_B")


VR, VG, VB = load_colormap_arrays()


def viridis(v):
    idx = int(r(max(min(r(v), r(1)), r(0))) * r(len(VR) - 1))
    return (0xFF << 24) | (VR[idx] << 16) | (VG[idx] << 8) | VB[idx]


def plasma(v):
    t = r(max(min(r(v), r(1)), r(0)))
    rv = r(0.05 + t * 2.2) if t < 0.25 else (r(0.6 + (t - 0.25) * 2.4) if t < 0.5 else 1.0)
    gv = 0.0 if t < 0.1 else (r((t - 0.1) / 0.35 * 0.3) if t < 0.45 else (r(0.3 + (t - 0.45) / 0.3 * 0.5) if t < 0.75 else r(0.8 + (t - 0.75) / 0.25 * 0.2)))
    bv = r(0.5 + t / 0.15 * 0.5) if t < 0.15 else (1.0 if t < 0.4 else (r(1.0 - (t - 0.4) / 0.3 * 0.8) if t < 0.7 else r(0.2 - (t - 0.7) / 0.3 * 0.2)))
    return argb(rv, gv, bv)


def jet(v):
    tg = r(math.pow(r(max(min(r(v), r(1)), r(0))), r(0.85)))
    rv = 0.0 if tg < 0.35 else (r((tg - 0.35) / 0.31) if tg < 0.66 else (1.0 if tg < 0.89 else r(1 - (tg - 0.89) / 0.11 * 0.5)))
    gv = 0.0 if tg < 0.125 else (r((tg - 0.125) / 0.25) if tg < 0.375 else (1.0 if tg < 0.64 else (r(1 - (tg - 0.64) / 0.27) if tg < 0.91 else 0.0)))
    bv = r(0.5 + tg / 0.11 * 0.5) if tg < 0.11 else (1.0 if tg < 0.34 else (r(1 - (tg - 0.34) / 0.31) if tg < 0.65 else 0.0))
    return argb(rv, gv, bv)


def argb(rv, gv, bv):
    ri = min(max(int(r(rv * 255)), 0), 255)
    gi = min(max(int(r(gv * 255)), 0), 255)
    bi = min(max(int(r(bv * 255)), 0), 255)
    return (0xFF << 24) | (ri << 16) | (gi << 8) | bi


# ---------------- 生成 ----------------

def main():
    vectors = {}

    # FFT：固定实数/虚数输入
    n = 16
    re_in = [r((i * 7 - 3) / 13.0) for i in range(n)]
    im_in = [r((i * 5 - 11) / 17.0) for i in range(n)]
    plan = FFTPlan(n)
    re_o, im_o = list(re_in), list(im_in)
    plan.execute(re_o, im_o)
    vectors["fft"] = {
        "n": n,
        "reIn": re_in, "imIn": im_in,
        "expectedRe": re_o, "expectedIm": im_o,
        "bitrev": plan.bitrev
    }

    # 窗函数
    wins = {}
    for w in WINDOWS:
        ww, s, sq = build_window(16, w)
        wins[w] = {"w": ww, "sum": s, "sumSq": sq}
    vectors["windows"] = {"nFFT": 16, "cases": wins}

    # A 计权
    freqs = [10, 15, 20, 31.5, 50, 100, 250, 500, 1000, 2000, 4000, 8000, 12000, 20000]
    vectors["aWeight"] = {"freqs": freqs, "expected": [a_weight(f) for f in freqs]}

    # 去 DC
    sig = [r(1.0 + 0.5 * math.sin(i * 0.7)) for i in range(32)]
    dc = remove_dc(sig)
    vectors["removeDC"] = {"input": sig, "expected": dc}

    # biquad 单级
    x = [r(math.sin(i * 0.3)) for i in range(24)]
    bq = biquad(x, r(0.2), r(0.4), r(0.2), r(-0.5), r(0.15))
    vectors["biquad"] = {
        "input": x,
        "coeffs": {"b0": r(0.2), "b1": r(0.4), "b2": r(0.2), "a1": r(-0.5), "a2": r(0.15)},
        "expected": bq
    }

    # 滤波
    fs = 8000
    filt_sig = [r(0.6 * math.sin(2 * math.pi * 200 * i / fs) + 0.3 * math.sin(2 * math.pi * 1500 * i / fs)) for i in range(128)]
    filts = {}
    for kind, c1, c2 in (("LOWPASS", 600, 0), ("HIGHPASS", 600, 0), ("BANDPASS", 400, 1200)):
        filts[kind] = {"cutoff1": c1, "cutoff2": c2, "expected": apply_filter(filt_sig, fs, kind, c1, c2)}
    vectors["filter"] = {"fs": fs, "input": filt_sig, "cases": filts}

    # 频谱（端到端：窗 + FFT + dB + A计权）
    nf = 64
    frame = [r(0.5 * math.sin(2 * math.pi * 1000 * i / 8000)) for i in range(nf)]
    ww, s1, _ = build_window(nf, "HANNING")
    sp_plan = FFTPlan(nf)
    sp_no = compute_spectrum(frame, ww, s1, 8000, 32, False, sp_plan)
    sp_a = compute_spectrum(frame, ww, s1, 8000, 32, True, sp_plan)
    vectors["spectrum"] = {
        "fs": 8000, "nFFT": nf, "nBins": 32,
        "frame": frame, "window": ww, "s1": s1,
        "expectedNoWeight": sp_no, "expectedAWeight": sp_a
    }

    # Colormap
    vals = [0.0, 0.1, 0.25, 0.5, 0.75, 0.9, 1.0]
    vectors["colormap"] = {
        "values": vals,
        "viridis": [viridis(v) for v in vals],
        "plasma": [plasma(v) for v in vals],
        "jetImproved": [jet(v) for v in vals]
    }

    # 业务公式
    vectors["business"] = {
        "tire": {"width": 205.0, "ratio": 55.0, "rim": 16.0, "expectedRadiusMM": None},
        "rpm": {"speed": 60.0, "ratio": 11.38, "radius": 0.3262, "fvib": 427.0, "modDt": 0.15}
    }
    w, rr, d = 205.0, 55.0, 16.0
    ar = rr / 100.0 if rr > 1 else rr
    vectors["business"]["tire"]["expectedRadiusMM"] = r(r(r(r(w * ar * 2) + r(d * 25.4)) / 2) / 1000)
    sp, ratio2, radius2 = 60.0, 11.38, 0.3262
    n_rpm = r(r(sp * ratio2) / r(radius2 * 0.377))
    f_base = r(n_rpm / 60)
    cur_order = r(427.0 / f_base) if f_base > 0 else 0.0
    fm = r(1 / 0.15) if 0.15 > 0 else 0.0
    mod_order = r(fm / f_base) if f_base > 0 else 0.0
    vectors["business"]["rpm"].update({
        "expectedNRpm": n_rpm, "expectedFBase": f_base,
        "expectedCurOrder": cur_order, "expectedModOrder": mod_order
    })

    out = HERE / "vectors.json"
    out.write_text(json.dumps(vectors, ensure_ascii=False, indent=2), encoding="utf-8")

    # 自洽性检查
    assert len(vectors["fft"]["expectedRe"]) == n
    assert len(vectors["fft"]["expectedIm"]) == n
    assert all(len(v["w"]) == 16 for v in wins.values())
    assert len(sp_no) == 32 and len(sp_a) == 32
    assert len(VR) == 262 and len(VG) == 264 and len(VB) == 269
    print("OK vectors.json written:", out)
    print("groups:", ", ".join(vectors.keys()))
    print("size:", out.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
