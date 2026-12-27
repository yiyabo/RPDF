#pragma once
#include <winrt/Windows.Data.Json.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <fstream>
#include <filesystem>
#include <map>
#include <set>
#include <vector>
#include <algorithm>
#include <string>
#include <stdexcept>
namespace fs = std::filesystem;
using S = std::wstring;
using std::to_wstring;
using std::vector;
using winrt::Windows::Data::Json::JsonArray;
using winrt::Windows::Data::Json::JsonObject;

struct Book {
    S id, title, cover;
    fs::path file;
    vector<S> groups;
    std::set<S> ancestors;
    int pages = 1, page = 1, marks = 0;
    bool star = false;
};
struct Group {
    S id, title, parent;
    int color = 0, count = 0;
};

inline JsonObject readIndex(const fs::path &path) {
    auto length = fs::file_size(path);
    if (length > 128 * 1024 * 1024)
        throw std::runtime_error("Index too large");
    std::ifstream f(path, std::ios::binary);
    std::string data(size_t(length), '\0');
    if (!f.read(data.data(), std::streamsize(length)))
        throw std::runtime_error("Incomplete index");
    return JsonObject::Parse(winrt::to_hstring(data));
}

struct Catalog {
    vector<Book> books;
    vector<Group> groups;
    std::map<S, int> index;
    S current, language;
    int width = 222, stars = 0;
    bool demo = false, unavailable = false;

    const Group *group(const S &id) const {
        auto it = index.find(id);
        return it == index.end() ? nullptr : &groups[it->second];
    }
    void countGroups() {
        for (int i = 0; i < (int)groups.size(); i++)
            index[groups[i].id] = i;
        for (auto &b : books) {
            if (b.star)
                stars++;
            for (auto id : b.groups) {
                while (auto g = group(id)) {
                    if (!b.ancestors.insert(id).second)
                        break;
                    groups[index.at(id)].count++;
                    id = g->parent;
                }
            }
        }
    }
    void load(const fs::path &root, const fs::path &samples, bool zh) {
        auto path = root / L"library.json";
        if (!fs::exists(path)) {
            demo = true;
            auto data = readIndex(samples / L"index.json");
            groups = {{L"papers", zh ? L"论文" : L"Papers", L"", 0},
                      {L"essays", zh ? L"随笔" : L"Essays", L"", 1}};
            auto add = [&](S name, S title, S folder) {
                auto item = data.GetNamedObject(name);
                Book b;
                b.id = item.GetNamedString(L"sha256");
                b.title = title;
                b.file = samples / (name + L".pdf");
                b.groups.push_back(folder);
                b.pages = int(item.GetNamedNumber(L"pages"));
                books.push_back(std::move(b));
            };
            add(L"Hills", zh ? L"山的另一种时间" : L"Another Measure of Time", L"essays");
            add(L"Space", zh ? L"留白与阅读节奏" : L"White Space and Reading", L"papers");
            add(L"Sea", zh ? L"潮汐来信" : L"Letters from the Shore", L"essays");
            current = books.front().id;
        } else {
            auto data = readIndex(path);
            if (data.GetNamedNumber(L"version") != 1)
                throw std::runtime_error("Unknown library");
            language = data.GetNamedString(L"language", L"system");
            width = std::clamp(int(data.GetNamedNumber(L"libraryWidth", 222)), 180, 420);
            current = data.GetNamedString(L"current", L"");
            for (auto value : data.GetNamedArray(L"groups")) {
                auto g = value.GetObject();
                S id(g.GetNamedString(L"id"));
                if (!id.empty())
                    groups.push_back({id, S(g.GetNamedString(L"name")),
                                      S(g.GetNamedString(L"parent", L"")),
                                      int(g.GetNamedNumber(L"color", 0))});
            }
            for (auto value : data.GetNamedArray(L"books")) {
                auto item = value.GetObject();
                Book b;
                b.id = item.GetNamedString(L"id");
                if (b.id.size() != 64 || b.id.find_first_not_of(L"0123456789abcdefABCDEF") != S::npos)
                    throw std::runtime_error("Bad PDF identifier");
                b.file = root / L"documents" / (b.id + L".pdf");
                b.title = item.GetNamedString(L"title");
                b.cover = item.GetNamedString(L"cover", L"");
                b.pages = int(item.GetNamedNumber(L"pages", 1));
                b.page = int(item.GetNamedNumber(L"page", 1));
                b.star = item.GetNamedBoolean(L"star", false);
                b.marks = int(item.GetNamedArray(L"marks", JsonArray{}).Size());
                for (auto id : item.GetNamedArray(L"groups"))
                    b.groups.emplace_back(id.GetString());
                books.push_back(std::move(b));
            }
        }
        countGroups();
    }
    // Assign each result to just one visible section, even for cross-listed books.
    struct Section {
        S id, title;
        vector<int> items;
    };
    vector<Section> filter(const S &scope, const S &query, bool alpha, S starred, S other) const {
        vector<Section> sections;
        if (scope == L"*")
            sections.push_back({scope, starred, {}});
        else {
            if (auto g = group(scope))
                sections.push_back({scope, g->title, {}});
            for (auto &g : groups)
                if (g.parent == scope)
                    sections.push_back({g.id, g.title, {}});
            sections.push_back({L"", other, {}});
        }
        for (int i = 0; i < (int)books.size(); i++) {
            const auto &b = books[i];
            if (scope == L"*" ? !b.star : !scope.empty() && !b.ancestors.count(scope))
                continue;
            auto matches = [&](const S &str) {
                return query.empty() || StrStrIW(str.c_str(), query.c_str()) != nullptr;
            };
            if (!matches(b.title) && std::none_of(b.ancestors.begin(), b.ancestors.end(),
                                                  [&](auto &id) { return matches(group(id)->title); }))
                continue;
            for (auto &section : sections) {
                if (section.id.empty() || scope == L"*" ||
                    (scope == section.id
                         ? std::find(b.groups.begin(), b.groups.end(), scope) != b.groups.end()
                         : b.ancestors.count(section.id) > 0)) {
                    section.items.push_back(i);
                    break;
                }
            }
        }
        if (alpha)
            for (auto &s : sections)
                std::stable_sort(s.items.begin(), s.items.end(), [&](int a, int b) {
                    return StrCmpLogicalW(books[a].title.c_str(), books[b].title.c_str()) < 0;
                });
        return sections;
    }
};
