#pragma once
using std::max;
using std::min;
#include <gdiplus.h>
#include <cmath>
#include <memory>
#include <list>
#include <wincrypt.h>
namespace gd = Gdiplus;
using Ink = unsigned;
constexpr Ink text = 0x20312f, muted = 0x647670, green = 0x236f60, rail = 0xf5f7f5, line = 0xdee6e1,
              highlight = 0xdeece6, white = 0xffffff, well = 0xf1f4f2;
inline gd::Color rgb(Ink col) { return gd::Color(0xff000000u | col); }
struct Picture {
    winrt::com_ptr<IStream> stream;
    std::unique_ptr<gd::Bitmap> image;
    void reset() {
        image.reset();
        stream = nullptr;
    }
    void decode(const vector<uint8_t> &bytes) {
        reset();
        if (bytes.empty())
            return;
        stream.attach(SHCreateMemStream(bytes.data(), UINT(bytes.size())));
        if (stream)
            image.reset(gd::Bitmap::FromStream(stream.get()));
        if (!image || image->GetLastStatus() != gd::Ok || !image->GetWidth() || !image->GetHeight())
            reset();
    }
};

struct Covers {
    struct Entry {
        int key;
        Picture pic;
    };
    std::list<Entry> cache;
    gd::Bitmap *get(int key, const Book &b) {
        for (auto it = cache.begin(); it != cache.end(); ++it)
            if (it->key == key) {
                cache.splice(cache.begin(), cache, it);
                return cache.front().pic.image.get();
            }
        if (cache.size() >= 24)
            cache.pop_back();
        auto &entry = cache.emplace_front();
        entry.key = key;
        auto &pic = entry.pic;
        if (b.cover.empty() &&
            (b.file.stem() == L"Hills" || b.file.stem() == L"Space" || b.file.stem() == L"Sea")) {
            pic.image.reset(gd::Bitmap::FromFile(fs::path(b.file).replace_extension(L".jpg").c_str()));
        } else if (b.cover.size() < 1024 * 1024 && (b.cover.rfind(L"data:image/jpeg;base64,", 0) == 0 ||
                                                    b.cover.rfind(L"data:image/png;base64,", 0) == 0)) {
            const wchar_t *data = b.cover.c_str() + b.cover.find(L',') + 1;
            DWORD count = DWORD(b.cover.size());
            vector<uint8_t> bytes(count);
            if (CryptStringToBinaryW(data, 0, CRYPT_STRING_BASE64, bytes.data(), &count, nullptr,
                                     nullptr)) {
                bytes.resize(count);
                pic.decode(bytes);
            }
        }
        if (pic.image && (pic.image->GetLastStatus() != gd::Ok || pic.image->GetWidth() > 1024 ||
                          pic.image->GetHeight() > 1024))
            pic.reset();
        return pic.image.get();
    }
};
struct Paint {
    gd::Graphics g;
    Paint(HDC dc, float dpi) : g(dc) {
        g.ScaleTransform(dpi, dpi);
        g.SetSmoothingMode(gd::SmoothingModeAntiAlias);
        g.SetInterpolationMode(gd::InterpolationModeHighQualityBicubic);
        g.SetTextRenderingHint(gd::TextRenderingHintAntiAliasGridFit);
    }
    void shape(gd::GraphicsPath &path, int x, int y, int w, int h, int r) {
        int d = 2 * r;
        path.AddArc(x, y, d, d, 180, 90);
        path.AddArc(x + w - d, y, d, d, 270, 90);
        path.AddArc(x + w - d, y + h - d, d, d, 0, 90);
        path.AddArc(x, y + h - d, d, d, 90, 90);
        path.CloseFigure();
    }
    void box(int x, int y, int w, int h, Ink col, int r = 0) {
        if (w <= 0 || h <= 0)
            return;
        gd::SolidBrush b(rgb(col));
        if (!r)
            g.FillRectangle(&b, x, y, w, h);
        else {
            gd::GraphicsPath path;
            shape(path, x, y, w, h, r);
            g.FillPath(&b, &path);
        }
    }
    int headingWidth(const S &name) {
        gd::Font font(L"Segoe UI", 24.f, gd::FontStyleBold, gd::UnitPixel);
        gd::RectF bounds;
        g.MeasureString(name.c_str(), -1, &font, gd::PointF(0, 0), &bounds);
        return int(ceil(bounds.Width)) + 10;
    }
    void label(int x, int y, int width, int height, const S &s, int size = 14, Ink ink = text,
               bool bold = false, int align = 0, const wchar_t *face = L"Segoe UI") {
        if (width <= 0 || s.empty())
            return;
        gd::Font f(face, float(size), bold ? gd::FontStyleBold : gd::FontStyleRegular, gd::UnitPixel);
        gd::SolidBrush brush(rgb(ink));
        gd::StringFormat format(gd::StringFormatFlagsNoWrap);
        format.SetLineAlignment(gd::StringAlignmentCenter);
        format.SetAlignment(gd::StringAlignment(align));
        format.SetTrimming(gd::StringTrimmingEllipsisCharacter);
        g.DrawString(s.c_str(), -1, &f, gd::RectF(float(x), float(y), float(width), float(height)),
                     &format, &brush);
    }
    void glyph(int x, int y, int w, int h, const S &s, int pt = 16, Ink col = green) {
        label(x, y, w, h, s, pt, col, false, 1, L"Segoe MDL2 Assets");
    }
    void folder(int x, int y, Ink col) {
        box(x, y, 8, 6, col, 2);
        box(x, y + 2, 17, 12, col, 2);
        box(x + 1, y + 4, 15, 1, 0xdde9ea);
    }
    // Same landscape and palette as the cross-platform library. Render into
    // the available space so the sun stays round at every aspect ratio.
    void hills(int x, int y, int w, int h) {
        auto state = g.Save();
        gd::GraphicsPath path;
        shape(path, x, y, w, h, 15);
        g.SetClip(&path, gd::CombineModeIntersect);
        gd::LinearGradientBrush sky(gd::Point(x, y), gd::Point(x, y + h), rgb(0xdaeae4), rgb(0xfff1d8));
        sky.SetWrapMode(gd::WrapModeTileFlipXY);
        g.FillRectangle(&sky, x - 1, y - 1, w + 2, h + 2);
        gd::SolidBrush sun(rgb(0xed996a));
        g.FillEllipse(&sun, x + w * 77 / 100 - 21, y + 54, 42, 42);
        Ink colors[] = {0xceded2, 0xb4cfc4, 0x90afa6, 0x648e88, 0x416f69, 0x254e4c};
        for (int i = 0; i < 6; i++) {
            vector<gd::PointF> ridge;
            ridge.emplace_back(float(x), float(y + h));
            for (int k = 0; k <= w; k++) {
                double t = double(k) / w;
                double v = .534 + i * .103 + .099 * sin(t * 12.6 + i * 2.2) +
                           .04 * cos(t * 24 - i * .8) + .021 * sin(t * 56 + i) +
                           .009 * cos(t * 225 - i) + .005 * sin(t * 1350 + i * 2) -
                           (t - .7) * (t - .7) * (1.3 + i * .6);
                double trees =
                    i < 3 || k % 2 ? 0 : (1 + pow(fabs(sin(k * 83.1 + i)), 5) * 4) * (i - 2) * 1.25;
                ridge.emplace_back(float(x + k), float(y + h * v - trees));
            }
            ridge.emplace_back(float(x + w), float(y + h));
            gd::SolidBrush fill(rgb(colors[i]));
            g.FillPolygon(&fill, ridge.data(), int(ridge.size()));
        }
        gd::Pen pen(rgb(0x456960), 1.2f);
        for (int i = 0; i < 4; i++) {
            int a = x + w * 62 / 100 + i * 17, b = y + 46 + (i == 0 ? 12 : i % 2 * 6);
            g.DrawBezier(&pen, a - 5, b - 2, a, b - 1, a, b + 1, a, b + 2);
            g.DrawBezier(&pen, a, b + 2, a, b + 1, a, b - 2, a + 5, b - 3);
        }
        gd::LinearGradientBrush fog(gd::Point(x, y), gd::Point(x + w, y), rgb(0xedf3ec),
                                    gd::Color(0, 237, 243, 236));
        gd::Color stops[] = {rgb(0xedf3ec), rgb(0xedf3ec), gd::Color(235, 237, 243, 236),
                             gd::Color(0, 237, 243, 236), gd::Color(0, 237, 243, 236)};
        float positions[] = {0, .22f, .4f, .7f, 1};
        fog.SetInterpolationColors(stops, positions, 5);
        fog.SetWrapMode(gd::WrapModeTileFlipXY);
        g.FillRectangle(&fog, x - 1, y - 1, w + 2, h + 2);
        g.Restore(state);
    }
};
