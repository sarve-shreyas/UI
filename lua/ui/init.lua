---@meta

local list_view           = require("ui.list.view")
local list_builder        = require("ui.list.builder")
local auto_window_manager = require("ui.auto_window_manager")

return {
    list = {
        ListView    = list_view.ListView,
        ListBuilder = list_builder.ListBuilder,
    },
    AutoWindowManager = auto_window_manager.AutoWindowManager,
}

