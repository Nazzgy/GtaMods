local T = require("vise_test")

T.test("startup marker appears once", function()
    T.equal(T.log_count("[GtaMods] Luau OK"), 1)
end)
