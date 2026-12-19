local T = require("vise_test")
local Wallet = require("ns_wallet")

-- A write is deliberately applied *before* a simulated timeout or bad reply.
local function fixture(initial)
    local f = { value = initial, writes = 0, calls = 0 }
    local native = {}
    function native.resolve(name)
        if f.absent then return nil end
        if name == "VISE::_ADD_CASH" then return name end
        return nil
    end
    function native.call(name, sig, bucket, delta)
        f.calls += 1
        if name=="VISE::_GET_BANK_BALANCE" then
            f.refreshes=(f.refreshes or 0)+1
            f.refreshOk=sig=="u32->i64" and bucket==1 and delta==nil
            if f.failRefresh then error("HUD offline") end
            return 50000
        end
        if name ~= "VISE::_ADD_CASH" or sig ~= "u32,i64->i64" or bucket ~= 0x96F2DE61 then
            error("Wrong wallet API")
        end
        if delta == 0 then
            if f.writes > 0 and f.failure == "readback" then return f.value + 1 end
            if f.failure == "unavailable" then error("inventory loading") end
            return f.value
        end
        f.writes += 1
        f.value += delta
        if f.failure == "timeout" then error("lost reply") end
        if f.failure == "mismatch" then return f.value - 1 end
        if f.failure == "sentinel" then return -1 end
        return f.value
    end
    return Wallet.new(native), f
end

T.test("HUD refresh is best effort and never a second payment",function()
    local w,f=fixture(600)
    f.failRefresh=true
    local status,cash=w:apply(600,575)
    T.equal(f.refreshes,1)
    T.equal(f.refreshOk,true)
    T.equal(status,"ok")
    T.equal(cash,1175)
    T.equal(f.writes,1)
end)

T.test("cash only, exact debit to zero and credit back", function()
    local w, f = fixture(80)
    T.equal(w:balance(), 80)
    local result, amount = w:apply(80, -80)
    T.equal(result, "ok")
    T.equal(amount, 0)
    result, amount = w:apply(0, 322)
    T.equal(result, "ok")
    T.equal(amount, 322)
    T.equal(f.value, 322)
    T.equal(f.writes, 2)
end)

T.test("unavailable inventory never means zero", function()
    for _, bad in { -1, 0.1, math.huge, 0/0, 1000000000, "100", false } do
        local w, f = fixture(bad)
        local amount, reason = w:balance()
        T.equal(amount, nil)
        T.equal(type(reason), "string")
        T.equal(w:apply(0, 95), "rejected")
        T.equal(f.writes, 0)
    end
    local w, f = fixture(0)
    f.absent = true
    T.equal(w:apply(0, 20), "rejected")
    T.equal(f.calls, 0)
    f.absent = false
    f.failure = "unavailable"
    T.equal(w:apply(0, 20), "rejected")
    T.equal(f.writes, 0)
end)

T.test("reject stale, invalid or unaffordable purchases without a write", function()
    local w, f = fixture(80)
    T.equal(w:apply(81, -20), "rejected")
    T.equal(w:apply(80, -81), "rejected")
    T.equal(w:apply(80, 0), "rejected")
    T.equal(w:apply(80, 1.1), "rejected")
    T.equal(w:apply(nil, 1), "rejected")
    T.equal(w:apply(80, math.huge), "rejected")
    T.equal(w:apply(80, "1"), "rejected")
    T.equal(f.writes, 0)
end)

T.test("pocket cash limit protects sales without blocking spending", function()
    local w, f = fixture(19990)
    T.equal(w:apply(19990, 11), "rejected")
    T.equal(f.writes, 0)
    T.equal(w:apply(19990, 10), "ok")
    T.equal(f.value, 20000)
    f.value = 23000
    T.equal(w:apply(23000, -40), "ok")
    T.equal(f.value, 22960)
end)

T.test("never repeat or reverse a potentially completed transfer", function()
    for _, mode in { "timeout", "mismatch", "readback", "sentinel" } do
        local w, f = fixture(400)
        f.failure = mode
        local result, reason = w:apply(400, -160)
        T.equal(result, "uncertain")
        T.equal(type(reason), "string")
        T.equal(f.writes, 1)
        T.equal(f.value, 240)
    end
end)
