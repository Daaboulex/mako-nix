#include "mako_fg.hpp"

#include <cstdio>
#include <exception>
#include <optional>
#include <string>
#include <utility>

int main() {
    const size_t bits = sizeof(void*) * 8;
    try {
        const mako::backend::DevicePicker anyDevice =
            [](const std::string& name, std::pair<const std::string&, const std::string&>, const std::optional<std::string>&) {
                std::printf("device=%s\n", name.c_str());
                return true;
            };
        mako::backend::MakoFG host(anyDevice, "/unused", false);
        std::printf("the Renderer's own MAKO FG code in a %zu-bit process started mako-fg-host, which answered and listed a Vulkan device\n", bits);
        return 0;
    } catch (const std::exception& error) {
        std::fprintf(stderr, "the Renderer's own MAKO FG code in a %zu-bit process could not use mako-fg-host: %s\n", bits, error.what());
        return 1;
    }
}
