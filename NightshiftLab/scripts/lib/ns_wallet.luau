-- VISE 0.9.0, core/include/vise/cash.hpp. A zero delta reads the local wallet.
local ADD_CASH = "VISE::_ADD_CASH"
local SIGNATURE = "u32,i64->i64"
local WALLET = 0x96F2DE61
local API_MAX = 999999999
-- Build 1.0.2.1: normal purchases can fail when pocket cash exceeds $20k.
-- https://kerosene.gg/research/player/cash/  Allow spending any existing excess.
local POCKET_LIMIT = 20000
local MISSING = "Wallet unavailable."
local UNCERTAIN = "Payment unconfirmed. Do not retry."

local Wallet = {}
Wallet.__index = Wallet

local function integer(value)
    return type(value) == "number" and math.abs(value) <= API_MAX and value % 1 == 0
end

function Wallet.new(native)
    return setmetatable({ native = native }, Wallet)
end

function Wallet:balance()
    local api = self.native
    if not api or not api.resolve or not api.call then return nil, MISSING end
    local resolved, target = pcall(api.resolve, ADD_CASH)
    if not resolved or not target then return nil, MISSING end
    local ok, amount = pcall(api.call, ADD_CASH, SIGNATURE, WALLET, 0)
    if not ok or not integer(amount) or amount < 0 then return nil, MISSING end
    return amount
end

function Wallet:apply(before, delta)
    if not integer(before) or before < 0 or not integer(delta) or delta == 0 then
        return "rejected", "Invalid amount."
    end
    local expected = before + delta
    if expected < 0 then return "rejected", "Not enough cash." end
    if delta > 0 and expected > POCKET_LIMIT then
        return "rejected", "Wallet limit is $20,000. Deposit some cash first."
    end
    local current, reason = self:balance()
    if current == nil then return "rejected", reason end
    if current ~= before then return "rejected", "Cash balance changed. Confirm again." end

    -- Exactly one booking. An exception can be raised after the game took the
    -- money, so never retry or compensate here. The caller retains the journal.
    local ok, result = pcall(self.native.call, ADD_CASH, SIGNATURE, WALLET, delta)
    if not ok or result ~= expected or self:balance() ~= expected then
        return "uncertain", UNCERTAIN
    end
    -- VISE 0.9 may leave the HUD stale after a successful wallet booking.
    -- Request a display refresh only. The bank total is not the wallet balance.
    pcall(self.native.call, "VISE::_GET_BANK_BALANCE", "u32->i64", 1)
    return "ok", expected
end

return Wallet
