#pragma once
#include <winrt/Windows.Data.Pdf.h>
#include <winrt/Windows.Storage.h>
#include <winrt/Windows.Storage.Streams.h>
#include <mutex>
#include <condition_variable>
#include <thread>
#include <optional>

// No resident renderers for background tabs. Requests collapse to the last
// requested viewport; a superseded page can never replace the active one.
struct Raster {
    int ticket = 0, page = 1, pages = 0;
    vector<uint8_t> bytes;
};
class Renderer {
    struct Job {
        int ticket, page, width;
        S path;
    };
    std::mutex lock;
    std::condition_variable wake;
    std::optional<Job> next;
    bool stopping = false;
    std::optional<Raster> finished;
    std::thread thread;
    static Raster render(const Job &job) {
        using namespace winrt::Windows;
        using namespace Storage::Streams;
        using namespace Data::Pdf;
        auto file = Storage::StorageFile::GetFileFromPathAsync(job.path).get();
        auto document = PdfDocument::LoadFromFileAsync(file).get();
        int n = int(document.PageCount());
        if (n < 1)
            throw std::runtime_error("Empty PDF");
        Raster result{job.ticket, std::clamp(job.page, 1, n), n, {}};
        auto page = document.GetPage(result.page - 1);
        auto size = page.Size();
        if (!(size.Width > 0 && size.Height > 0))
            throw std::runtime_error("Invalid size");
        double scale = std::min(job.width / double(size.Width), 4096.0 / size.Height);
        PdfPageRenderOptions options;
        options.DestinationWidth(std::max(1, int(size.Width * scale)));
        options.DestinationHeight(std::max(1, int(size.Height * scale)));
        InMemoryRandomAccessStream stream;
        page.RenderToStreamAsync(stream, options).get();
        page.Close();
        if (!stream.Size() || stream.Size() > 64 * 1024 * 1024)
            throw std::runtime_error("Page too large");
        auto length = uint32_t(stream.Size());
        DataReader reader(stream.GetInputStreamAt(0));
        if (reader.LoadAsync(length).get() != length)
            throw std::runtime_error("Short image");
        result.bytes.resize(length);
        reader.ReadBytes(winrt::array_view<uint8_t>(result.bytes));
        return result;
    }
    void work(HWND window) {
        winrt::init_apartment();
        for (;;) {
            std::unique_lock guard(lock);
            wake.wait(guard, [&] { return stopping || next.has_value(); });
            if (stopping)
                break;
            Job job = std::move(*next);
            next.reset();
            guard.unlock();
            Raster result;
            try {
                result = render(job);
            } catch (...) {
                result.ticket = job.ticket;
            }
            guard.lock();
            if (!stopping && !next) {
                finished = std::move(result);
                PostMessageW(window, WM_APP + 1, 0, 0);
            }
        }
        winrt::uninit_apartment();
    }

  public:
    void request(HWND window, int ticket, int page, int width, S path) {
        if (!thread.joinable())
            thread = std::thread(&Renderer::work, this, window);
        std::lock_guard guard(lock);
        next = Job{ticket, page, std::clamp(width, 320, 2800), std::move(path)};
        wake.notify_one();
    }
    std::optional<Raster> take() {
        std::lock_guard guard(lock);
        return std::exchange(finished, std::nullopt);
    }
    ~Renderer() {
        {
            std::lock_guard guard(lock);
            stopping = true;
            wake.notify_one();
        }
        if (thread.joinable())
            thread.join();
    }
};
