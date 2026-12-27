#define NOMINMAX
#define UNICODE
#define _UNICODE
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <windowsx.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <commdlg.h>
#include <commctrl.h>
#pragma comment(                                                                                        \
    linker,                                                                                             \
    "\"/manifestdependency:type='win32' name='Microsoft.Windows.Common-Controls' version='6.0.0.0' processorArchitecture='*' publicKeyToken='6595b64144ccf1df' language='*'\"")
#include <utility>
#include <functional>
#include "catalog.h"
#include "render.h"
#include "paint.h"

struct Tab {
    fs::path path;
    S title;
    int page = 1, pages = 1, zoom = 100, x = 0, y = 0;
};
struct Hit {
    RECT area;
    std::function<void()> fire;
};
struct App {
    HWND hwnd{}, edit{};
    HFONT font{};
    HBRUSH searchBrush = CreateSolidBrush(RGB(241, 244, 242));
    fs::path dir, local, prefs;
    gd::Bitmap *logo = nullptr;
    Catalog catalog;
    Covers covers;
    Renderer renderer;
    Picture raster;
    vector<Tab> tabs;
    int active = -1, ticket = 0, w = 1024, h = 690, railWidth = 222, scroll = 0, maxScroll = 0,
        sideY = 0, maxSide = 0;
    float scale = 1;
    int wheelRemainder = 0;
    bool reading = false, zh = false, list = false, alpha = false, resizing = false, panning = false,
         loading = false;
    int prevX = 0, prevY = 0, hover = -1, scrollDrag = -1, panMaxX = 0, panMaxY = 0;
    S scope, query;
    vector<Hit> hits;
    std::set<S> collapsed, folded;

    S t(const wchar_t *cn, const wchar_t *en) const { return zh ? cn : en; }
    int px(int logical) const { return int(std::round(logical * scale)); }
    int dip(int physical) const { return int(std::round(physical / scale)); }
    void repaint() { InvalidateRect(hwnd, nullptr, FALSE); }
    void reset() {
        scroll = 0;
        hover = -1;
        repaint();
    }
    void init(HWND window) {
        hwnd = window;
        wchar_t exe[32768]{};
        GetModuleFileNameW(nullptr, exe, 32768);
        dir = fs::path(exe).parent_path();
        PWSTR folder = nullptr;
        winrt::check_hresult(SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &folder));
        local = folder;
        CoTaskMemFree(folder);
        prefs = local / L"RPDF-Native-Preview.ini";
        logo = gd::Bitmap::FromFile((dir / L"assets/icon.png").c_str());
        zh = PRIMARYLANGID(GetUserDefaultUILanguage()) == LANG_CHINESE;
        int language = GetPrivateProfileIntW(L"View", L"zh", 2, prefs.c_str());
        if (language != 2)
            zh = language == 1;
        try {
            catalog.load(local / L"studio.zhijian.rpdf.desktop", dir / L"assets", zh);
            if (language == 2 && (catalog.language == L"en" || catalog.language == L"zh"))
                zh = catalog.language == L"zh";
        } catch (...) {
            catalog = Catalog{};
            catalog.unavailable = true;
        }
        railWidth = std::clamp(
            int(GetPrivateProfileIntW(L"View", L"width", catalog.width, prefs.c_str())), 180, 420);
        list = GetPrivateProfileIntW(L"View", L"list", 0, prefs.c_str()) != 0;
        edit = CreateWindowExW(0, L"EDIT", L"", WS_CHILD | WS_VISIBLE | ES_AUTOHSCROLL, 0, 0, 0, 0, hwnd,
                               nullptr, GetModuleHandleW(nullptr), nullptr);
        SendMessageW(edit, EM_SETLIMITTEXT, 256, 0);
        setDpi(GetDpiForWindow(hwnd));
        DragAcceptFiles(hwnd, TRUE);
    }
    ~App() {
        delete logo;
        DeleteObject(font);
        DeleteObject(searchBrush);
    }
    void save(const wchar_t *key, int value) {
        WritePrivateProfileStringW(L"View", key, to_wstring(value).c_str(), prefs.c_str());
    }
    void setDpi(UINT dpi) {
        scale = dpi / 96.f;
        HFONT old = font;
        font = CreateFontW(-px(14), 0, 0, 0, FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0,
                           CLEARTYPE_QUALITY, 0, L"Segoe UI");
        SendMessageW(edit, WM_SETFONT, WPARAM(font), TRUE);
        if (old)
            DeleteObject(old);
        layout();
    }
    int railSize() const { return std::max(180, std::min(railWidth, w - 540)); }
    int searchW() const {
        return std::clamp(std::min((w - railSize()) / 4, w - railSize() - 454), 110, 242);
    }
    int searchX() const { return w - 178 - searchW(); }
    void layout() {
        RECT r{};
        GetClientRect(hwnd, &r);
        w = dip(r.right);
        h = dip(r.bottom);
        MoveWindow(edit, px(searchX() + 32), px(36), px(searchW() - 40), px(22), TRUE);
        SendMessageW(edit, EM_SETCUEBANNER, TRUE, LPARAM(zh ? L"搜索文库" : L"Search library"));
        ShowWindow(edit, reading ? SW_HIDE : SW_SHOWNA);
        repaint();
    }
    void hit(int x, int y, int a, int b, std::function<void()> fn) {
        hits.push_back({{x, y, x + a, y + b}, std::move(fn)});
    }
    int at(int x, int y) {
        for (int i = int(hits.size()) - 1; i >= 0; i--)
            if (PtInRect(&hits[i].area, {x, y}))
                return i;
        return -1;
    }
    void button(Paint &p, int x, int y, int a, int b, S name, std::function<void()> fn,
                bool primary = false, bool selected = false, bool symbol = false) {
        bool over = hover == int(hits.size());
        if (primary || selected || over)
            p.box(x, y, a, b,
                  primary    ? (over ? 0x18594c : green)
                  : selected ? highlight
                             : 0xeaf2ee,
                  std::min(10, b / 2));
        if (symbol)
            p.glyph(x, y, a, b, name, 16, primary ? white : green);
        else
            p.label(x + 3, y, a - 6, b, name, 13, primary ? white : green, true, 1);
        hit(x, y, a, b, std::move(fn));
    }
    void pick(S id) {
        scope = id;
        SetWindowTextW(edit, L"");
        reset();
    }
    void launch(fs::path path = {}) {
        auto exe = dir / L"RPDF.exe";
        if (!path.empty() && _wcsicmp(path.extension().c_str(), L".pdf") != 0)
            return;
        S command = L"\"" + exe.wstring() + L"\"";
        if (!path.empty())
            command += L" \"" + path.wstring() + L"\"";
        STARTUPINFOW info{};
        info.cb = sizeof(info);
        PROCESS_INFORMATION pi{};
        if (!CreateProcessW(exe.c_str(), command.data(), nullptr, nullptr, FALSE, 0, nullptr,
                            dir.c_str(), &info, &pi)) {
            MessageBoxW(
                hwnd,
                t(L"请将完整版 RPDF.exe 保留在同一目录。", L"Keep RPDF.exe in the same directory.")
                    .c_str(),
                L"RPDF", MB_ICONINFORMATION);
            return;
        }
        CloseHandle(pi.hThread);
        CloseHandle(pi.hProcess);
        // Keep the preview and its other open tabs available.
        ShowWindow(hwnd, SW_MINIMIZE);
    }
    void title() {
        S caption = L"RPDF Native";
        if (reading) {
            auto &a = tabs[active];
            caption += L"  ·  " + a.title + L"  [" + to_wstring(a.page) + L"/" + to_wstring(a.pages) +
                       L"]  (" + to_wstring(active + 1) + L"/" + to_wstring(tabs.size()) + L")";
            if (loading)
                caption += L" ...";
            else if (!raster.image)
                caption += L" !";
        }
        SetWindowTextW(hwnd, caption.c_str());
    }
    void request() {
        auto &a = tabs[active];
        loading = true;
        wheelRemainder = 0;
        raster.reset();
        title();
        renderer.request(hwnd, ++ticket, a.page, px(std::max(900, (w - 64) * a.zoom / 100)),
                         a.path.wstring());
        repaint();
    }
    void receive() {
        auto result = renderer.take();
        if (!result || result->ticket != ticket || !reading)
            return;
        loading = false;
        if (result->pages) {
            tabs[active].page = result->page;
            tabs[active].pages = result->pages;
            raster.decode(result->bytes);
        }
        title();
        repaint();
    }
    void home() {
        ++ticket;
        reading = false;
        loading = false;
        raster.reset();
        hover = -1;
        layout();
        title();
    }
    void activate(int i) {
        if (i < 0 || i >= int(tabs.size()))
            return;
        active = i;
        reading = true;
        hover = -1;
        SetFocus(hwnd);
        layout();
        request();
    }
    void open(fs::path path, S name, int page = 1, int pages = 1, bool show = true) {
        if (_wcsicmp(path.extension().c_str(), L".pdf") != 0 || path.wstring().find(L'"') != S::npos)
            return;
        for (int i = 0; i < int(tabs.size()); i++)
            if (_wcsicmp(tabs[i].path.c_str(), path.c_str()) == 0) {
                if (show)
                    activate(i);
                return;
            }
        tabs.push_back({path, name, page, pages});
        if (show)
            activate(int(tabs.size()) - 1);
    }
    void openBook(int i) {
        auto &b = catalog.books[i];
        open(b.file, b.title, b.page, b.pages);
    }
    void openFiles(const vector<fs::path> &files) {
        int start = int(tabs.size());
        for (auto &file : files)
            open(file, file.stem().wstring(), 1, 1, false);
        if (int(tabs.size()) > start)
            activate(start);
        else if (!files.empty())
            open(files.front(), files.front().stem().wstring());
    }
    void choose() {
        vector<wchar_t> buf(65536);
        OPENFILENAMEW dialog{};
        dialog.lStructSize = sizeof(dialog);
        dialog.hwndOwner = hwnd;
        dialog.lpstrFilter = L"PDF\0*.pdf\0\0";
        dialog.lpstrFile = buf.data();
        dialog.nMaxFile = DWORD(buf.size());
        dialog.Flags = OFN_ALLOWMULTISELECT | OFN_EXPLORER | OFN_FILEMUSTEXIST | OFN_NOCHANGEDIR;
        if (!GetOpenFileNameW(&dialog))
            return;
        fs::path first(buf.data());
        auto ptr = buf.data() + wcslen(buf.data()) + 1;
        vector<fs::path> files;
        if (!*ptr)
            files.push_back(first);
        else
            while (*ptr) {
                files.push_back(first / ptr);
                ptr += wcslen(ptr) + 1;
            }
        openFiles(files);
    }
    void closeTab(int i) {
        tabs.erase(tabs.begin() + i);
        if (tabs.empty()) {
            active = -1;
            home();
        } else
            activate(std::clamp(active - (i < active), 0, int(tabs.size()) - 1));
    }
    void turn(int delta) {
        auto &a = tabs[active];
        int page = std::clamp(a.page + delta, 1, a.pages);
        if (a.page != page) {
            a.page = page;
            a.x = a.y = 0;
            request();
        }
    }
    void zoom(int delta) {
        auto &a = tabs[active];
        a.zoom = delta ? std::clamp(a.zoom + delta, 75, 400) : 100;
        a.x = a.y = 0;
        request();
    }

    void tabMenu(int x, int y) {
        HMENU menu = CreatePopupMenu();
        for (int i = 0; i < int(tabs.size()); i++) {
            S label = to_wstring(i + 1) + L"    " + tabs[i].title;
            AppendMenuW(menu, MF_STRING | (i == active ? MF_CHECKED : 0), i + 1, label.c_str());
        }
        POINT point{px(x), px(y)};
        ClientToScreen(hwnd, &point);
        int choice =
            TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTALIGN, point.x, point.y, 0, hwnd, nullptr);
        DestroyMenu(menu);
        if (choice)
            activate(choice - 1);
    }
    void viewer(Paint &p) {
        auto &a = tabs[active];
        p.box(0, 0, w, h, 0xebefed);
        p.box(0, 0, w, 46, rail);
        button(p, 12, 7, 98, 32, t(L"‹   文库", L"‹   Library"), [this] { home(); });
        int n = int(tabs.size()), visible = std::max(1, (w - 218) / 124);
        int start = std::clamp(active - visible + 1, 0, std::max(0, n - visible));
        int size = std::min(238, (w - 218) / std::min(n, visible));
        for (int i = start; i < std::min(start + visible, n); i++) {
            int x = 116 + (i - start) * size;
            if (active == i || hover == int(hits.size()))
                p.box(x, 7, size - 3, 36, active == i ? white : highlight, 8);
            p.label(x + 8, 7, size - 42, 36, tabs[i].title, 13, active == i ? green : muted,
                    active == i);
            hit(x, 7, size - 32, 36, [this, i] { activate(i); });
            button(
                p, x + size - 33, 11, 27, 27, L"\ue711", [this, i] { closeTab(i); }, false, false, true);
        }
        if (n > visible)
            button(p, w - 91, 7, 34, 32, L"\ue70d", [this] { tabMenu(w - 54, 42); }, false, false, true);
        button(p, w - 50, 7, 36, 32, L"\ue710", [this] { choose(); }, false, false, true);
        p.box(0, 46, w, 53, white);
        p.label(22, 47, 155, 50, t(L"只读预览", L"Read-only preview"), 13, muted);
        int cx = w / 2;
        button(p, cx - 168, 56, 34, 33, L"\ue76b", [this] { turn(-1); }, false, false, true);
        p.label(cx - 132, 56, 84, 33, to_wstring(a.page) + L" / " + to_wstring(a.pages), 14, text, true,
                1);
        button(p, cx - 46, 56, 34, 33, L"\ue76c", [this] { turn(1); }, false, false, true);
        p.box(cx + 2, 63, 1, 18, line);
        button(p, cx + 16, 56, 34, 33, L"\ue738", [this] { zoom(-25); }, false, false, true);
        button(p, cx + 52, 56, 64, 33, to_wstring(a.zoom) + L"%", [this] { zoom(0); });
        button(p, cx + 118, 56, 34, 33, L"\ue710", [this] { zoom(25); }, false, false, true);
        button(
            p, w - 186, 55, 164, 34, t(L"在完整版中打开  ↗", L"Open in full RPDF  ↗"),
            [this] { launch(tabs[active].path); }, true);
        if (!raster.image) {
            p.label(20, 110, w - 40, h - 110,
                    loading ? t(L"正在打开…", L"Opening…")
                            : t(L"无法预览此文档，请尝试在完整版中打开。",
                                L"Preview unavailable. Try opening this PDF in full RPDF."),
                    16, muted, false, 1);
            return;
        }
        auto image = raster.image.get();
        double fit =
            std::min((w - 48.) / image->GetWidth(), (h - 135.) / image->GetHeight()) * a.zoom / 100.;
        int width = int(image->GetWidth() * fit), height = int(image->GetHeight() * fit);
        panMaxX = std::max(0, width + 48 - w);
        panMaxY = std::max(0, height + 135 - h);
        a.x = std::clamp(a.x, 0, panMaxX);
        a.y = std::clamp(a.y, 0, panMaxY);
        int x = std::max(24, (w - width) / 2) - a.x, y = std::max(117, (h + 99 - height) / 2) - a.y;
        p.g.SetClip(gd::Rect(0, 99, w, h - 99));
        p.box(x - 2, y - 1, width + 4, height + 4, 0xdbe3df, 2);
        p.g.DrawImage(image, x, y, width, height);
    }
    void sidebar(Paint &p, int r) {
        p.box(0, 0, r, h, rail);
        p.box(r - 1, 0, 1, h, line);
        if (logo)
            p.g.DrawImage(logo, 18, 31, 46, 46);
        p.label(73, 27, r - 88, 52, L"RPDF", 22, text, true);
        int bottom = h - (tabs.empty() ? 101 : 136);
        auto item = [&](int y, S id, S name, int count, int depth, int color, bool children) {
            if (y + 38 < 96 || y > bottom)
                return;
            int x = 24 + std::min(depth * 14, r - 150);
            bool selected = scope == id;
            if (selected || hover == int(hits.size()))
                p.box(12, y, r - 25, 38, selected ? highlight : 0xeaf0ed, 9);
            if (color < 0)
                p.glyph(x, y, 20, 38, color == -1 ? L"\ue8f1" : L"\ue734", 16, selected ? green : text);
            else {
                Ink colors[] = {0x6489c5, 0xd99157, 0x70a88b, 0xa48cc8, 0xce7676, 0x549da9};
                if (children)
                    p.glyph(x - 14, y, 18, 38, collapsed.count(id) ? L"\ue76c" : L"\ue70d", 10, muted);
                p.folder(x + 4, y + 12, colors[color % 6]);
            }
            p.label(x + 30, y, r - x - 86, 38, name, 14, selected ? green : text, selected);
            p.label(r - 56, y, 33, 38, to_wstring(count), 12, selected ? green : muted, false, 2);
            hit(12, std::max(96, y), r - 25, std::min(y + 38, bottom) - std::max(96, y),
                [this, id] { pick(id); });
            if (children)
                hit(x - 14, std::max(96, y), 20, std::min(y + 38, bottom) - std::max(96, y), [this, id] {
                    if (!collapsed.erase(id))
                        collapsed.insert(id);
                    sideY = 0;
                    repaint();
                });
        };
        auto state = p.g.Save();
        p.g.SetClip(gd::Rect(0, 96, r, bottom - 96));
        item(104 - sideY, L"", t(L"全部文档", L"All Documents"), int(catalog.books.size()), 0, -1,
             false);
        item(146 - sideY, L"*", t(L"星标文档", L"Starred"), catalog.stars, 0, -2, false);
        p.box(22, 198 - sideY, r - 44, 1, line);
        p.label(23, 211 - sideY, r - 40, 33, t(L"分组", L"Groups"), 13, muted, true);
        int y = 249 - sideY;
        std::map<S, vector<const Group *>> children;
        for (auto &g : catalog.groups)
            children[g.parent].push_back(&g);
        std::set<S> seen;
        vector<std::pair<S, int>> stack{{L"", 0}};
        while (!stack.empty()) {
            auto [id, depth] = stack.back();
            stack.pop_back();
            if (!id.empty()) {
                if (!seen.insert(id).second)
                    continue;
                auto g = catalog.group(id);
                item(y, id, g->title, g->count, depth - 1, g->color, children.count(id) > 0);
                y += 40;
                if (collapsed.count(id))
                    continue;
            }
            auto &subs = children[id];
            for (auto it = subs.rbegin(); it != subs.rend(); it++)
                stack.emplace_back((*it)->id, depth + 1);
        }
        maxSide = std::max(0, y + sideY - bottom + 9);
        p.g.Restore(state);
        if (!tabs.empty())
            button(
                p, 13, h - 129, r - 27, 30,
                t(L"已打开  ·  ", L"Open tabs  ·  ") + to_wstring(tabs.size()),
                [this] { tabMenu(railSize() - 8, h - 100); }, false, true);
        p.box(22, h - 99, r - 44, 1, line);
        button(p, 13, h - 89, r - 27, 34, zh ? L"语言     简体中文" : L"Language    English", [this] {
            zh = !zh;
            save(L"zh", zh);
            layout();
            // The child edit is excluded from background painting by WS_CLIPCHILDREN.
            RedrawWindow(edit, nullptr, nullptr, RDW_ERASE | RDW_INVALIDATE | RDW_UPDATENOW);
        });
        button(p, 13, h - 49, r - 27, 34, t(L"打开完整版  ↗", L"Full RPDF   ↗"), [this] { launch(); });
        if (resizing)
            p.box(r - 2, 0, 3, h, green);
    }
    void shelf(Paint &p) {
        int r = railSize(), x = r + 30, width = w - x - 30;
        p.box(0, 0, w, h, white);
        sidebar(p, r);
        auto sections = catalog.filter(scope, query, alpha, t(L"星标文档", L"Starred"),
                                       t(L"未分组", L"Uncategorized"));
        int total = 0;
        for (auto &section : sections)
            total += int(section.items.size());
        S heading = scope.empty()   ? t(L"全部文档", L"All Documents")
                    : scope == L"*" ? t(L"星标文档", L"Starred")
                                    : catalog.group(scope)->title;
        int head = std::min(searchX() - x - 52, p.headingWidth(heading));
        p.label(x, 21, head, 50, heading, 24, text, true);
        p.label(x + head, 23, 48, 48, to_wstring(total), 14, muted);
        p.box(searchX(), 28, searchW(), 36, well, 10);
        p.glyph(searchX() + 6, 28, 23, 36, L"\ue721", 14, muted);
        hit(searchX(), 28, searchW(), 36, [this] { SetFocus(edit); });
        button(p, w - 162, 28, 132, 36, t(L"＋  打开 PDF", L"+   Open PDF"), [this] { choose(); }, true);
        int y = 92 - scroll;
        p.g.SetClip(gd::Rect(r, 80, w - r, h - 80));
        auto startHits = hits.size();
        if (scope.empty() && query.empty()) {
            for (int i = 0; i < int(catalog.books.size()); i++) {
                auto &b = catalog.books[i];
                if (b.id != catalog.current)
                    continue;
                if (y + 196 >= 80) {
                    p.hills(x, y, width, 196);
                    p.glyph(x + 26, y + 25, 22, 30, L"\ue82d");
                    p.label(x + 52, y + 25, 205, 30, t(L"继续阅读", L"Continue reading"), 13, green,
                            true);
                    p.label(x + 26, y + 54, width * 60 / 100, 42, b.title, 23, text, true);
                    S info = zh ? L"第 " + to_wstring(b.page) + L" / " + to_wstring(b.pages) +
                                      L" 页    ·    " + to_wstring(b.marks) + L" 条标注"
                                : L"Page " + to_wstring(b.page) + L" of " + to_wstring(b.pages) +
                                      L"    ·    " + to_wstring(b.marks) +
                                      (b.marks == 1 ? L" annotation" : L" annotations");
                    p.label(x + 26, y + 97, width - 60, 26, info, 12, muted);
                    button(
                        p, x + 28, y + 134, 106, 32, t(L"接着读   →", L"Resume   →"),
                        [this, i] { openBook(i); }, true);
                }
                y += 218;
                break;
            }
        }
        button(p, x, y, 128, 34,
               alpha ? t(L"按名称排序   ⌄", L"Title   ⌄") : t(L"最近导入   ˅", L"Recently added  ˅"),
               [this] {
                   alpha = !alpha;
                   repaint();
               });
        button(
            p, w - 106, y, 34, 34, L"\ue80a",
            [this] {
                list = false;
                save(L"list", 0);
                reset();
            },
            false, !list, true);
        button(
            p, w - 66, y, 34, 34, L"\ue8fd",
            [this] {
                list = true;
                save(L"list", 1);
                reset();
            },
            false, list, true);
        y += 48;
        if (!total)
            p.label(x, y, width, 120,
                    catalog.unavailable ? t(L"无法读取文库，原有数据已保留。",
                                            L"Cannot read this library. No data was changed.")
                                        : t(L"没有匹配的文档", L"No matching documents"),
                    15, muted, false, 1);
        int cols = list ? 1 : std::max(1, (width + 20) / 205);
        for (auto &section : sections) {
            if (section.items.empty())
                continue;
            auto key = scope + L":" + section.id;
            if (y + 48 >= 80 && y < h) {
                p.box(x, y, width, 47, hover == int(hits.size()) ? highlight : rail, 10);
                p.glyph(x + 10, y, 26, 47, folded.count(key) ? L"\ue76c" : L"\ue70d", 12, muted);
                p.box(x + 42, y + 10, 28, 27, 0xe3efe9, 7);
                p.folder(x + 47, y + 16, 0x548e7e);
                p.label(x + 80, y, width - 132, 47, section.title, 14, green, true);
                p.label(x + width - 56, y, 38, 47, to_wstring(section.items.size()), 13, muted, false,
                        2);
                hit(x, y, width, 47, [this, key] {
                    if (!folded.erase(key))
                        folded.insert(key);
                    repaint();
                });
            }
            y += 57;
            if (folded.count(key))
                continue;
            int row = list ? 74 : 264;
            for (int j = 0; j < int(section.items.size()); j++) {
                int top = y + j / cols * row;
                if (top + row < 80 || top >= h)
                    continue;
                int i = section.items[j], cw = (width + 20) / cols - 20, left = x + j % cols * (cw + 20);
                auto &b = catalog.books[i];
                bool over = hover == int(hits.size());
                if (!list || over)
                    p.box(left, top, cw, list ? 71 : 200, over ? 0xe7f0eb : well, 11);
                int ih = list ? 50 : 160, iw = ih * 72 / 100, ix = left + (list ? 13 : (cw - iw) / 2),
                    iy = top + (list ? 10 : 20);
                p.box(ix - 3, iy - 2, iw + 6, ih + 6, 0xdce3df, 4);
                p.box(ix, iy, iw, ih, white, 2);
                if (auto img = covers.get(i, b))
                    p.g.DrawImage(img, ix, iy, iw, ih);
                else
                    p.glyph(ix, iy, iw, ih, L"\ue8a5", 18, muted);
                int tx = left + (list ? 64 : 0), ty = top + (list ? 11 : 207);
                p.label(tx, ty, cw - (tx - left) - 3, 25, (b.star ? L"★  " : L"") + b.title, 14, text,
                        true);
                S meta = to_wstring(b.pages) + (zh ? L" 页" : b.pages == 1 ? L" page" : L" pages");
                if (!b.groups.empty())
                    if (auto g = catalog.group(b.groups.front()))
                        meta += L"   ·   " + g->title;
                if (b.marks)
                    meta += L"   ·   " + to_wstring(b.marks) + t(L" 条标注", L" notes");
                p.label(tx, ty + 24, cw - (tx - left) - 3, 22, meta, 12, muted);
                hit(left, top, cw, row - 4, [this, i] { openBook(i); });
            }
            y += ((int(section.items.size()) + cols - 1) / cols) * row + 14;
        }
        for (auto i = startHits; i < hits.size(); i++)
            hits[i].area.top = std::max(80L, hits[i].area.top);
        maxScroll = std::max(0, y + scroll - h + 16);
        if (scroll > maxScroll) {
            scroll = maxScroll;
            repaint();
        }
        if (maxScroll > 0) {
            int length = std::max(28, (h - 88) * (h - 88) / (h - 88 + maxScroll));
            p.box(w - 8, 84 + (h - 88 - length) * scroll / maxScroll, 5, length, 0xd8dfdb, 2);
        }
    }

    void draw(HDC dest) {
        if (w < 2 || h < 100)
            return;
        RECT rc{};
        GetClientRect(hwnd, &rc);
        HDC dc = CreateCompatibleDC(dest);
        HBITMAP frame = CreateCompatibleBitmap(dest, rc.right, rc.bottom);
        HGDIOBJ old = SelectObject(dc, frame);
        hits.clear();
        {
            Paint p(dc, scale);
            p.g.Clear(rgb(white));
            if (reading)
                viewer(p);
            else
                shelf(p);
        }
        BitBlt(dest, 0, 0, rc.right, rc.bottom, dc, 0, 0, SRCCOPY);
        SelectObject(dc, old);
        DeleteObject(frame);
        DeleteDC(dc);
    }
    bool key(int k) {
        bool ctrl = (GetKeyState(VK_CONTROL) & 0x8000) != 0;
        if (ctrl && k == 'O') {
            choose();
            return true;
        }
        if (ctrl && k == 'K') {
            if (reading)
                home();
            SetFocus(edit);
            SendMessageW(edit, EM_SETSEL, 0, -1);
            return true;
        }
        if (((ctrl && k == VK_TAB) || k == VK_F6) && !tabs.empty()) {
            int n = int(tabs.size());
            activate((active + ((GetKeyState(VK_SHIFT) & 0x8000) ? n - 1 : 1)) % n);
            return true;
        }
        if (!reading) {
            if (k == VK_ESCAPE) {
                SetWindowTextW(edit, L"");
                SetFocus(hwnd);
                return true;
            }
            if (k == VK_RETURN) {
                for (auto &s : catalog.filter(scope, query, alpha, L"", L""))
                    if (!s.items.empty() && !folded.count(scope + L":" + s.id)) {
                        openBook(s.items.front());
                        break;
                    }
                return true;
            }
            if (k == VK_NEXT || k == VK_PRIOR) {
                scroll = std::clamp(scroll + (k == VK_NEXT ? 1 : -1) * (h - 145), 0, maxScroll);
                repaint();
                return true;
            }
            return false;
        }
        if (k == VK_ESCAPE || (ctrl && k == 'B'))
            home();
        else if (ctrl && k == 'W')
            closeTab(active);
        else if (ctrl && (k == VK_OEM_PLUS || k == VK_ADD))
            zoom(25);
        else if (ctrl && (k == VK_OEM_MINUS || k == VK_SUBTRACT))
            zoom(-25);
        else if (ctrl && k == '0')
            zoom(0);
        else if (k == VK_RIGHT || k == VK_NEXT || k == VK_SPACE || k == VK_DOWN)
            turn(1);
        else if (k == VK_LEFT || k == VK_PRIOR || k == VK_UP)
            turn(-1);
        else if (k == VK_HOME)
            turn(1 - tabs[active].page);
        else if (k == VK_END)
            turn(tabs[active].pages - tabs[active].page);
        else
            return false;
        return true;
    }
    void wheel(int x, int delta, bool ctrl) {
        if (!reading) {
            if (x < railSize())
                sideY = std::clamp(sideY - delta / 2, 0, maxSide);
            else
                scroll = std::clamp(scroll - delta, 0, maxScroll);
            hover = -1;
            repaint();
            return;
        }
        if (ctrl) {
            wheelRemainder += delta;
            if (abs(wheelRemainder) < WHEEL_DELTA)
                return;
            wheelRemainder = 0;
            zoom(delta > 0 ? 25 : -25);
            return;
        }
        auto &a = tabs[active];
        if (panMaxY > 0 && ((delta > 0 && a.y > 0) || (delta < 0 && a.y < panMaxY))) {
            a.y = std::clamp(a.y - delta, 0, panMaxY);
            repaint();
        } else if (!loading) {
            wheelRemainder += delta;
            if (abs(wheelRemainder) >= WHEEL_DELTA) {
                wheelRemainder = 0;
                turn(delta > 0 ? -1 : 1);
            }
        }
    }
    LRESULT event(UINT m, WPARAM wp, LPARAM lp) {
        int x = dip(GET_X_LPARAM(lp)), y = dip(GET_Y_LPARAM(lp));
        switch (m) {
        case WM_GETMINMAXINFO:
            reinterpret_cast<MINMAXINFO *>(lp)->ptMinTrackSize = {px(880), px(610)};
            return 0;
        case WM_SIZE:
            if (wp != SIZE_MINIMIZED && edit)
                layout();
            return 0;
        case WM_DPICHANGED: {
            RECT *r = reinterpret_cast<RECT *>(lp);
            setDpi(HIWORD(wp));
            SetWindowPos(hwnd, nullptr, r->left, r->top, r->right - r->left, r->bottom - r->top,
                         SWP_NOZORDER);
            if (reading)
                request();
            return 0;
        }
        case WM_COMMAND:
            if (HWND(lp) == edit && HIWORD(wp) == EN_CHANGE) {
                wchar_t str[257]{};
                GetWindowTextW(edit, str, 257);
                query = str;
                reset();
            }
            return 0;
        case WM_CTLCOLOREDIT:
            SetBkColor(HDC(wp), RGB(241, 244, 242));
            SetTextColor(HDC(wp), RGB(32, 49, 47));
            return LRESULT(searchBrush);
        case WM_DROPFILES: {
            HDROP drop = HDROP(wp);
            vector<fs::path> files;
            UINT n = DragQueryFileW(drop, 0xffffffff, nullptr, 0);
            for (UINT i = 0; i < n; i++) {
                wchar_t path[32768]{};
                DragQueryFileW(drop, i, path, 32768);
                if (PathIsDirectoryW(path) == FALSE)
                    files.emplace_back(path);
            }
            DragFinish(drop);
            openFiles(files);
            return 0;
        }
        case WM_KEYDOWN:
            if (key(int(wp)))
                return 0;
            break;
        case WM_MOUSEWHEEL: {
            POINT pt{GET_X_LPARAM(lp), GET_Y_LPARAM(lp)};
            ScreenToClient(hwnd, &pt);
            wheel(dip(pt.x), GET_WHEEL_DELTA_WPARAM(wp), wp & MK_CONTROL);
            return 0;
        }
        case WM_LBUTTONDOWN: {
            SetFocus(hwnd);
            if (!reading && abs(x - railSize()) < 6) {
                resizing = true;
                SetCapture(hwnd);
            } else if (!reading && x >= w - 12 && y > 80 && maxScroll) {
                scrollDrag = y;
                prevY = scroll;
                SetCapture(hwnd);
            } else if (reading && y >= 99 && raster.image) {
                panning = true;
                prevX = x;
                prevY = y;
                SetCapture(hwnd);
            } else {
                int i = at(x, y);
                if (i >= 0) {
                    auto action = hits[i].fire;
                    action();
                }
            }
            return 0;
        }
        case WM_CAPTURECHANGED:
        case WM_LBUTTONUP:
            if (resizing)
                save(L"width", railWidth);
            resizing = panning = false;
            scrollDrag = -1;
            if (GetCapture() == hwnd)
                ReleaseCapture();
            repaint();
            return 0;
        case WM_MOUSEMOVE: {
            if (resizing) {
                railWidth = std::clamp(x, 180, std::min(w - 540, 420));
                layout();
            } else if (scrollDrag >= 0) {
                scroll =
                    std::clamp(prevY + int((y - scrollDrag) * (maxScroll + double(h - 88)) / (h - 88)),
                               0, maxScroll);
                repaint();
            } else if (panning && reading) {
                auto &a = tabs[active];
                a.x += prevX - x;
                a.y += prevY - y;
                prevX = x;
                prevY = y;
                repaint();
            } else {
                int i = at(x, y);
                if (hover != i) {
                    hover = i;
                    repaint();
                }
                SetCursor(LoadCursorW(nullptr, (!reading && abs(x - railSize()) < 6) ? IDC_SIZEWE
                                               : i >= 0                              ? IDC_HAND
                                                                                     : IDC_ARROW));
            }
            return 0;
        }
        case WM_APP + 1:
            receive();
            return 0;
        case WM_ERASEBKGND:
            return 1;
        case WM_PRINTCLIENT:
            draw(HDC(wp));
            return 0;
        case WM_PAINT: {
            PAINTSTRUCT ps{};
            auto dc = BeginPaint(hwnd, &ps);
            draw(dc);
            EndPaint(hwnd, &ps);
            return 0;
        }
        case WM_DESTROY:
            PostQuitMessage(0);
            return 0;
        }
        return DefWindowProcW(hwnd, m, wp, lp);
    }
};

LRESULT CALLBACK windowProc(HWND window, UINT m, WPARAM wp, LPARAM lp) {
    App *app = reinterpret_cast<App *>(GetWindowLongPtrW(window, GWLP_USERDATA));
    if (m == WM_CREATE) {
        app = static_cast<App *>(reinterpret_cast<CREATESTRUCTW *>(lp)->lpCreateParams);
        SetWindowLongPtrW(window, GWLP_USERDATA, LONG_PTR(app));
        try {
            app->init(window);
        } catch (...) {
            return -1;
        }
        return 0;
    }
    return app ? app->event(m, wp, lp) : DefWindowProcW(window, m, wp, lp);
}

int run(HINSTANCE instance, int show) {
    WNDCLASSW wc{};
    wc.lpfnWndProc = windowProc;
    wc.hInstance = instance;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.hIcon = LoadIconW(instance, MAKEINTRESOURCEW(101));
    wc.lpszClassName = L"RPDFNativePreview";
    if (!RegisterClassW(&wc))
        return 1;
    RECT area{};
    SystemParametersInfoW(SPI_GETWORKAREA, 0, &area, 0);
    int width = std::min(int(area.right - area.left), MulDiv(1280, GetDpiForSystem(), 96));
    int height = std::min(int(area.bottom - area.top), MulDiv(850, GetDpiForSystem(), 96));
    App app;
    HWND hwnd =
        CreateWindowExW(0, wc.lpszClassName, L"RPDF Native", WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN,
                        (area.left + area.right - width) / 2, (area.top + area.bottom - height) / 2,
                        width, height, nullptr, nullptr, instance, &app);
    if (!hwnd)
        return 2;
    ShowWindow(hwnd, show);
    UpdateWindow(hwnd);
    int argc = 0;
    auto argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    vector<fs::path> files;
    for (int i = 1; i < argc; i++) {
        std::error_code ec;
        auto path = fs::absolute(argv[i], ec);
        if (!ec && fs::is_regular_file(path, ec))
            files.push_back(path);
    }
    LocalFree(argv);
    app.openFiles(files);
    MSG msg{};
    while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
        if (msg.message == WM_KEYDOWN && msg.hwnd == app.edit && app.key(int(msg.wParam)))
            continue;
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    return int(msg.wParam);
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR, int show) {
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    winrt::init_apartment(winrt::apartment_type::single_threaded);
    INITCOMMONCONTROLSEX controls{sizeof(controls), ICC_STANDARD_CLASSES};
    InitCommonControlsEx(&controls);
    gd::GdiplusStartupInput input;
    ULONG_PTR token;
    if (gd::GdiplusStartup(&token, &input, nullptr) != gd::Ok)
        return 1;
    int code = run(instance, show);
    gd::GdiplusShutdown(token);
    winrt::uninit_apartment();
    return code;
}
