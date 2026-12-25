local diagnostic_icons = {
  ERROR = "",
  WARN = "",
  INFO = "",
  HINT = "",
}

-- Disable inlay hints initially (toggle with ToggleInlayHints).
vim.g.inlay_hints = false

-- LSP servers whose completionProvider should be disabled to prevent
-- blocking blink.cmp's task.all across all completion clients.
local completion_disabled_servers = { "tailwindcss", "angularls" }

local function on_attach(client, bufnr)
  -- Disable completionProvider for slow/problematic LSP servers.
  if vim.tbl_contains(completion_disabled_servers, client.name) then
    client.server_capabilities.completionProvider = nil
  end

  ---@param lhs string
  ---@param rhs string|function
  ---@param opts string|vim.keymap.set.Opts
  ---@param mode? string|string[]
  local function keymap(lhs, rhs, opts, mode)
    mode = mode or "n"
    ---@cast opts vim.keymap.set.Opts
    opts = type(opts) == "string" and { desc = opts } or opts
    opts.buffer = bufnr
    vim.keymap.set(mode, lhs, rhs, opts)
  end

  keymap("[d", function()
    vim.diagnostic.jump { count = -1 }
  end, "Previous diagnostic")
  keymap("]d", function()
    vim.diagnostic.jump { count = 1 }
  end, "Next diagnostic")
  keymap("[e", function()
    vim.diagnostic.jump { count = -1, severity = vim.diagnostic.severity.ERROR }
  end, "Previous error")
  keymap("]e", function()
    vim.diagnostic.jump { count = 1, severity = vim.diagnostic.severity.ERROR }
  end, "Next error")

  -- Document color support (Neovim 0.11+)
  if vim.lsp.document_color then
    vim.lsp.document_color.enable(true, { bufnr = bufnr })
    if client:supports_method("textDocument/documentColor", bufnr) then
      keymap("grc", function()
        vim.lsp.document_color.color_presentation()
      end, "Document color presentation", { "n", "x" })
    end
  end

  if client:supports_method("textDocument/codeAction", bufnr) then
    keymap("<leader>ca", vim.lsp.buf.code_action, "LSP code action")
    keymap("<leader>qf", function()
      vim.lsp.buf.code_action {
        context = { only = { "quickfix" } },
      }
    end, "LSP quickfix action")

    keymap("<leader>lf", function()
      local has_generic_linter = false

      for _, attached_client in ipairs(vim.lsp.get_clients { bufnr = bufnr }) do
        local command
        if attached_client.name == "eslint" then
          command = "eslint.applyAllFixes"
        elseif attached_client.name == "stylelint_lsp" then
          command = "stylelint.applyAutoFixes"
        elseif attached_client:supports_method("textDocument/codeAction", bufnr) then
          has_generic_linter = true
        end

        if command then
          attached_client:request("workspace/executeCommand", {
            command = command,
            arguments = {
              {
                uri = vim.uri_from_bufnr(bufnr),
                version = vim.lsp.util.buf_versions[bufnr],
              },
            },
          }, nil, bufnr)
        end
      end

      if has_generic_linter then
        vim.lsp.buf.code_action {
          context = { only = { "source.fixAll" } },
          filter = function(_, client_id)
            local candidate = vim.lsp.get_client_by_id(client_id)
            return candidate and candidate.name ~= "eslint" and candidate.name ~= "stylelint_lsp"
          end,
        }
      end
    end, "Fix all lint issues")
  elseif client.name == "eslint" or client.name == "stylelint_lsp" then
    keymap("<leader>lf", function()
      local command = client.name == "eslint" and "eslint.applyAllFixes" or "stylelint.applyAutoFixes"
      client:request("workspace/executeCommand", {
        command = command,
        arguments = {
          {
            uri = vim.uri_from_bufnr(bufnr),
            version = vim.lsp.util.buf_versions[bufnr],
          },
        },
      }, nil, bufnr)
    end, "Fix all lint issues")
  end

  if client:supports_method("textDocument/references", bufnr) then
    keymap("grr", function()
      Snacks.picker.lsp_references()
    end, "LSP references")
  end

  if client:supports_method("textDocument/typeDefinition", bufnr) then
    keymap("gy", function()
      Snacks.picker.lsp_type_definitions()
    end, "Go to type definition")
  end

  if client:supports_method("textDocument/documentSymbol", bufnr) then
    keymap("<leader>fs", function()
      Snacks.picker.lsp_symbols()
    end, "Document symbols")
  end

  if client:supports_method("textDocument/definition", bufnr) then
    keymap("gd", function()
      Snacks.picker.lsp_definitions()
    end, "Go to definition")
  end

  if client:supports_method("textDocument/signatureHelp", bufnr) then
    keymap("<C-k>", function()
      -- Close the completion menu first (if open).
      if require("blink.cmp.completion.windows.menu").win:is_open() then
        require("blink.cmp").hide()
      end

      vim.lsp.buf.signature_help()
    end, "Signature help", "i")
  end

  if client:supports_method("textDocument/documentHighlight", bufnr) then
    local under_cursor_highlights_group = vim.api.nvim_create_augroup("user/cursor_highlights", { clear = false })
    vim.api.nvim_clear_autocmds({ group = under_cursor_highlights_group, buffer = bufnr })
    vim.api.nvim_create_autocmd({ "CursorHold", "InsertLeave" }, {
      group = under_cursor_highlights_group,
      desc = "Highlight references under the cursor",
      buffer = bufnr,
      callback = vim.lsp.buf.document_highlight,
    })
    vim.api.nvim_create_autocmd({ "CursorMoved", "InsertEnter", "BufLeave" }, {
      group = under_cursor_highlights_group,
      desc = "Clear highlight references",
      buffer = bufnr,
      callback = vim.lsp.buf.clear_references,
    })
  end

  require("configs.lsp.purescript").on_attach(client, bufnr, keymap)

  if client:supports_method("textDocument/inlayHint", bufnr) then
    local inlay_hints_group = vim.api.nvim_create_augroup("user/toggle_inlay_hints", { clear = false })
    vim.api.nvim_clear_autocmds({ group = inlay_hints_group, buffer = bufnr })

    if vim.g.inlay_hints then
      -- Initial inlay hint display.
      -- Idk why but without the delay inlay hints aren't displayed at the very start.
      vim.defer_fn(function()
        local mode = vim.api.nvim_get_mode().mode
        vim.lsp.inlay_hint.enable(mode == "n" or mode == "v", { bufnr = bufnr })
      end, 500)
    end

    vim.api.nvim_create_autocmd("InsertEnter", {
      group = inlay_hints_group,
      desc = "Enable inlay hints",
      buffer = bufnr,
      callback = function()
        if vim.g.inlay_hints then
          vim.lsp.inlay_hint.enable(false, { bufnr = bufnr })
        end
      end,
    })

    vim.api.nvim_create_autocmd("InsertLeave", {
      group = inlay_hints_group,
      desc = "Disable inlay hints",
      buffer = bufnr,
      callback = function()
        if vim.g.inlay_hints then
          vim.lsp.inlay_hint.enable(true, { bufnr = bufnr })
        end
      end,
    })
  end

  -- Add "Fix all" command for linters.
  if client.name == "eslint" or client.name == "stylelint_lsp" then
    vim.keymap.set("n", "<leader>cl", function()
      if not client then
        return
      end

      client:request("workspace/executeCommand", {
        command = client.name == "eslint" and "eslint.applyAllFixes" or "stylelint.applyAutoFixes",
        arguments = {
          {
            uri = vim.uri_from_bufnr(bufnr),
            version = vim.lsp.util.buf_versions[bufnr],
          },
        },
      }, nil, bufnr)
    end, {
      desc = string.format("Fix all %s errors", client.name == "eslint" and "ESLint" or "Stylelint"),
      buffer = bufnr,
    })
  end
end

-- Define the diagnostic signs.
for severity, icon in pairs(diagnostic_icons) do
  local hl = "DiagnosticSign" .. severity:sub(1, 1) .. severity:sub(2):lower()
  vim.fn.sign_define(hl, { text = icon, texthl = hl })
end

-- Diagnostic configuration.
vim.diagnostic.config {
  status = {
    text = {
      [vim.diagnostic.severity.ERROR] = diagnostic_icons.ERROR,
      [vim.diagnostic.severity.WARN] = diagnostic_icons.WARN,
      [vim.diagnostic.severity.INFO] = diagnostic_icons.INFO,
      [vim.diagnostic.severity.HINT] = diagnostic_icons.HINT,
    },
  },
  virtual_text = {
    prefix = "",
    spacing = 2,
    format = function(diagnostic)
      -- Use shorter, nicer names for some sources:
      local special_sources = {
        ["Lua Diagnostics."] = "lua",
        ["Lua Syntax Check."] = "lua",
      }

      local message = diagnostic_icons[vim.diagnostic.severity[diagnostic.severity]]
      if diagnostic.source then
        message = string.format("%s %s", message, special_sources[diagnostic.source] or diagnostic.source)
      end
      if diagnostic.code then
        message = string.format("%s[%s]", message, diagnostic.code)
      end

      return message .. " "
    end,
  },
  float = {
    source = "if_many",
    -- Show severity icons as prefixes.
    prefix = function(diag)
      local level = vim.diagnostic.severity[diag.severity]
      local prefix = string.format(" %s ", diagnostic_icons[level])
      return prefix, "Diagnostic" .. level:gsub("^%l", string.upper)
    end,
  },
  -- Disable signs in the gutter.
  virtual_lines = { only_current_line = true },
  signs = false,
}

-- Override the virtual text diagnostic handler so that the most severe diagnostic is shown first.
local show_handler = assert(vim.diagnostic.handlers.virtual_text.show)
local hide_handler = vim.diagnostic.handlers.virtual_text.hide
vim.diagnostic.handlers.virtual_text = {
  show = function(ns, bufnr, diagnostics, opts)
    table.sort(diagnostics, function(diag1, diag2)
      return diag1.severity > diag2.severity
    end)
    return show_handler(ns, bufnr, diagnostics, opts)
  end,
  hide = hide_handler,
}

-- hover.nvim handles K/hover — only override signature_help sizing here.
-- local signature_help = vim.lsp.buf.signature_help
---@diagnostic disable-next-line: duplicate-set-field
-- vim.lsp.buf.signature_help = function()
--   return signature_help {
--     max_height = math.floor(vim.o.lines * 0.5),
--     max_width = math.floor(vim.o.columns * 0.4),
--   }
-- end

-- Update mappings when registering dynamic capabilities.
local register_capability = vim.lsp.handlers["client/registerCapability"]
vim.lsp.handlers["client/registerCapability"] = function(err, res, ctx)
  local result = register_capability(err, res, ctx)
  local client = vim.lsp.get_client_by_id(ctx.client_id)
  if not client then
    return result
  end

  -- Dynamic registrations can arrive after attach. Reconfigure every buffer
  -- owned by this client; the current buffer is not necessarily one of them.
  for bufnr in pairs(client.attached_buffers) do
    if vim.api.nvim_buf_is_valid(bufnr) then
      on_attach(client, bufnr)
    end
  end

  return result
end

vim.api.nvim_create_autocmd("LspAttach", {
  desc = "Configure LSP keymaps",
  callback = function(args)
    local client = vim.lsp.get_client_by_id(args.data.client_id)

    -- I don't think this can happen but it's a wild world out there.
    if not client then
      return
    end

    on_attach(client, args.buf)
  end,
})

-- Set up LSP servers.
-- Extend neovim's client capabilities with the completion ones.
vim.lsp.config("*", { capabilities = require("blink.cmp").get_lsp_capabilities(nil, true) })

-- Standalone dotfiles use the local native LSP configs directly. NVF sets
-- this flag and owns activation through its explicit ryan.nvim.lspServers list.
if not vim.g.ryan_nvim_lsp_registry then
  local config_lsp_dir = vim.fn.stdpath "config" .. "/lsp"
  local servers = vim
    .iter(vim.api.nvim_get_runtime_file("lsp/*.lua", true))
    :filter(function(file)
      local server = vim.fn.fnamemodify(file, ":t:r")
      return vim.startswith(file, config_lsp_dir) and server ~= "hls"
    end)
    :map(function(file)
      return vim.fn.fnamemodify(file, ":t:r")
    end)
    :totable()
  vim.lsp.enable(servers)
end

-- HACK: Override buf_request to ignore notifications from LSP servers that don't implement a method.
local buf_request = vim.lsp.buf_request
---@diagnostic disable-next-line: duplicate-set-field
vim.lsp.buf_request = function(bufnr, method, params, handler)
  return buf_request(bufnr, method, params, handler, function() end)
end
