#include <vise.hpp>
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <algorithm>
#include <atomic>
#include <cstdint>
#include <cstdio>
#include <windows.h>
namespace Pad
{
using U = uint32_t;
using S = uint16_t;
// SDL 3.4.20 virtual joystick descriptor, Windows x64. See SDL_joystick.h.
// Use the SDL instance already owned by VODKA. Never load a separate driver.
struct Desc
{
    U version;
    S type, padding, vendor, product, axes, buttons, balls, hats, touch, sensors, pad[2];
    U buttonmask, axismask;
    const char *name;
    void *touchpads, *sensorlist, *data;
    void (*update)(void *);
    void *optional[7];
};
static_assert(sizeof(Desc) == 136);
static U id;
static std::atomic<void *> device;
static bool attempted;
static U (*attach)(const Desc *);
static bool (*detach)(U);
static void *(*openPad)(U);
static void (*closePad)(void *);
static bool (*button)(void *, int, bool);
static bool (*axis)(void *, int, int16_t);
struct Input
{
    int ms, mask, x, y, rx, ry;
};
static Input plan[32]{};
static int index = -1, n = 0;
static unsigned long long due, check, serial;
constexpr int16_t trigger(int mask, int bit)
{
    return (mask & (1 << bit)) ? INT16_MAX : INT16_MIN;
}
static_assert(trigger((1 << 15) | (1 << 7), 15) == 32767 && trigger((1 << 15) | (1 << 7), 16) == -32768);
static_assert(trigger(1 << 16, 16) == 32767 && trigger(0, 15) == -32768 && trigger(0, 16) == -32768);
static void change(void *pad, Input q)
{
    // SDL uses signed joystick axes for triggers. Neutral is the negative extreme.
    axis(pad, 4, trigger(q.mask, 15));
    axis(pad, 5, trigger(q.mask, 16));
    for (int i = 0; i < 15; i++)
        button(pad, i, (q.mask & (1 << i)) != 0);
    int vals[] = {q.x, q.y, q.rx, q.ry};
    for (int i = 0; i < 4; i++)
        axis(pad, i, static_cast<int16_t>(std::clamp(vals[i], -32767, 32767)));
}
static void poll(void *)
{
    auto pad = device.load();
    if (!pad)
        return;
    auto now = GetTickCount64();
    if (now >= check)
    {
        check = now + 50;
        if (FILE *f = std::fopen("phase1-pad.txt", "rb"))
        {
            unsigned long long num = 0;
            int count = 0;
            if (std::fscanf(f, "%llu%d", &num, &count) == 2 && num > serial && count > 0 && count <= 32)
            {
                Input q[32]{};
                bool valid = true;
                for (int i = 0; i < count; i++)
                {
                    auto &r = q[i];
                    if (std::fscanf(f, "%d%d%d%d%d%d", &r.ms, &r.mask, &r.x, &r.y, &r.rx, &r.ry) != 6 || r.ms < 30 ||
                        r.ms > 6500 || r.mask < 0 || r.mask > 131071)
                    {
                        valid = false;
                        break;
                    }
                }
                if (valid)
                {
                    serial = num;
                    index = 0;
                    n = count;
                    due = now;
                    std::copy(q, q + count, plan);
                }
            }
            std::fclose(f);
        }
    }
    if (index >= 0 && now >= due)
    {
        if (index == n)
        {
            change(pad, {});
            index = -1;
            return;
        }
        auto q = plan[index++];
        change(pad, q);
        due = now + q.ms;
    }
}
static void start(vise::Host h)
{
    if (attempted)
        return;
    HMODULE s = GetModuleHandleW(L"SDL3.dll");
    if (!s || GetFileAttributesW(L"..\\session.json") == INVALID_FILE_ATTRIBUTES ||
        GetFileAttributesW(L"phase1-pad.txt") == INVALID_FILE_ATTRIBUTES)
        return;
    attempted = true;
#define GET(v, k)                                                                                                      \
    v = reinterpret_cast<decltype(v)>(GetProcAddress(s, "SDL_" #k));                                                   \
    if (!v)                                                                                                            \
    return
    GET(attach, AttachVirtualJoystick);
    GET(detach, DetachVirtualJoystick);
    GET(openPad, OpenJoystick);
    GET(closePad, CloseJoystick);
    GET(button, SetJoystickVirtualButton);
    GET(axis, SetJoystickVirtualAxis);
    Desc d{};
    d.version = sizeof(d);
    d.type = 1;
    d.axes = 6;
    d.buttons = 15;
    d.buttonmask = 32767;
    d.axismask = 63;
    d.name = "Phase One test pad";
    d.update = poll;
    id = attach(&d);
    if (id)
    {
        auto pad = openPad(id);
        if (pad)
        {
            change(pad, {});
            device.store(pad);
        }
    }
    h.log(VISE_LOG_INFO, device ? "[PhaseOnePad] SDL ready" : "[PhaseOnePad] unavailable");
}
static void stop()
{
    auto pad = device.exchange(nullptr);
    if (id)
        detach(id);
    if (pad)
        closePad(pad);
    id = 0;
}
} // namespace Pad

namespace
{
struct Session
{
    vise::Host api;
    vise_handle_t tick{};
    unsigned samples{};
} session;

void VISE_CALL on_tick(void *user, double)
{
    Pad::start(session.api);
    auto &current = *static_cast<Session *>(user);
    // Keep diagnostics bounded even when the real host runs for hours.
    if (current.samples < 2)
    {
        ++current.samples;
        current.api.log(VISE_LOG_INFO, "[PhaseOnePad] native tick");
    }
}
} // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1 *host, vise_plugin_info_v1 *info)
{
    const vise::Host api(host);
    if (auto status = api.check(); status != VISE_OK)
        return status;
    if (session.api)
        return VISE_ERR_ALREADY_REGISTERED;
    if (!host->log || !host->unregister_tick || !api.has_capability("script_tick"))
        return VISE_ERR_NOT_SUPPORTED;

    auto status = vise::fill_info(info, "PhaseOnePad", "0.1.0", "GtaMods");
    if (status != VISE_OK)
        return status;
    session.api = api;
    status = api.register_tick(on_tick, &session, &session.tick);
    if (status != VISE_OK)
    {
        session = {};
        return status;
    }
    api.log(VISE_LOG_INFO, "[PhaseOnePad] native init");
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1 *host)
{
    if (!host || host != session.api.get())
        return;
    Pad::stop();
    if (session.api.unregister_tick(session.tick) == VISE_OK)
        session.api.log(VISE_LOG_INFO, "[PhaseOnePad] native shutdown");
    session = {};
}
