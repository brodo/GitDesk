// A small ring buffer, written for the test of the tokeniser: the preprocessor, templates,
// namespaces, classes, lambdas, raw strings and the rest C++ has.
#include <algorithm>
#include <array>
#include <cstdint>
#include <iostream>
#include <stdexcept>
#include <string>
#include "ring.hpp"

#define RING_VERSION "1.2.0"
#define RING_MIN(a, b) ((a) < (b) ? (a) : (b))
#define RING_CHECK(cond)                                   \
    do {                                                   \
        if (!(cond)) throw std::logic_error(#cond);        \
    } while (0)

#if defined(_WIN32) && !defined(__clang__)
#  pragma warning(disable : 4996)
#elif __cplusplus >= 202002L
#  define RING_CPP20 1
#else
#  error "C++20 is needed"
#endif

namespace ring {
namespace detail {

constexpr std::size_t next_power_of_two(std::size_t n) noexcept {
    std::size_t p = 1;
    while (p < n) p <<= 1;
    return p;
}

} // namespace detail

/* A buffer of a fixed capacity, which overwrites the oldest item when full. */
template <typename T, std::size_t N = 16>
class Buffer final {
public:
    using value_type = T;
    static constexpr std::size_t capacity = detail::next_power_of_two(N);

    Buffer() = default;
    Buffer(const Buffer&) = delete;
    Buffer& operator=(const Buffer&) = delete;
    ~Buffer() noexcept = default;

    [[nodiscard]] bool empty() const noexcept { return head_ == tail_; }
    [[nodiscard]] std::size_t size() const noexcept { return tail_ - head_; }

    void push(const T& value) {
        if (size() == capacity) ++head_;
        items_[tail_++ & (capacity - 1)] = value;
    }

    template <typename... Args>
    T& emplace(Args&&... args) {
        push(T(std::forward<Args>(args)...));
        return items_[(tail_ - 1) & (capacity - 1)];
    }

    T pop() {
        RING_CHECK(!empty());
        return std::move(items_[head_++ & (capacity - 1)]);
    }

    template <class F>
    void for_each(F&& f) const {
        for (auto i = head_; i != tail_; ++i) f(items_[i & (capacity - 1)]);
    }

private:
    std::array<T, capacity> items_{};
    std::size_t head_ = 0, tail_ = 0;
};

enum class Level : std::uint8_t { debug = 0, info, warning = 'w', error = 0x10 };

struct Entry {
    Level level;
    std::string text;
    double seconds = 1.5e-3;
    bool operator==(const Entry&) const = default;
};

} // namespace ring

static const char* const banner = R"(ring "buffer"
  version )" RING_VERSION;

int main(int argc, char** argv) {
    using namespace std::string_literals;
    ring::Buffer<ring::Entry, 4> log;
    const auto add = [&log](ring::Level level, std::string text) mutable -> void {
        log.emplace(ring::Entry{level, std::move(text)});
    };
    add(ring::Level::info, "started"s);
    for (int i = 1; i < argc; ++i) {
        add(ring::Level::debug, std::string{"argument: "} + argv[i]);
    }
    char c = '\n';
    wchar_t w = L'x';
    auto u8 = u8"été";
    unsigned long long big = 18'446'744'073'709'551'615ull;
    float ratio = static_cast<float>(RING_MIN(argc, 3)) / 2.0f;
    void* nothing = nullptr;
    if (log.size() > 3 && ratio != 0.0f) {
        std::cerr << "full: " << log.size() << '\n';
    } else if (!log.empty()) {
        log.for_each([](const ring::Entry& e) { std::cout << e.text << std::endl; });
    }
    try {
        while (!log.empty()) (void)log.pop();
        (void)log.pop();
    } catch (const std::logic_error& e) {
        std::cerr << banner << ": " << e.what() << c;
    }
    goto done;
done:
    (void)w, (void)u8, (void)big, (void)nothing;
    return sizeof(ring::Entry) > 0 ? 0 : 1;
}
