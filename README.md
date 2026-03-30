# UI Plugin for Neovim

A lightweight UI library for Neovim inspired by Flutter's `ListView` and `ListBuilder`.

## Installation

Add this directory to your Neovim runtime path or use your favorite plugin manager.

## Usage

### ListView

Renders a static list of items.

```lua
local ui = require("ui")

ui.ListView({
    children = { "Item 1", "Item 2", "Item 3" },
    -- Global keymaps (apply to the whole buffer)
    keymaps = {
        ["<Esc>"] = function() vim.api.nvim_win_close(0, true) end,
        ["<CR>"] = function(state) 
            print("Pressed Enter in the list!") 
        end
    },
    -- Item keymaps (apply to the currently selected item)
    item_keymaps = {
        ["<Space>"] = function(item, index)
            print("Selected item " .. index .. ": " .. item)
        end
    }
})
```

### ListBuilder

Generates items dynamically (useful for long lists).

```lua
local ui = require("ui")

ui.ListBuilder({
    item_count = 100,
    item_builder = function(index)
        return "Item " .. index
    end,
    keymaps = {
        ["q"] = function() vim.api.nvim_win_close(0, true) end
    },
    item_keymaps = {
        ["<CR>"] = function(item, index)
            print("Selected: " .. item)
        end
    }
})
```
