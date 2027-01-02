#include <cstdint>

#ifdef _WIN32
#define BUFFER_EXPORT __declspec(dllexport)
#else
#define BUFFER_EXPORT __attribute__((visibility("default")))
#endif

// Separate C++ dependency with its own calling convention behind the adapter.
namespace buffer {
BUFFER_EXPORT bool verify(const std::uint8_t *data) noexcept {
    const std::uint8_t expected[] = {0, 0, 0, 0, 0, 128, 254, 255};
    for (unsigned index = 0; index < sizeof(expected); ++index) {
        if (data[index] != expected[index]) return false;
    }
    return true;
}
}
