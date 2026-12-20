local T = require("vise_test")

T.test("Motion stays idle until a shortcut is pressed", function()
    T.wait(500)
    T.assert_not_called("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS")
    T.assert_not_called("STREAMING::REQUEST_COLLISION_AT_COORD")
    T.assert_not_called("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME")
end)
