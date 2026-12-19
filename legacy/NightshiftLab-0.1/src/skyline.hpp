#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <vector>

namespace lab {
namespace dusk {
using Pixel = std::uint32_t;
constexpr int width = 450, height = 90;

inline Pixel mix(Pixel a, Pixel b, int amount) {
    const auto channel = [&](int shift) {
        const int x = (a >> shift) & 255, y = (b >> shift) & 255;
        return static_cast<Pixel>(x + (y - x) * amount / 256) << shift;
    };
    return channel(16) | channel(8) | channel(0);
}

inline std::vector<Pixel> panorama(int site) {
    std::vector<Pixel> pixels(width * height);
    std::uint32_t seed = 833;
    auto random = [&](int n) {
        seed = 1664525u * seed + 1013904223u;
        return static_cast<int>((seed >> 8) % static_cast<unsigned>(n));
    };
    auto box = [&](int x, int y, int w, int h, Pixel c) {
        const int a = (std::max)(0, x), b = (std::min)(width, x + w);
        if (a >= b) return;
        for (int j = (std::max)(0, y); j < (std::min)(height, y + h); ++j)
            std::fill(pixels.data() + j * width + a, pixels.data() + j * width + b, c);
    };
    auto segment = [&](int x, int y, int dx, int dy, Pixel c) {
        int n = (std::max)(1, (std::max)(std::abs(dx), std::abs(dy)));
        for (int i = 0; i <= n; ++i) box(x + i * dx / n, y + i * dy / n, 1, 1, c);
    };

    // Atmospheric bands and the striped disc above the bay.
    for (int y = 0; y < 64; ++y) {
        Pixel sky = y < 38 ? mix(0x291e60, 0xd25291, y * 256 / 38)
                           : mix(0xd25291, 0xffac78, (y - 38) * 10);
        for (int x = 138; x < width; ++x) {
            const int d = (x - 301) * (x - 301) + (y - 40) * (y - 40);
            pixels[y * width + x] = mix(sky, 0xff8063, (std::max)(0, 170 - d / 33));
        }
    }
    for (int i = 0; i < 53; ++i) box(200 + random(250), random(23), 1, 1, 0xbb83bc);
    for (int y = 11; y < 64; ++y) {
        if (y == 34 || y == 39 || y == 44 || y == 45 || y == 50 || y == 51 || y >= 56) continue;
        int r = static_cast<int>(std::sqrt(29 * 29 - (y - 40) * (y - 40)));
        box(301 - r, y, 2 * r + 1, 1, mix(0xffedac, 0xff7063, (y - 11) * 5));
    }
    for (int i = 0; i < 15; ++i) {
        int x = 175 + random(270), y = 17 + random(29);
        Pixel c = y < 30 ? 0xb85998 : 0xea7094;
        box(x, y, 8 + random(22), 1, c);
        box(x + 4, y - 1, 3 + random(10), 1, c);
    }

    // Art deco towers and water reflections.
    for (int x = 160; x < width; x += 5) {
        int y = 49 + random(10);
        box(x, y, 4 + random(6), 64 - y, 0x96528e);
        box(x + 1, y - 2, 2, 2, 0x96528e);
    }
    auto tower = [&](int x, int y, int w) {
        box(x, y, w, 64 - y, 0x422f69);
        box(x, y, w / 3, 64 - y, 0x613570);
        box(x + 2, y - 2, w - 4, 2, 0x533373);
        if (y < 41) {
            box(x + w / 2, y - 8, 1, 7, 0x422f69);
            box(x + w / 2, y - 9, 1, 1, 0xffb490);
            box(x, y, w, 1, 0xf678b3);
        }
        for (int j = y + 3; j < 62; j += 3)
            for (int i = x + 1; i < x + w - 1; i += 3)
                if (random(3)) box(i, j, 2, 1, random(3) ? 0xc366a7 : 0xffb983);
    };
    tower(219, 44, 13); tower(238, 36, 10); tower(251, 27, 11); tower(259, 44, 9);
    tower(268, 48, 9); tower(283, 52, 7); tower(319, 46, 10); tower(330, 32, 13);
    tower(347, 39, 9); tower(404, 37, 13); tower(418, 47, 11);
    for (int x = 170; x < width; x += 3) {
        int y = 56 + random(6);
        box(x, y, 4, 64 - y, 0x2d2553);
        box(x, 62, 1 + random(2), 1, random(3) ? 0xff9c91 : 0xae73ba);
    }
    box(140, 64, 310, 26, 0x332656);
    for (int i = 0; i < 180; ++i)
        box(190 + random(250), 64 + random(13), 1 + random(11), 1, random(4) ? 0x643779 : 0xb75f9e);
    for (int i = 0; i < 36; ++i)
        box(286 + random(21), 64 + random(11), 3 + random(10), 1, random(2) ? 0xff9489 : 0xcf618d);

    constexpr Pixel ink = 0x130f27;
    box(145, 75, 305, 15, ink);
    box(145, 78, 305, 12, 0x241933);
    for (int i = 0; i < 67; ++i) box(190 + random(260), 78 + random(12), random(14), 1, ink);
    for (int x = 195; x < 340; x += 15) box(x, 68, 2, 8, ink);
    box(195, 69, 150, 1, ink);
    box(195, 72, 150, 1, ink);

    // Utility poles, slack lines and insulators.
    for (int x : {338, 424}) {
        int y = x == 338 ? 25 : 10;
        box(x, y, 2, 76 - y, ink);
        for (int j : {y + 3, y + 7}) {
            box(x - 5, j, 12, 1, ink);
            for (int k : {-4, 4}) box(x + k, j - 1, 1, 2, ink);
        }
    }
    for (int x = 0; x < 112; ++x) {
        int y = 27 - 15 * x / 86 + x * (86 - x) / 210;
        box(338 + x, y, 1, 1, ink);
        box(338 + x, y + 4, 1, 1, ink);

    }

    // Garage, repair shop or industrial warehouse.
    const int left = 353 - site * 13, top = 49 - site * 7;
    const Pixel neon = site == 0 ? 0xff6090 : site == 1 ? 0x58eccd : 0xada0ff;
    box(left, top, 433 - left, 78 - top, 0x36203e);
    box(left, top, 10, 78 - top, 0x1e132e);
    box(left - 3, top - 4, 439 - left, 6, ink);
    box(left - 3, top - 4, 439 - left, 1, 0xab5588);
    box(407, top - 11, 12, 7, ink);
    box(409, top - 10, 8, 1, 0x553251);
    box(364, top - 8, 3, 5, ink);
    for (int x = left + 10; x < 433; x += 5) box(x, top + 2, 1, 75 - top, 0x291832);
    box(left + 8, top + 2, 420 - left, 2, 0x732f5a);
    box(left + 9, top + 2, 418 - left, 1, neon);
    for (int k = 0; k <= site; ++k) {
        const int x = left + 12 + k * 23;
        box(x, top + 6, 22, 72 - top, ink);
        box(x + 2, top + 7, 18, 68 - top, 0x4e3055);
        for (int j = top + 8; j < 75; j += 3) box(x + 2, j, 18, 1, 0x241733);
        box(x + 2, 72, 18, 4, 0xa43d67);
        box(x + 2, 75, 18, 1, 0xffaf7f);
        for (int j = 0; j < 10; ++j)
            box(x + 2 + random(13), 78 + random(12), 3 + random(8), 1, mix(ink, neon, 38 + random(48)));
    }
    box(409, 57, 13, 21, ink);
    box(411, 59, 9, 8, 0xff9876);
    box(415, 59, 1, 8, ink);
    box(411, 63, 9, 1, ink);
    box(418, 70, 1, 1, neon);
    if (site == 0) {
        box(391, 59, 14, 11, ink);
        box(392, 60, 12, 9, 0x9c4560);
        for (int j = 0; j < 3; ++j) segment(391, 62 + j * 3, 13, -2, ink);
        box(350, 69, 9, 10, ink);
        box(351, 70, 7, 1, 0x8e4764);
    }

    auto palm = [&](int x, int y, int bend, int size) {
        for (int j = y; j < 80; ++j) {
            int dx = bend * (j - y) * (j - y) / ((80 - y) * (80 - y));
            box(x + dx, j, 2 + (j - y) / 18, 1, ink);
        }
        for (int side : {-1, 1}) for (int branch = 0; branch < 4; ++branch) {
            int len = size * (branch == 0 ? 6 : branch == 1 ? 10 : branch == 2 ? 9 : 5) / 10;
            int rise = size * (15 - branch * 5 + random(4)) / 10;
            for (int i = 0; i <= len; ++i) {
                int px = x + side * i;
                int py = y - rise * i / len + size * i * i * 7 / (10 * len * len);
                int depth = 1 + (len - i) / 4 + random(3);
                box(px, py, 1, 1 + depth / 2, ink);
                segment(px, py, -side, depth, ink);
            }
        }
    };
    palm(239, 40, -8, 15);
    palm(211, 24, 12, 24);
    palm(442, 25, -11, 22);
    for (int x = 150; x < width; ++x) {
        if (x > 248 && x < 431) continue;
        int h = random(7) + 2;
        box(x, 80 - h, 1, h + 10, ink);
    }

    for (int y = 0; y < height; ++y) for (int x = 0; x < width; ++x) {
        int t = std::clamp((x - 145) * 256 / 100, 0, 256);
        t = t * t * (768 - 2 * t) / 65536;
        auto& p = pixels[y * width + x];
        p = 0xff000000u | mix(0x100e20, p, t);
    }
    return pixels;
}
} // namespace dusk

inline void drawSkyline(Gdiplus::Graphics& g, int site) {
    static std::vector<dusk::Pixel> views[] = {
        dusk::panorama(0), dusk::panorama(1), dusk::panorama(2)
    };
    auto& pixels = views[std::clamp(site, 0, 2)];
    // GDI+ borrows this buffer for the lifetime of the read-only bitmap.
    Gdiplus::Bitmap bitmap(dusk::width, dusk::height, dusk::width * 4, PixelFormat32bppPARGB,
        reinterpret_cast<BYTE*>(pixels.data()));
    const auto state = g.Save();
    g.SetInterpolationMode(Gdiplus::InterpolationModeNearestNeighbor);
    g.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHalf);
    g.DrawImage(&bitmap, Gdiplus::Rect(0, 0, 900, 180), 0, 0, dusk::width, dusk::height, Gdiplus::UnitPixel);
    g.Restore(state);
}
} // namespace lab
