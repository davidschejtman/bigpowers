#!/bin/sh
# Inject the tools-first reminder into every prompt (Cursor beforeSubmitPrompt).
cat > /dev/null
printf '%s\n' '{"continue":true,"additional_context":"Before acting on this message: check which tools, MCP servers, skills and subagents are available in this session, pick the ones that best fit this specific problem (prefer specialized tools over generic shell), and briefly state which you chose and why."}'
