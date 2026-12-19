local T = require("vise_test")
local Diagnostics = require("dev_diagnostics")

T.test("one diagnostic after five seconds with real per-script profiling", function()
    T.fake("PLAYER::PLAYER_PED_ID", "h", 13)
    T.fake("ENTITY::DOES_ENTITY_EXIST", "b", true)
    T.fake("PED::GET_VEHICLE_PED_IS_USING", "h", 31)
    T.fake_seq("ENTITY::GET_ENTITY_MODEL", "u64", { 123, 456 })
    T.fake("ENTITY::GET_ENTITY_SPEED", "f32", 10.25)
    T.fake("STREAMING::IS_MODEL_VALID", "b", true)
    T.fake("STREAMING::HAS_MODEL_LOADED", "b", false)
    T.wait(4800)
    T.equal(T.log_count("[GtaModsDiag]"), 0)
    T.assert_not_called("ENTITY::GET_ENTITY_MODEL")
    T.wait(400)
    T.equal(T.log_count("[GtaModsDiag]"), 1)
    T.equal(T.log_count("[GtaModsDev]"), 5)
    T.logged('[GtaModsDiag] {"schema":1,"event":"diag","seq":1,"errors":0,"native":true')
    T.logged('"perf":true,"model":"banshee","valid":true,"loaded":false')
    T.logged('"ped":"0x000000000000007B","vehicle":"0x00000000000001C8","mps":10.25')
    T.logged('"avg_us":')
    T.logged('"max_us":')
    T.equal(T.calls("PED::GET_VEHICLE_PED_IS_USING", "h,b"), { { 13, false } })
    T.equal(T.calls("ENTITY::GET_ENTITY_MODEL", "h"), { { 13 }, { 31 } })
    T.equal(T.calls("ENTITY::GET_ENTITY_SPEED", "h"), { { 31 } })
    T.assert_called("STREAMING::IS_MODEL_VALID", 1)
    T.assert_called("STREAMING::HAS_MODEL_LOADED", 1)
    T.assert_not_called("STREAMING::REQUEST_MODEL")
    T.assert_not_called("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED")
end)

T.test("missing bridges emit a complete capability record without speculative reads", function()
    local runtime = { native = { available = function() return false end } }
    T.equal(Diagnostics.line(runtime, 7),
        '[GtaModsDiag] {"schema":1,"event":"diag","seq":7,"errors":0,"native":false,"ui":false,"perf":false,"model":"banshee"}')
end)

T.test("failed profiler and absent player skip model and timing fields", function()
    T.reset()
    local runtime = {
        native = vise.native,
        ui = { available = function() return true end },
        perf = { stats = function() error("unavailable") end },
    }
    T.equal(Diagnostics.line(runtime, 8),
        '[GtaModsDiag] {"schema":1,"event":"diag","seq":8,"errors":0,"native":true,"ui":true,"perf":false,"model":"banshee"}')
    T.assert_not_called("STREAMING::IS_MODEL_VALID")
    T.assert_not_called("STREAMING::HAS_MODEL_LOADED")
end)

T.test("the profiler ignores other scripts and preserves measured zero", function()
    local rows = { { name = "Other", ticks = 1, avg_ms = 25, max_ms = 77 } }
    local runtime = { perf = { stats = function() return { scripts = rows } end } }
    T.equal(string.find(Diagnostics.line(runtime, 1), "avg_us"), nil)
    table.insert(rows, { name = "GtaModsDevTools", ticks = 3, avg_ms = 0.0001, max_ms = 1.2346 })
    local line = Diagnostics.line(runtime, 2)
    T.truthy(string.find(line, '"avg_us":0,"max_us":1235}', 1, true))
end)

T.test("long diagnostics keep exact model hashes and skip whole oversized fields", function()
    local hash = "0xF123456789ABCDEF"
    local native = {
        handle_valid = vise.native.handle_valid,
        available = function() return true end,
        call = function(name, sig, arg)
            if name == "PLAYER::PLAYER_PED_ID" then return T.handle(7) end
            if name == "PED::GET_VEHICLE_PED_IS_USING" then return T.handle(8) end
            if name == "ENTITY::DOES_ENTITY_EXIST" then return true end
            if name == "ENTITY::GET_ENTITY_MODEL" then return hash end
            if name == "ENTITY::GET_ENTITY_SPEED" then return 1e37 end
            if sig == "u64->b" and arg == vise.mm3_64("banshee") then return true end
            error("unexpected native")
        end,
    }
    local runtime = {
        native = native, mm3_64 = vise.mm3_64,
        perf = { stats = function()
            return { scripts = { { name = "GtaModsDevTools", ticks = 1, avg_ms = 1, max_ms = 2 } } }
        end },
    }
    local line = Diagnostics.line(runtime, 1000000000)
    T.truthy(#line <= 255)
    T.equal(line, '[GtaModsDiag] {"schema":1,"event":"diag","seq":1000000000,"errors":0,"native":true,"ui":false,'
        .. '"perf":true,"model":"banshee","valid":true,"loaded":true,"ped":"' .. hash
        .. '","vehicle":"' .. hash .. '","avg_us":1000,"max_us":2000}')
end)
