#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>

struct Gamepad;

template<class T>
T load(HMODULE module, const char *name) {
    return reinterpret_cast<T>(GetProcAddress(module, name));
}

int main(int argc, char **argv) {
    HMODULE sdl = LoadLibraryExW(L"SDL3.dll", nullptr, LOAD_LIBRARY_SEARCH_APPLICATION_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!sdl) return 2;
    auto hint = load<bool (*)(const char *, const char *)>(sdl, "SDL_SetHint");
    auto init = load<bool (*)(unsigned)>(sdl, "SDL_Init");
    auto quit = load<void (*)()>(sdl, "SDL_Quit");
    auto pads = load<unsigned *(*)(int *)>(sdl, "SDL_GetGamepads");
    auto release = load<void (*)(void *)>(sdl, "SDL_free");
    auto open = load<Gamepad *(*)(unsigned)>(sdl, "SDL_OpenGamepad");
    auto close = load<void (*)(Gamepad *)>(sdl, "SDL_CloseGamepad");
    auto name = load<const char *(*)(Gamepad *)>(sdl, "SDL_GetGamepadName");
    auto properties = load<unsigned (*)(Gamepad *)>(sdl, "SDL_GetGamepadProperties");
    auto flag = load<bool (*)(unsigned, const char *, bool)>(sdl, "SDL_GetBooleanProperty");
    auto update = load<void (*)()>(sdl, "SDL_UpdateJoysticks");
    auto connected = load<bool (*)(Gamepad *)>(sdl, "SDL_GamepadConnected");
    using Rumble = bool (*)(Gamepad *, unsigned short, unsigned short, unsigned);
    auto body = load<Rumble>(sdl, "SDL_RumbleGamepad");
    auto triggers = load<Rumble>(sdl, "SDL_RumbleGamepadTriggers");
    if (!hint || !init || !quit || !pads || !release || !open || !close || !name ||
        !properties || !flag || !update || !connected || !body || !triggers) return 2;

    hint("SDL_JOYSTICK_HIDAPI_XBOX", "1");
    hint("SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS", "1");
    if (!init(0x00002000u)) return 2; // SDL_INIT_GAMEPAD
    int count = 0;
    unsigned *ids = pads(&count);
    Gamepad *pad = count == 1 && ids ? open(ids[0]) : nullptr;
    release(ids);
    if (!pad || !flag(properties(pad), "SDL.joystick.cap.rumble", false) ||
        !flag(properties(pad), "SDL.joystick.cap.trigger_rumble", false)) {
        std::puts("UNAVAILABLE");
        if (pad) close(pad);
        quit();
        return 2;
    }
    if (argc > 1 && std::strcmp(argv[1], "--detect") == 0) {
        std::printf("READY %s\n", name(pad));
        close(pad);
        quit();
        return 0;
    }
    std::fputc('R', stdout);
    std::fflush(stdout);

    HANDLE input = GetStdHandle(STD_INPUT_HANDLE);
    HANDLE parent = argc > 1 ? OpenProcess(SYNCHRONIZE, FALSE, std::strtoul(argv[1], nullptr, 10)) : nullptr;
    std::array<float, 4> motors{};
    DWORD received = 0;
    auto amplitude = [](float value) {
        return static_cast<unsigned short>(std::isfinite(value) ? std::clamp(value, 0.0f, 1.0f) * 65535.0f : 0.0f);
    };
    for (;;) {
        update();
        DWORD pending = 0;
        if (!connected(pad) || (parent && WaitForSingleObject(parent, 0) == WAIT_OBJECT_0) ||
            !PeekNamedPipe(input, nullptr, 0, nullptr, &pending, nullptr)) break;
        if (!pending) {
            Sleep(4);
            continue;
        }
        DWORD amount = 0;
        if (!ReadFile(input, reinterpret_cast<char *>(motors.data()) + received,
                      static_cast<DWORD>(sizeof(motors)) - received, &amount, nullptr)) break;
        received += amount;
        if (received == sizeof(motors)) {
            if (!body(pad, amplitude(motors[0]), amplitude(motors[1]), 120) ||
                !triggers(pad, amplitude(motors[2]), amplitude(motors[3]), 120)) break;
            received = 0;
        }
    }
    body(pad, 0, 0, 0);
    triggers(pad, 0, 0, 0);
    if (parent) CloseHandle(parent);
    close(pad);
    quit();
    return 0;
}
