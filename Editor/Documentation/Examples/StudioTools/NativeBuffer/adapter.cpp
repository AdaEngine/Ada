#define ADA_STUDIO_ADAPTER
#include "AdaStudioNative.h"
#include <cstdint>
#include <new>

#ifdef ADA_FIXTURE
#include <chrono>
#include <cstdlib>
#include <fstream>
#include <thread>
#include "fixture.h"
static void mark(char event) { std::ofstream(ADA_LIFETIME, std::ios::app) << event; }
#else
static void mark(char) {}
#endif

namespace buffer {
#ifdef _WIN32
__declspec(dllimport)
#endif
bool verify(const std::uint8_t *data) noexcept;
}

namespace {
std::uint8_t *original = nullptr;

int32_t allocate(const AdaStudioValue *input, uint32_t count, AdaStudioValue *output) noexcept {
    if (count != 1 || input[0].integer != 8 || original) return 1;
    original = new (std::nothrow) std::uint8_t[8]{};
    if (!original) return 1;
    output->address = original;
    output->length = 8;
    mark('A');
    return 0;
}

int32_t verify(const AdaStudioValue *input, uint32_t count, AdaStudioValue *output) noexcept {
    if (count != 1 || input[0].address != original || !original) return 1;
    output->integer = buffer::verify(original);
    mark('V');
    return 0;
}

int32_t release(const AdaStudioValue *input, uint32_t count, AdaStudioValue *) noexcept {
    if (count != 1 || !original || input[0].address != original) return 1;
    delete[] original;
    original = nullptr;
    mark('D');
    return 0;
}

int32_t echo(const AdaStudioValue *input, uint32_t count, AdaStudioValue *output) noexcept {
    if (count != 1) return 1;
    *output = input[0];
    return 0;
}

#ifdef ADA_FIXTURE
// Fault tests are built only by the integration suite in its temporary directory.
int32_t fault(const AdaStudioValue *, uint32_t, AdaStudioValue *) { std::_Exit(23); }
int32_t hang(const AdaStudioValue *, uint32_t, AdaStudioValue *) {
    std::this_thread::sleep_for(std::chrono::seconds(30));
    return 1;
}
#endif

const AdaStudioFunction functions[] = {
    {"allocate", "(i64)->ptr:Buffer owned:destroy sized writable", allocate},
    {"verifyBuffer", "(ptr:Buffer)->bool", verify},
    {"destroy", "(ptr:Buffer)->void", release},
    {"echo", "(utf8)->utf8", echo},
#ifdef ADA_FIXTURE
    {"fault", "()->void", fault},
    {"hang", "()->void", hang},
#endif
};
const AdaStudioAdapter table = {1, sizeof(functions) / sizeof(*functions), functions};
}

extern "C" ADA_STUDIO_EXPORT const AdaStudioAdapter *ada_studio_v1(void) {
    mark('I');
    return &table;
}
