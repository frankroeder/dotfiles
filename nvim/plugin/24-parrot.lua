if #vim.api.nvim_list_uis() > 0 then
  pcall(vim.cmd.packadd, "fzf-lua")
end

if not require("pack_helpers").add_runtime "~/Documents/luapos/parrot.nvim" then
  return
end

-- Same host as asahi-writing-tools (~/.local.zsh). Ollama's Anthropic Messages subset.
local ollama_url = (os.getenv("ASAHI_WRITING_OLLAMA_URL") or ""):gsub("/+$", "")
local ollama_model = os.getenv("ASAHI_WRITING_OLLAMA_MODEL") or ""
local ollama_key = os.getenv("OLLAMA_TOKEN") or os.getenv("OLLAMA_API_KEY") or "ollama"

local default_opts = {
  providers = {
    -- xai = {
    --   name = "xai",
    --   endpoint = "https://api.x.ai/v1/responses",
    --   model_endpoint = "https://api.x.ai/v1/language-models",
    --   api_key = os.getenv "XAI_API_KEY",
    --   params = {
    --     chat = { temperature = 1.1, top_p = 1 },
    --     command = { temperature = 1.1, top_p = 1 },
    --   },
    --   topic = {
    --     model = "grok-4.3",
    --     params = { max_output_tokens = 64 },
    --   },
    --   models = {
    --     "grok-4.3",
    --     "grok-4.5",
    --     "grok-build-0.1",
    --   },
    -- },
    anthropic = {
      name = "anthropic",
      endpoint = "https://api.anthropic.com/v1/messages",
      model_endpoint = "https://api.anthropic.com/v1/models",
      api_key = os.getenv("ANTHROPIC_API_KEY"),
      params = {
        chat = { max_tokens = 16000 },
        command = { max_tokens = 16000 },
      },
      topic = {
        model = "claude-haiku-5-5",
        params = {
          max_tokens = 1024,
          output_config = { effort = "low" },
        },
      },
      headers = function(self)
        return {
          ["Content-Type"] = "application/json",
          ["x-api-key"] = self.api_key,
          ["anthropic-version"] = "2023-06-01",
        }
      end,
      models = {
        "claude-haiku-5-5",
        "claude-opus-5-5",
        "claude-sonnet-5-5",
      },
      preprocess_payload = function(payload)
        for _, message in ipairs(payload.messages) do
          message.content = message.content:gsub("^%s*(.-)%s*$", "%1")
        end
        if payload.messages[1] and payload.messages[1].role == "system" then
          payload.system = payload.messages[1].content
          table.remove(payload.messages, 1)
        end
        return payload
      end,
    },
    ollama = (ollama_url ~= "" and ollama_model ~= "") and {
      name = "ollama",
      endpoint = ollama_url .. "/v1/messages",
      api_key = ollama_key,
      params = {
        chat = { max_tokens = 16000 },
        command = { max_tokens = 16000 },
      },
      topic = {
        model = ollama_model,
        params = { max_tokens = 64 },
      },
      headers = function(self)
        return {
          ["Content-Type"] = "application/json",
          ["Authorization"] = "Bearer " .. self.api_key,
          ["anthropic-version"] = "2023-06-01",
        }
      end,
      models = { ollama_model },
      preprocess_payload = function(payload)
        for _, message in ipairs(payload.messages) do
          message.content = message.content:gsub("^%s*(.-)%s*$", "%1")
        end
        if payload.messages[1] and payload.messages[1].role == "system" then
          payload.system = payload.messages[1].content
          table.remove(payload.messages, 1)
        end
        return payload
      end,
    } or nil,
    grok = {
      type = "acp",
      name = "grok",
      command = { "grok", "agent", "stdio" },
      cli_command = { "grok" },
      models = { "grok-4.7", "grok-build" },
      always_approve = false,
    },
  },
  cmd_prefix = "Prt",
  user_input_ui = "buffer",
  toggle_target = "",
  command_auto_select_response = true,
  show_context_hints = true,
  model_cache_expiry_hours = 0,
  prompts = {
    ["git commit message"] = [[Given the following git diff, I want you to compose a short git commit message ]]
      .. vim.fn.system "git diff --no-color --no-ext-diff --staged",
  },
  hooks = {
    Complete = function(prt, params)
      local template = [[
        I have the following code from {{filename}}:

        ```{{filetype}}
        {{selection}}
        ```

        Please finish the code above carefully and logically.
        Respond just with the snippet of code that should be inserted."
        ]]
      local model_obj = prt.get_model "command"
      prt.Prompt(params, prt.ui.Target.append, model_obj, nil, template)
    end,
    CompleteFullContext = function(prt, params)
      local template = [[
        I have the following code from {{filename}}:

        ```{{filetype}}
        {{filecontent}}
        ```

        Please look at the following section specifically:
        ```{{filetype}}
        {{selection}}
        ```

        Please finish the code above carefully and logically.
        Respond just with the snippet of code that should be inserted.
        ]]
      local model_obj = prt.get_model "command"
      prt.Prompt(params, prt.ui.Target.append, model_obj, nil, template)
    end,
    CompleteMultiContext = function(prt, params)
      local template = [[
        I have the following code from {{filename}} and other realted files:

        ```{{filetype}}
        {{multifilecontent}}
        ```

        Please look at the following section specifically:
        ```{{filetype}}
        {{selection}}
        ```

        Please finish the code above carefully and logically.
        Respond just with the snippet of code that should be inserted.
        ]]
      local model_obj = prt.get_model "command"
      prt.Prompt(params, prt.ui.Target.append, model_obj, nil, template)
    end,
    Explain = function(prt, params)
      local template = [[
        Your task is to take the code snippet from {{filename}} and explain it with gradually increasing complexity.
        Break down the code's functionality, purpose, and key components.
        The goal is to help the reader understand what the code does and how it works.

        ```{{filetype}}
        {{selection}}
        ```

        Use the markdown format with codeblocks and inline code.
        Explanation of the code above:
        ]]
      local model = prt.get_model "command"
      prt.logger.info("Explaining selection with model: " .. model.name)
      prt.Prompt(params, prt.ui.Target.new, model, nil, template)
    end,
    FixBugs = function(prt, params)
      local template = [[
        You are an expert in {{filetype}}.
        Fix bugs in the below code from {{filename}} carefully and logically:
        Your task is to analyze the provided {{filetype}} code snippet, identify
        any bugs or errors present, and provide a corrected version of the code
        that resolves these issues. Explain the problems you found in the
        original code and how your fixes address them. The corrected code should
        be functional, efficient, and adhere to best practices in
        {{filetype}} programming.

        ```{{filetype}}
        {{selection}}
        ```

        Fixed code:
        ]]
      local model_obj = prt.get_model "command"
      prt.logger.info("Fixing bugs in selection with model: " .. model_obj.name)
      prt.Prompt(params, prt.ui.Target.new, model_obj, nil, template)
    end,
    Optimize = function(prt, params)
      local template = [[
        You are an expert in {{filetype}}.
        Your task is to analyze the provided {{filetype}} code snippet and
        suggest improvements to optimize its performance. Identify areas
        where the code can be made more efficient, faster, or less
        resource-intensive. Provide specific suggestions for optimization,
        along with explanations of how these changes can enhance the code's
        performance. The optimized code should maintain the same functionality
        as the original code while demonstrating improved efficiency.

        ```{{filetype}}
        {{selection}}
        ```

        Optimized code:
        ]]
      local model_obj = prt.get_model "command"
      prt.logger.info("Optimizing selection with model: " .. model_obj.name)
      prt.Prompt(params, prt.ui.Target.new, model_obj, nil, template)
    end,
    UnitTests = function(prt, params)
      local template = [[
        I have the following code from {{filename}}:

        ```{{filetype}}
        {{selection}}
        ```

        Please respond by writing table driven unit tests for the code above.
        ]]
      local model_obj = prt.get_model "command"
      prt.logger.info("Creating unit tests for selection with model: " .. model_obj.name)
      prt.Prompt(params, prt.ui.Target.enew, model_obj, nil, template)
    end,
    Debug = function(prt, params)
      local template = [[
        I want you to act as {{filetype}} expert.
        Review the following code, carefully examine it, and report potential
        bugs and edge cases alongside solutions to resolve them.
        Keep your explanation short and to the point:

        ```{{filetype}}
        {{selection}}
        ```
        ]]
      local model_obj = prt.get_model "command"
      prt.logger.info("Debugging selection with model: " .. model_obj.name)
      prt.Prompt(params, prt.ui.Target.enew, model_obj, nil, template)
    end,
    CommitMsg = function(prt, params)
      local futils = require "parrot.file_utils"
      if futils.find_git_root() == "" then
        prt.logger.warning "Not in a git repository"
        return
      else
        local template = [[
          I want you to act as a commit message generator. I will provide you
          with information about the task and the prefix for the task code, and
          I would like you to generate an appropriate commit message using the
          conventional commit format. Do not write any explanations or other
          words, just reply with the commit message.
          Start with a short headline as summary but then list the individual
          changes in more detail.

          Here are the changes that should be considered by this message:
          ]] .. vim.fn.system "git diff --no-color --no-ext-diff --staged"
        local model_obj = prt.get_model "command"
        prt.Prompt(params, prt.ui.Target.append, model_obj, nil, template)
      end
    end,
    SpellCheck = function(prt, params)
      local chat_prompt = [[
        Your task is to take the text provided and rewrite it into a clear,
        grammatically correct version while preserving the original meaning
        as closely as possible. Correct any spelling mistakes, punctuation
        errors, verb tense issues, word choice problems, and other
        grammatical mistakes.
        ]]
      prt.ChatNew(params, chat_prompt)
    end,
    CodeConsultant = function(prt, params)
      local chat_prompt = [[
          Your task is to analyze the provided {{filetype}} code and suggest
          improvements to optimize its performance. Identify areas where the
          code can be made more efficient, faster, or less resource-intensive.
          Provide specific suggestions for optimization, along with explanations
          of how these changes can enhance the code's performance. The optimized
          code should maintain the same functionality as the original code while
          demonstrating improved efficiency.

          Here is the code
          ```{{filetype}}
          {{filecontent}}
          ```
        ]]
      prt.ChatNew(params, chat_prompt)
    end,
    ProofReader = function(prt, params)
      local chat_prompt = [[
        I want you to act as a proofreader. I will provide you with texts and
        I would like you to review them for any spelling, grammar, or
        punctuation errors. Once you have finished reviewing the text,
        provide me with any necessary corrections or suggestions to improve the
        text. Highlight the corrected fragments (if any) using markdown backticks.

        When you have done that subsequently provide me with a slightly better
        version of the text, but keep close to the original text.

        Finally provide me with an ideal version of the text.

        Whenever I provide you with text, you reply in this format directly:

        ## Corrected text:

        {corrected text, or say "NO_CORRECTIONS_NEEDED" instead if there are no corrections made}

        ## Slightly better text

        {slightly better text}

        ## Ideal text

        {ideal text}
        ]]
      prt.ChatNew(params, chat_prompt)
    end,
  },
}

local keys = {
  { "<C-g>c", "<cmd>PrtChatNew<cr>", mode = { "n", "i" }, desc = "New Chat" },
  { "<C-g>c", ":<C-u>'<,'>PrtChatNew<cr>", mode = { "v" }, desc = "Visual Chat New" },
  { "<C-g>t", "<cmd>PrtChatToggle<cr>", mode = { "n", "i" }, desc = "Toggle Popup Chat" },
  { "<C-g>f", "<cmd>PrtChatFinder<cr>", mode = { "n", "i" }, desc = "Chat Finder" },
  { "<C-g>r", "<cmd>PrtRewrite<cr>", mode = { "n", "i" }, desc = "Inline Rewrite" },
  { "<C-g>r", ":<C-u>'<,'>PrtRewrite<cr>", mode = { "v" }, desc = "Visual Rewrite" },
  {
    "<C-g>j",
    "<cmd>PrtRetry<cr>",
    mode = { "n" },
    desc = "Retry rewrite/append/prepend command",
  },
  { "<C-g>a", "<cmd>PrtAppend<cr>", mode = { "n", "i" }, desc = "Append" },
  { "<C-g>a", ":<C-u>'<,'>PrtAppend<cr>", mode = { "v" }, desc = "Visual Append" },
  { "<C-g>o", "<cmd>PrtPrepend<cr>", mode = { "n", "i" }, desc = "Prepend" },
  { "<C-g>o", ":<C-u>'<,'>PrtPrepend<cr>", mode = { "v" }, desc = "Visual Prepend" },
  { "<C-g>e", ":<C-u>'<,'>PrtEnew<cr>", mode = { "v" }, desc = "Visual Enew" },
  { "<C-g>s", "<cmd>PrtStop<cr>", mode = { "n", "i", "v", "x" }, desc = "Stop" },
  {
    "<C-g>i",
    ":<C-u>'<,'>PrtComplete<cr>",
    mode = { "n", "i", "v", "x" },
    desc = "Complete visual selection",
  },
  { "<C-g>x", "<cmd>PrtContext<cr>", mode = { "n" }, desc = "Open context file" },
  { "<C-g>n", "<cmd>PrtModel<cr>", mode = { "n" }, desc = "Select model" },
  { "<C-g>p", "<cmd>PrtProvider<cr>", mode = { "n" }, desc = "Select provider" },
  { "<C-g>q", "<cmd>PrtAsk<cr>", mode = { "n" }, desc = "Ask a question" },
}

require("parrot").setup(default_opts)
for _, mapping in ipairs(keys) do
  vim.keymap.set(mapping.mode or "n", mapping[1], mapping[2], {
    desc = mapping.desc,
    silent = true,
  })
end
