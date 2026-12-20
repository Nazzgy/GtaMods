// Standalone SDL test. Run only in a fresh test directory without a game.
#include "plugin.cpp"

int wmain(int argc, wchar_t **argv)
{
    if (argc != 2 || GetFileAttributesW(L"phase1-pad.txt") == INVALID_FILE_ATTRIBUTES)
        return 2;
    HMODULE s = LoadLibraryExW(argv[1], nullptr, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!s)
        return 3;
    auto init = reinterpret_cast<bool (*)(uint32_t)>(GetProcAddress(s, "SDL_InitSubSystem"));
    auto open = reinterpret_cast<void *(*)(uint32_t)>(GetProcAddress(s, "SDL_OpenGamepad"));
    auto close = reinterpret_cast<void (*)(void *)>(GetProcAddress(s, "SDL_CloseGamepad"));
    auto update = reinterpret_cast<void (*)()>(GetProcAddress(s, "SDL_UpdateJoysticks"));
    auto axis = reinterpret_cast<int16_t (*)(void *, int)>(GetProcAddress(s, "SDL_GetGamepadAxis"));
    auto button = reinterpret_cast<bool (*)(void *, int)>(GetProcAddress(s, "SDL_GetGamepadButton"));
    auto quit = reinterpret_cast<void (*)()>(GetProcAddress(s, "SDL_Quit"));
    if (!init || !open || !close || !update || !axis || !button || !quit || !init(0x2000))
        return 4;
    Pad::start({});
    void *gamepad = Pad::id ? open(Pad::id) : nullptr;
    if (!gamepad)
        return 5;
    // Sample the state the host sees, including the neutral state after the final step.
    const int expected[] = {1, 5, 1, 0, 2, 3, 0};
    int step = 0, previous = -1;
    const auto limit = GetTickCount64() + 6000;
    while (step < 7 && GetTickCount64() < limit)
    {
        update();
        int state = (axis(gamepad, 4) > 32000) | ((axis(gamepad, 5) > 32000) << 1) |
                    (button(gamepad, 7) << 2);
        if (state != previous)
        {
            std::printf("LT %d RT %d LS %d\n", axis(gamepad, 4), axis(gamepad, 5), button(gamepad, 7));
            if (state == expected[step])
                ++step;
            else if (step || state)
                break;
            previous = state;
        }
        Sleep(5);
    }
    close(gamepad);
    Pad::stop();
    quit();
    return step == 7 ? 0 : 6;
}
