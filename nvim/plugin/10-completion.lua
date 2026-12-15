local pack = require "pack_helpers"
local gh = pack.gh

local function blink_fuzzy_lib_extension()
  if jit.os:lower() == "mac" or jit.os:lower() == "osx" then
    return ".dylib"
  end
  if jit.os:lower() == "windows" then
    return ".dll"
  end
  return ".so"
end

local function build_blink_fuzzy(path)
  if vim.fn.executable "cargo" ~= 1 then
    pack.notify("cargo is not available, skipping blink.cmp build", vim.log.levels.WARN)
    return false
  end

  local result = vim.system({ "cargo", "build", "--release" }, { cwd = path, text = true }):wait()
  if result.code ~= 0 then
    local output = result.stderr ~= "" and result.stderr or result.stdout
    pack.notify(("blink.cmp build failed:\n%s"):format(output))
    return false
  end

  return true
end

local function ensure_blink_fuzzy(path)
  local lib =
    vim.fs.joinpath(path, "target", "release", "libblink_cmp_fuzzy" .. blink_fuzzy_lib_extension())
  if vim.uv.fs_stat(lib) then
    return
  end

  build_blink_fuzzy(path)
end

vim.api.nvim_create_autocmd("PackChanged", {
  desc = "Handle blink.cmp installs and updates",
  group = vim.api.nvim_create_augroup("blink-cmp-pack-changed-handler", { clear = true }),
  callback = function(event)
    if event.data.spec.name ~= "blink.cmp" then
      return
    end

    if event.data.kind ~= "install" and event.data.kind ~= "update" then
      return
    end

    build_blink_fuzzy(event.data.path)
  end,
})

vim.pack.add {
  { src = gh "L3MON4D3/LuaSnip", version = vim.version.range "2.x" },
  gh "archie-judd/blink-cmp-words",
  gh "folke/lazydev.nvim",
  { src = gh "saghen/blink.cmp", version = vim.version.range "1.*" },
}

do
  local blink = vim.pack.get({ "blink.cmp" }, { info = false })[1]
  if blink then
    ensure_blink_fuzzy(blink.path)
  end
end

do
  local status_ok, luasnip = pcall(require, "luasnip")
  if status_ok then
    local lua = require "luasnip.loaders.from_lua"

    luasnip.setup {
      update_events = "TextChanged,TextChangedI",
      delete_check_events = "TextChanged",
      ext_opts = {
        [require("luasnip.util.types").choiceNode] = {
          active = {
            virt_text = { { "choiceNode", "Comment" } },
          },
        },
      },
      ext_prio_increase = 1,
      enable_autosnippets = true,
      store_selection_keys = "<Tab>",
      ft_func = require("luasnip.extras.filetype_functions").from_cursor,
    }

    luasnip.filetype_extend("zsh", { "sh" })
    luasnip.filetype_extend("typescript", { "javascript" })
    luasnip.filetype_extend("svelte", { "javascript" })

    lua.load { paths = vim.fn.stdpath "config" .. "/snippets/" }

    vim.cmd [[command! LuaSnipEdit :lua require("luasnip.loaders").edit_snippet_files()]]
    vim.cmd [[command! LuaSnipReload :lua require("luasnip.loaders.from_lua").load({paths = vim.fn.stdpath("config") .. "/snippets/"})]]

    vim.keymap.set({ "i", "s" }, "<C-J>", function()
      require("luasnip").jump(1)
    end, { desc = "LuaSnip forward jump" })

    vim.keymap.set({ "i", "s" }, "<C-K>", function()
      require("luasnip").jump(-1)
    end, { desc = "LuaSnip backward jump" })

    vim.keymap.set({ "i", "s" }, "<C-L>", function()
      require("luasnip").expand()
    end, { desc = "LuaSnip expand" })
  end
end

require("lazydev").setup {
  library = {
    -- vim.fs.normalize(vim.fn.expand "~/Documents/luapos/parrot.nvim"),
    { path = "${3rd}/luv/library", words = { "vim%.uv" } },
    { path = "snacks.nvim", words = { "Snacks" } },
  },
}

local blink_fuzzy_implementation = vim.fn.executable "cargo" == 1 and "prefer_rust" or "lua"
local function ensure_blink_frecency_state()
  local state_root = vim.fn.stdpath "state"
  local base_dir = vim.fs.joinpath(state_root, "blink", "cmp")
  local frecency_path = vim.fs.joinpath(base_dir, "frecency.db")
  local legacy_path = vim.fs.joinpath(base_dir, "frecency.dat")

  vim.fn.mkdir(base_dir, "p")
  if vim.fn.isdirectory(legacy_path) == 1 then
    vim.fn.delete(legacy_path, "rf")
  end

  return frecency_path
end

local blink_frecency_path = ensure_blink_frecency_state()

require("blink.cmp").setup {
  keymap = {
    preset = "enter",
    ["<Tab>"] = { "select_next", "snippet_forward", "fallback" },
    ["<S-Tab>"] = { "select_prev", "snippet_backward", "fallback" },
    ["<Up>"] = {},
    ["<Down>"] = {},
    ["<C-J>"] = {},
    ["<C-K>"] = {},
  },
  enabled = function()
    return vim.bo.buftype ~= "prompt" and vim.bo.buftype ~= "oil" and vim.b.completion ~= false
  end,
  snippets = {
    preset = "luasnip",
    jump = function(direction)
      require("luasnip").change_choice(direction)
    end,
  },
  completion = {
    keyword = {
      range = "full",
    },
    list = {
      max_items = 100,
      selection = {
        preselect = false,
      },
    },
    accept = {
      auto_brackets = {
        enabled = true,
      },
    },
    menu = {
      auto_show = true,
      draw = {
        treesitter = { "lsp" },
      },
    },
    documentation = {
      auto_show = true,
      auto_show_delay_ms = 150,
    },
    ghost_text = { enabled = false },
  },
  signature = {
    enabled = true,
  },
  appearance = {
    use_nvim_cmp_as_default = true,
    kind_icons = {
      Boolean = "",
      Class = "󰠱",
      Color = "󰏘",
      Constant = "󰏿",
      Constructor = "",
      Enum = "",
      EnumMember = "",
      Event = "",
      Field = "󰜢",
      File = "󰈙",
      Folder = "󰉋",
      Function = "󰡱",
      Interface = "",
      Keyword = "󰌋",
      Method = "󰆧",
      Module = "",
      Namespace = "",
      Operator = "󰆕",
      Property = "󰜢",
      Reference = "󰈇",
      Snippet = "",
      Struct = "󰙅",
      TypeParameter = "󰬛",
      Unit = "󰑭",
      Value = "󰎠",
      Variable = "󰀫",
    },
  },
  cmdline = {
    enabled = true,
    completion = {
      menu = { auto_show = true },
    },
  },
  fuzzy = {
    implementation = blink_fuzzy_implementation,
    frecency = { path = blink_frecency_path },
  },
  sources = {
    default = function()
      local success, node = pcall(vim.treesitter.get_node)
      if
        success
        and node
        and vim.tbl_contains({ "comment", "line_comment", "block_comment" }, node:type())
      then
        return { "buffer" }
      end

      if vim.bo.filetype == "tex" or vim.bo.filetype == "bib" then
        return { "buffer", "omni", "snippets", "thesaurus" }
      end

      local providers = { "lsp", "snippets", "path", "buffer" }
      if package.loaded.parrot then -- local checkout only (plugin/24-parrot.lua)
        table.insert(providers, "parrot")
      end
      if vim.bo.filetype == "lua" then
        table.insert(providers, "lazydev")
      end
      if vim.bo.filetype == "markdown" then
        table.insert(providers, "markdown")
        table.insert(providers, "thesaurus")
      end
      return providers
    end,
    providers = {
      path = {
        opts = {
          show_hidden_files_by_default = true,
        },
      },
      buffer = {
        min_keyword_length = 2,
        max_items = 5,
      },
      lsp = {
        min_keyword_length = 2,
        fallbacks = { "lazydev" },
      },
      markdown = {
        name = "RenderMarkdown",
        module = "render-markdown.integ.blink",
        fallbacks = { "lsp" },
      },
      lazydev = {
        name = "LazyDev",
        module = "lazydev.integrations.blink",
        score_offset = 100,
      },
      parrot = {
        module = "parrot.completion.blink",
        name = "parrot",
        score_offset = 20,
        transform_items = function(_, items)
          for _, item in ipairs(items) do
            item.kind_icon = "🦜"
            item.kind_name = "parrot"
          end
          return items
        end,
      },
      thesaurus = {
        name = "blink-cmp-words",
        module = "blink-cmp-words.thesaurus",
        opts = {
          score_offset = 0,
          definition_pointers = { "!", "&", "^" },
        },
      },
    },
  },
}
