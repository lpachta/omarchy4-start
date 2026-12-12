#!/usr/bin/env bash
# Omarchy 4 personal setup script
#
# Turns a fresh Omarchy installation into this machine's personal setup.
# Based on the checklist in "Obsidian Vault/1. Prchavé poznámky/Omarchy Quattro Start.md"
# and the follow-up list in "~/Documents/omarchy-start.md".
#
# Idempotent: safe to re-run. Uses omarchy CLI commands where possible.
# Requires: a sudo user on Omarchy (Hyprland optional for hyprctl reload at the end).
#
# Usage:
#   ./omarchy4-setup.sh              # pick steps from a numbered list, confirm once
#   ./omarchy4-setup.sh --noconfirm  # run every step unattended
#   ./omarchy4-setup.sh --list       # print the numbered step list
#   DRY_RUN=true ./omarchy4-setup.sh # preview commands without executing them

set -euo pipefail

DRY_RUN="${DRY_RUN:-false}"
ASSUME_YES=false
STEP_CONFIRMED=false
SELECTED=()

GITHUB_EMAIL="lukin.pachta@proton.me"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
info()  { printf '\033[1;38;5;75m>>\033[0m %s\n' "$*"; }
ok()    { printf '\033[1;38;5;114m  ✓\033[0m %s\n' "$*"; }
skip()  { printf '\033[1;38;5;243m  - %s\033[0m\n' "$*"; }
warn()  { printf '\033[1;38;5;214m  ! %s\033[0m\n' "$*"; }

run() {
  if [[ "$DRY_RUN" == true ]]; then
    printf '\033[1;38;5;243m  [dry-run] %s\033[0m\n' "$*"
  else
    "$@"
  fi
}

# Ask for confirmation the omarchy way (gum confirm, themed by the active theme).
# The one-time step-list confirmation sets STEP_CONFIRMED, so the individual
# steps no longer prompt; --noconfirm/DRY_RUN do the same. Otherwise require an
# interactive terminal so a piped/CI run cannot make changes silently. Pass
# "true" as the second argument to make Enter answer Yes (pacman-style).
confirm() {
  local prompt="$1" default_yes="${2:-false}"
  if [[ "$STEP_CONFIRMED" == true || "$ASSUME_YES" == true || "$DRY_RUN" == true ]]; then
    return 0
  fi
  if [[ -t 0 && -t 1 ]] && command -v gum &>/dev/null; then
    if [[ "$default_yes" == true ]]; then
      gum confirm --default "$prompt"
    else
      gum confirm "$prompt"
    fi
  else
    warn "refusing to continue without confirmation; re-run with --noconfirm"
    exit 1
  fi
}

write_file() {
  local file="$1"
  if [[ "$DRY_RUN" == true ]]; then
    printf '\033[1;38;5;243m  [dry-run] write %s\033[0m\n' "$file"
    cat
  else
    cat > "$file"
  fi
}

append_file() {
  local file="$1"
  if [[ "$DRY_RUN" == true ]]; then
    printf '\033[1;38;5;243m  [dry-run] append %s\033[0m\n' "$file"
    cat
  else
    cat >> "$file"
  fi
}

write_file_sudo() {
  local file="$1"
  if [[ "$DRY_RUN" == true ]]; then
    printf '\033[1;38;5;243m  [dry-run] write %s (sudo)\033[0m\n' "$file"
    cat
  else
    sudo bash -c 'cat > "$1"' _ "$file"
  fi
}

# Export the active theme's gum styling so prompts match the theme even after a
# theme switch (the session environment is captured once at login).
if command -v omarchy-restart-gum &>/dev/null; then
  # shellcheck disable=SC1091
  source omarchy-restart-gum 2>/dev/null || true
fi

# ---------------------------------------------------------------------------
# Chromium extension IDs
# ---------------------------------------------------------------------------
EXTENSION_IDS=(
  "ghmbeldphafepmbegfdlkpapadhbakde" # Proton Pass
  "ddkjiahejlhfcafbddmgiahcphecmpfh" # uBlock Origin Lite
  "mnjggcdmjocbbbhaepdhchncahnbgone" # SponsorBlock
  "khncfooichmfjbepaaaebmommgaepoid" # Unhook
  "ccnheoamhddmjhgpmgganjnibcnhkndp" # Vimium
  "eimadpbcbfnmbkopoojfekhnkhdbieeh" # Dark Reader
)

# ---------------------------------------------------------------------------
# 1. Remove all preinstalled apps
# ---------------------------------------------------------------------------
step_remove_preinstalls() {
  info "1. Remove all preinstalled apps"
  if [[ -f "$HOME/.local/state/omarchy/preinstalls-removed" ]]; then
    skip "preinstalls already removed"
    return 0
  fi
  confirm "Remove all preinstalled apps?" || { skip "skipped"; return 0; }
  run omarchy remove preinstalls
}

# ---------------------------------------------------------------------------
# 2. Install browser extensions + DuckDuckGo default search engine
#    Plus: disable the Chromium password manager, disable smooth scrolling
#    (for Vimium) -- Chromium managed policy
# ---------------------------------------------------------------------------
step_chromium_policies() {
  info "2. Chromium policies (DuckDuckGo + extensions + privacy)"

  local policy_dir="/etc/chromium/policies/managed"
  local policy_file="$policy_dir/omarchy-setup.json"

  local ext_json=""
  local total=${#EXTENSION_IDS[@]} i=0
  for id in "${EXTENSION_IDS[@]}"; do
    i=$((i + 1))
    if (( i < total )); then
      ext_json+="    \"$id\": {\"installation_mode\": \"force_installed\", \"update_url\": \"https://clients2.google.com/service/update2/crx\"},\n"
    else
      ext_json+="    \"$id\": {\"installation_mode\": \"force_installed\", \"update_url\": \"https://clients2.google.com/service/update2/crx\"}\n"
    fi
  done

  confirm "Write Chromium managed policies (search, extensions, no password manager, no smooth scroll)?" || { skip "skipped"; return 0; }

  run sudo mkdir -p "$policy_dir"
  local policy_json
  policy_json=$(printf '{\n  "DefaultSearchProviderEnabled": true,\n  "DefaultSearchProviderName": "DuckDuckGo",\n  "DefaultSearchProviderIconURL": "https://duckduckgo.com/favicon.ico",\n  "DefaultSearchProviderEncodings": ["UTF-8"],\n  "DefaultSearchProviderSearchURL": "https://duckduckgo.com/?q={searchTerms}",\n  "DefaultSearchProviderSuggestURL": "https://duckduckgo.com/ac/?q={searchTerms}&type=list",\n  "DefaultSearchProviderNewTabURL": "https://duckduckgo.com/chrome_newtab",\n  "PasswordManagerEnabled": false,\n  "PasswordLeakDetectionEnabled": false,\n  "AutofillAddressEnabled": false,\n  "AutofillCreditCardEnabled": false,\n  "SmoothScrollingEnabled": false,\n  "ExtensionSettings": {\n%b\n  }\n}\n' "$ext_json")
  printf '%s\n' "$policy_json" | write_file_sudo "$policy_file"
  ok "wrote $policy_file"
}

# ---------------------------------------------------------------------------
# 3. Install web apps (auto-fetch site icons so launcher images are not broken)
# ---------------------------------------------------------------------------
step_web_apps() {
  info "3. Install web apps (auto-fetched icons)"
  confirm "Install web apps (GitHub, Discord, WhatsApp, YouTube)?" || { skip "skipped"; return 0; }

  local apps=("GitHub:https://github.com/" "Discord:https://discord.com/app" "WhatsApp:https://web.whatsapp.com/" "YouTube:https://youtube.com/")
  local icon_dir="$HOME/.local/share/icons/hicolor"
  for entry in "${apps[@]}"; do
    local name="${entry%%:*}"
    local url="${entry#*:}"
    local desktop="$HOME/.local/share/applications/$name.desktop"
    local slug="${name,,}"

    # A web app is only "installed" if its launcher and its downloaded icon both
    # exist. The old script passed the app name as the icon, which resolved to
    # nothing and left the launcher with a broken image.
    if [[ -f "$desktop" ]] && ls "$icon_dir"/*/apps/"$slug".* &>/dev/null; then
      skip "$name web app already installed"
      continue
    fi

    [[ -f "$desktop" ]] && run rm -f "$desktop"
    # Empty icon argument -> omarchy fetches the site's own favicon.
    run omarchy webapp install "$name" "$url" "" && ok "installed $name web app"
  done
}

# ---------------------------------------------------------------------------
# 4. Install desktop apps
# ---------------------------------------------------------------------------
step_desktop_apps() {
  info "4. Install desktop apps"
  confirm "Install desktop apps (anki, obsidian, libreoffice, signal, felix-rs)?" || { skip "skipped"; return 0; }
  for pkg in anki obsidian libreoffice-fresh signal-desktop felix-rs; do
    if pacman -Qi "$pkg" &>/dev/null; then
      skip "$pkg already installed"
    else
      run omarchy pkg add "$pkg"
    fi
  done
}

# ---------------------------------------------------------------------------
# 5. Remove ufw-docker and docker
# ---------------------------------------------------------------------------
step_docker() {
  info "5. Remove docker"
  confirm "Remove docker and ufw-docker?" || { skip "skipped"; return 0; }
  run omarchy pkg drop ufw-docker && \
  run omarchy pkg drop docker docker-buildx docker-compose && \
  ok "docker removed"
}

# ---------------------------------------------------------------------------
# 6. Install batctl-tui-bin from AUR (thresholds: manual config)
# ---------------------------------------------------------------------------
step_batctl() {
  info "6. Install batctl-tui-bin"
  if pacman -Qi batctl-tui-bin &>/dev/null; then
    skip "batctl-tui-bin already installed"
  else
    confirm "Install batctl-tui-bin from the AUR?" || { skip "skipped"; return 0; }
    run omarchy pkg aur add batctl-tui-bin
  fi
  printf '\n\033[1;38;5;214m  ! Configure bat thresholds (40-80%%) manually:\033[0m\n'
  printf '    sudo batctl\n'
}

# ---------------------------------------------------------------------------
# 7. Remove the Wallpapers and Work/tries directories
# ---------------------------------------------------------------------------
step_remove_dirs() {
  info "7. Remove Wallpapers and Work/tries directories"
  local -a dirs=("$HOME/Wallpapers" "$HOME/Work/tries")
  local any=false
  for d in "${dirs[@]}"; do
    [[ -e "$d" ]] && any=true
  done
  if [[ "$any" == false ]]; then
    skip "Wallpapers and Work/tries already absent"
    return 0
  fi
  confirm "Remove ~/Wallpapers and ~/Work/tries?" || { skip "skipped"; return 0; }
  for d in "${dirs[@]}"; do
    if [[ -e "$d" ]]; then
      run rm -rf "$d" && ok "removed $d"
    else
      skip "$d not present"
    fi
  done
}

# ---------------------------------------------------------------------------
# 8. Set all monitor scaling to 1x
# ---------------------------------------------------------------------------
step_monitors() {
  info "8. Monitor scaling to 1"
  local mon="$HOME/.config/hypr/monitors.lua"
  if [[ -f "$mon" ]] && grep -q 'omarchy_monitor_scale = 1' "$mon"; then
    skip "monitor scaling already 1x"
    return 0
  fi
  confirm "Set monitor scaling to 1x?" || { skip "skipped"; return 0; }
  write_file "$mon" << 'EOF'
-- See https://wiki.hypr.land/Configuring/Basics/Monitors/
-- List current monitors and supported resolutions with: hyprctl monitors all

local omarchy_gdk_scale = 1
local omarchy_monitor_scale = 1

hl.env("GDK_SCALE", tostring(omarchy_gdk_scale))
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = omarchy_monitor_scale })
EOF
  ok "monitor scaling set to 1"
}

# ---------------------------------------------------------------------------
# 9. Disable Hyprland animations
# ---------------------------------------------------------------------------
step_animations() {
  info "9. Disable Hyprland animations"
  local look="$HOME/.config/hypr/looknfeel.lua"
  [[ -f "$look" ]] || { skip "looknfeel.lua missing: $look"; return 0; }
  # Only an *uncommented* `animations = { ... enabled = false ... }` counts; the
  # stock file ships the same lines commented out as an example.
  if awk '
    /^[[:space:]]*animations[[:space:]]*=[[:space:]]*\{/ { inblock = 1 }
    inblock && /enabled[[:space:]]*=[[:space:]]*false/ { found = 1 }
    inblock && /^[[:space:]]*\}/ { inblock = 0 }
    END { exit(found ? 0 : 1) }
  ' "$look"; then
    skip "animations already disabled"
    return 0
  fi
  confirm "Disable Hyprland animations?" || { skip "skipped"; return 0; }
  run cp "$look" "$look.bak.$(date +%Y%m%d_%H%M%S)"
  append_file "$look" << 'EOF'

-- https://wiki.hypr.land/Configuring/Basics/Variables/#animations
hl.config({
  animations = {
    -- Disable all animations.
    enabled = false,
  },
})
EOF
  ok "Hyprland animations disabled"
}

# ---------------------------------------------------------------------------
# 10. SUPER+Q to close window, unbind SUPER+W
# ---------------------------------------------------------------------------
step_close_window() {
  info "10. Close window: SUPER+Q"
  local bindings="$HOME/.config/hypr/bindings.lua"
  [[ -f "$bindings" ]] || { skip "bindings.lua missing: $bindings"; return 0; }
  if grep -q 'SUPER + Q.*Close window' "$bindings" 2>/dev/null; then
    skip "SUPER+Q already configured to close window"
    return 0
  fi
  confirm "Bind SUPER+Q to close window?" || { skip "skipped"; return 0; }
  run cp "$bindings" "$bindings.bak.$(date +%Y%m%d_%H%M%S)"
  append_file "$bindings" << 'EOF'

-- Close window: SUPER+Q (unbind defaults first)
hl.unbind("SUPER + Q")
hl.unbind("SUPER + W")
o.bind("SUPER + Q", "Close window", hl.dsp.window.close())
EOF
  ok "SUPER+Q bound to close window"
}

# ---------------------------------------------------------------------------
# 11. Keyboard & touchpad
# ---------------------------------------------------------------------------
step_input() {
  info "11. Keyboard & touchpad settings"
  local input="$HOME/.config/hypr/input.lua"
  [[ -f "$input" ]] || { skip "input.lua missing: $input"; return 0; }
  if grep -q 'caps:escape' "$input" 2>/dev/null; then
    skip "keyboard/touchpad settings already configured"
    return 0
  fi
  confirm "Apply Czech QWERTY keyboard and touchpad settings?" || { skip "skipped"; return 0; }
  run cp "$input" "$input.bak.$(date +%Y%m%d_%H%M%S)"
  append_file "$input" << 'EOF'

-- Czech QWERTY layout, Caps=Esc, Ins=Compose, Lv3=Ralt, natural scroll
hl.config({
  input = {
    kb_layout = "us,cz",
    kb_variant = ",qwerty",
    kb_options = "caps:escape,compose:ins,grp:alt_shift_toggle,lv3:ralt_switch",
    touchpad = {
      natural_scroll = true,
    },
  },
})
EOF
  ok "keyboard/touchpad settings applied"
}

# ---------------------------------------------------------------------------
# 12. Add frequent apps shortcuts: Super+Shift+O -> Obsidian
# ---------------------------------------------------------------------------
step_obsidian_shortcut() {
  info "12. Obsidian shortcut: SUPER+SHIFT+O"
  local bindings="$HOME/.config/hypr/bindings.lua"
  [[ -f "$bindings" ]] || { skip "bindings.lua missing: $bindings"; return 0; }
  if grep -q 'SUPER + SHIFT + O' "$bindings" 2>/dev/null; then
    skip "SUPER+SHIFT+O already bound to Obsidian"
    return 0
  fi
  confirm "Bind SUPER+SHIFT+O to Obsidian?" || { skip "skipped"; return 0; }
  run cp "$bindings" "$bindings.bak.$(date +%Y%m%d_%H%M%S)"
  append_file "$bindings" << 'EOF'

-- Frequent apps
hl.unbind("SUPER + O")
o.bind("SUPER + SHIFT + O", "Obsidian", "omarchy launch or focus obsidian obsidian")
EOF
  ok "SUPER+SHIFT+O bound to Obsidian"
}

# ---------------------------------------------------------------------------
# 13. Set terminal font size to 14
# ---------------------------------------------------------------------------
step_terminal_font() {
  info "13. Foot font size 14"
  local ini="$HOME/.config/foot/foot.ini"
  [[ -f "$ini" ]] || { skip "foot config missing: $ini"; return 0; }
  if grep -q 'font=.*:size=14' "$ini"; then
    skip "font size already 14"
    return 0
  fi
  confirm "Set Foot font size to 14?" || { skip "skipped"; return 0; }
  run cp "$ini" "$ini.bak.$(date +%Y%m%d_%H%M%S)"
  run sed -i 's/font=.*:size=[0-9]*/font=JetBrainsMono Nerd Font:size=14/' "$ini"
  ok "foot font size set to 14"
}

# ---------------------------------------------------------------------------
# 14. Nvim: Enable relative line numbering
# ---------------------------------------------------------------------------
step_nvim() {
  info "14. Nvim relative line numbers"
  local init="$HOME/.config/nvim/init.lua"
  [[ -f "$init" ]] || { skip "nvim init.lua missing: $init"; return 0; }
  if grep -q 'relativenumber' "$init" 2>/dev/null; then
    skip "relative line numbers already enabled"
    return 0
  fi
  confirm "Enable relative line numbers in Neovim?" || { skip "skipped"; return 0; }
  run cp "$init" "$init.bak.$(date +%Y%m%d_%H%M%S)"
  append_file "$init" << 'EOF'
vim.wo.relativenumber = true
EOF
  ok "relative line numbers enabled"
}

# ---------------------------------------------------------------------------
# 15. Nvim: indentation size 4 (editor options, formatters, C/C++ newline indent)
# ---------------------------------------------------------------------------
step_nvim_indent() {
  info "15. Nvim indentation to 4 spaces (formatters + C/C++ included)"
  local nvim="$HOME/.config/nvim"
  [[ -d "$nvim" ]] || { skip "nvim config missing: $nvim"; return 0; }
  confirm "Set Neovim and its formatters to 4-space indentation (with correct C/C++ newlines)?" || { skip "skipped"; return 0; }

  # Global editor options. Replace the whole managed indent block instead of
  # appending: an older run could leave an 8-space block here and the 4-space
  # block below it, and the later values would silently win.
  local options="$nvim/lua/config/options.lua"
  local sw_lines=0
  [[ -f "$options" ]] && sw_lines=$(grep -cE '^vim\.opt\.shiftwidth = ' "$options" || true)
  if [[ -f "$options" ]] && [[ "$sw_lines" == 1 ]] && grep -q '^vim\.opt\.shiftwidth = 4$' "$options"; then
    skip "options.lua already 4-space"
  elif [[ -f "$options" ]]; then
    run cp "$options" "$options.bak.$(date +%Y%m%d_%H%M%S)"
    # Materialize first: write_file truncates the target, so sed cannot read it
    # from the same file while the replacement is being streamed in.
    local tmp
    tmp=$(mktemp)
    {
      sed -E \
        -e '/^-- Indentation: [0-9]+ spaces everywhere$/d' \
        -e '/^vim\.opt\.(expandtab|tabstop|shiftwidth|softtabstop) = /d' \
        -e '/^-- Keep the Python\/YAML ftplugins from overriding the options above$/d' \
        -e '/^vim\.g\.(python|yaml)_recommended_style = 0$/d' \
        -e '/^-- omarchy4-setup: indentation \(start\)$/d' \
        -e '/^-- omarchy4-setup: indentation \(end\)$/d' \
        "$options" | awk '
          { lines[NR] = $0; if ($0 ~ /[^[:space:]]/) last = NR }
          END { for (i = 1; i <= last; i++) print lines[i] }
        '
      cat << 'EOF'

-- omarchy4-setup: indentation (start)
-- Indentation: 4 spaces everywhere
vim.opt.expandtab = true
vim.opt.tabstop = 4
vim.opt.shiftwidth = 4
vim.opt.softtabstop = 4

-- Keep the Python/YAML ftplugins from overriding the options above
vim.g.python_recommended_style = 0
vim.g.yaml_recommended_style = 0
-- omarchy4-setup: indentation (end)
EOF
    } > "$tmp"
    write_file "$options" < "$tmp"
    rm -f "$tmp"
    ok "options.lua updated"
  else
    skip "options.lua missing: $options"
  fi

  # C/C++: LazyVim's treesitter indent adds an extra level while code has
  # incomplete syntax, so use Vim's built-in cindent for those filetypes.
  local cindent="$nvim/lua/plugins/c-indent.lua"
  if [[ -f "$cindent" ]] && grep -q 'indent = { enable = true, disable = { "c", "cpp" } }' "$cindent"; then
    skip "c-indent.lua already installed"
  else
    [[ -f "$cindent" ]] && run cp "$cindent" "$cindent.bak.$(date +%Y%m%d_%H%M%S)"
    write_file "$cindent" << 'EOF'
-- Use Vim's built-in cindent for C/C++ instead of treesitter indentation.
-- Treesitter indent miscalculates by one level while a file has incomplete
-- syntax (unclosed braces, half-typed statements), which makes every new
-- newline come out one indent too deep. cindent stays correct in that state.
return {
  {
    "nvim-treesitter/nvim-treesitter",
    opts = {
      indent = { enable = true, disable = { "c", "cpp" } },
    },
  },
}
EOF
    ok "c-indent.lua installed"
  fi

  # conform.nvim formatter args (LazyVim defaults to 2 spaces).
  local fmt="$nvim/lua/plugins/formatting.lua"
  if [[ -f "$fmt" ]] && grep -q '"--indent-width", "4"' "$fmt"; then
    skip "formatting.lua already 4-space"
  else
    [[ -f "$fmt" ]] && run cp "$fmt" "$fmt.bak.$(date +%Y%m%d_%H%M%S)"
    write_file "$fmt" << 'EOF'
-- Make the formatters (conform.nvim) use 4-space indentation too.
-- LazyVim's defaults are 2 spaces, so these args override them.
return {
  {
    "stevearc/conform.nvim",
    opts = {
      formatters = {
        stylua = { prepend_args = { "--indent-type", "Spaces", "--indent-width", "4" } },
        shfmt = { prepend_args = { "-i", "4" } },
        prettier = { prepend_args = { "--tab-width", "4", "--use-tabs", "false" } },
      },
    },
  },
}
EOF
    ok "formatting.lua updated"
  fi

  # stylua.toml
  local stylua="$nvim/stylua.toml"
  if [[ -f "$stylua" ]] && grep -q 'indent_width = 4' "$stylua"; then
    skip "stylua.toml already 4-space"
  else
    [[ -f "$stylua" ]] && run cp "$stylua" "$stylua.bak.$(date +%Y%m%d_%H%M%S)"
    write_file "$stylua" << 'EOF'
indent_type = "Spaces"
indent_width = 4
column_width = 120
EOF
    ok "stylua.toml updated"
  fi

  # Home-wide fallback read by Neovim and many formatters.
  local ec="$HOME/.editorconfig"
  if [[ -f "$ec" ]] && grep -q 'indent_size = 4' "$ec"; then
    skip ".editorconfig already 4-space"
  else
    [[ -f "$ec" ]] && run cp "$ec" "$ec.bak.$(date +%Y%m%d_%H%M%S)"
    write_file "$ec" << 'EOF'
# Applies to files below your home directory that don't have a closer
# .editorconfig of their own. Neovim and many formatters read this.
root = true

[*]
indent_style = space
indent_size = 4
tab_width = 4

[Makefile]
indent_style = tab

[*.{mak,mk}]
indent_style = tab
EOF
    ok ".editorconfig updated"
  fi

  # clangd / clang-format style.
  local cf="$HOME/.clang-format"
  if [[ -f "$cf" ]] && grep -q 'IndentWidth: 4' "$cf"; then
    skip ".clang-format already 4-space"
  else
    [[ -f "$cf" ]] && run cp "$cf" "$cf.bak.$(date +%Y%m%d_%H%M%S)"
    write_file "$cf" << 'EOF'
BasedOnStyle: LLVM
IndentWidth: 4
TabWidth: 4
UseTab: Never
EOF
    ok ".clang-format updated"
  fi
}

# ---------------------------------------------------------------------------
# 16. Nvim: enable the clangd and dap.core LazyExtras (the LazyExtras way is
#     the "extras" array in lazyvim.json)
# ---------------------------------------------------------------------------
step_nvim_extras() {
  info "16. Nvim LazyExtras: clangd + dap.core"
  local lazyjson="$HOME/.config/nvim/lazyvim.json"
  [[ -f "$lazyjson" ]] || { skip "lazyvim.json missing: $lazyjson"; return 0; }

  local -a wanted=(
    "lazyvim.plugins.extras.lang.clangd"
    "lazyvim.plugins.extras.dap.core"
  )
  local -a missing=()
  local extra
  for extra in "${wanted[@]}"; do
    if ! jq -e --arg e "$extra" '(.extras // []) | index($e)' "$lazyjson" >/dev/null 2>&1; then
      missing+=("$extra")
    fi
  done

  if (( ${#missing[@]} == 0 )); then
    skip "clangd and dap.core extras already enabled"
    return 0
  fi
  confirm "Enable LazyExtras: ${missing[*]}?" || { skip "skipped"; return 0; }

  run cp "$lazyjson" "$lazyjson.bak.$(date +%Y%m%d_%H%M%S)"
  if [[ "$DRY_RUN" == true ]]; then
    printf '\033[1;38;5;243m  [dry-run] add to lazyvim.json extras: %s\033[0m\n' "${missing[*]}"
  else
    local tmp
    tmp=$(jq --args '.extras = ((.extras // []) + $ARGS.positional | unique | sort)' "${missing[@]}" < "$lazyjson") \
      && printf '%s\n' "$tmp" > "$lazyjson"
  fi
  ok "enabled: ${missing[*]}"
}

# ---------------------------------------------------------------------------
# 17. Nvim: disable spell checking
# ---------------------------------------------------------------------------
step_nvim_spell() {
  info "17. Nvim spell checking off"
  local autocmds="$HOME/.config/nvim/lua/config/autocmds.lua"
  [[ -f "$autocmds" ]] || { skip "nvim autocmds.lua missing: $autocmds"; return 0; }
  # LazyVim's wrap_spell autocmd turns spell on for text filetypes. The stock
  # file mentions it in a comment, so match only an uncommented call.
  if grep -qE '^[[:space:]]*vim\.api\.nvim_del_augroup_by_name\("lazyvim_wrap_spell"\)' "$autocmds"; then
    skip "spell checking already disabled"
    return 0
  fi
  confirm "Disable Neovim spell checking?" || { skip "skipped"; return 0; }
  run cp "$autocmds" "$autocmds.bak.$(date +%Y%m%d_%H%M%S)"
  append_file "$autocmds" << 'EOF'

-- LazyVim's wrap_spell autocmd enables spell checking for text filetypes.
-- Deleting the group keeps spell off everywhere.
vim.api.nvim_del_augroup_by_name("lazyvim_wrap_spell")
EOF
  ok "Neovim spell checking disabled"
}

# ---------------------------------------------------------------------------
# 18. Nvim: wrap Typst prose at 60 columns and keep the view steady at EOL
# ---------------------------------------------------------------------------
step_nvim_typst() {
  info "18. Nvim Typst formatter: wrap prose at 60 columns, 4-space indent"
  local nvim="$HOME/.config/nvim"
  [[ -d "$nvim" ]] || { skip "nvim config missing: $nvim"; return 0; }
  confirm "Wrap Typst prose at 60 columns with 4-space indent in Neovim?" || { skip "skipped"; return 0; }

  # Typst is formatted by tinymist (in "typstyle" mode), which by default keeps
  # paragraphs on one long line and indents with 2 spaces. Lower the print
  # width, enable prose wrapping and match the 4-space indent used elsewhere.
  local typst="$nvim/lua/plugins/typst.lua"
  if [[ -f "$typst" ]] && grep -q 'formatterIndentSize = 4' "$typst"; then
    skip "typst.lua already wraps at 60 columns with 4-space indent"
  else
    [[ -f "$typst" ]] && run cp "$typst" "$typst.bak.$(date +%Y%m%d_%H%M%S)"
    write_file "$typst" << 'EOF'
-- Wrap prose when formatting Typst files.
-- Typst is formatted by tinymist (in "typstyle" mode), which by default keeps
-- paragraphs on one long line (print width 120, no wrapping). Lower the print
-- width and enable prose wrapping so long lines get broken up.
return {
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        tinymist = {
          settings = {
            formatterMode = "typstyle",
            formatterPrintWidth = 60,
            -- Tinymist/typstyle default to 2 spaces; match the 4-space indent
            -- used by the rest of the config.
            formatterIndentSize = 4,
            -- "none" keeps original line breaks, "fill" wraps to fit the print
            -- width, "sentence" puts each sentence on its own line.
            formatterProseWrap = "fill",
          },
        },
      },
    },
  },
}
EOF
    ok "typst.lua updated"
  fi

  # LazyVim sets sidescrolloff=8 globally, which scrolls the view sideways when
  # the cursor reaches the last character of a line wider than the window. Typst
  # lines are wrapped to fit, so turn that off for Typst buffers only.
  local autocmds="$nvim/lua/config/autocmds.lua"
  if [[ ! -f "$autocmds" ]]; then
    skip "nvim autocmds.lua missing: $autocmds"
  elif grep -q 'pattern = "typst"' "$autocmds"; then
    skip "typst sidescrolloff autocmd already present"
  else
    run cp "$autocmds" "$autocmds.bak.$(date +%Y%m%d_%H%M%S)"
    append_file "$autocmds" << 'EOF'

-- Typst: lines are wrapped by the formatter to fit a split window. Keep the
-- cursor on the last character from scrolling the view sideways (LazyVim sets
-- sidescrolloff=8 globally, which forces a horizontal jump at end of line).
vim.api.nvim_create_autocmd("FileType", {
  pattern = "typst",
  callback = function()
    vim.opt_local.sidescrolloff = 0
  end,
})
EOF
    ok "autocmds.lua updated"
  fi
}

# ---------------------------------------------------------------------------
# 19. Set theme to Gruvbox
# ---------------------------------------------------------------------------
step_theme() {
  info "19. Set theme to Gruvbox"
  confirm "Set the theme to Gruvbox?" || { skip "skipped"; return 0; }
  run omarchy theme set gruvbox
}

# ---------------------------------------------------------------------------
# 20. Enable Quickshell plugin: Active Window
# ---------------------------------------------------------------------------
step_active_window() {
  info "20. Enable plugin: Active Window"
  run omarchy plugin enable omarchy.active-window 2>/dev/null || skip "active-window already enabled"
}

# ---------------------------------------------------------------------------
# Remove a first-party bar widget (the effective removal for a built-in).
# A failed disable used to be reported as success when stderr was redirected
# and any failure was treated as "already disabled". Read the live state
# instead, so the step is idempotent and can tell a real failure apart from an
# already-disabled plugin.
# ---------------------------------------------------------------------------
disable_bar_widget() {
  local id="$1" label="$2"
  local enabled
  enabled=$(omarchy plugin list --json 2>/dev/null \
    | jq -r --arg id "$id" '.[] | select(.id == $id) | .enabled' 2>/dev/null || true)
  if [[ "$enabled" == "false" ]]; then
    skip "$label already disabled"
    return 0
  fi
  if [[ -z "$enabled" ]]; then
    warn "could not read the plugin list; is the Omarchy shell running?"
    return 0
  fi

  confirm "Remove the $label plugin?" || { skip "skipped"; return 0; }

  if ! run omarchy plugin disable "$id"; then
    warn "failed to disable $id; is the Omarchy shell running?"
    return 0
  fi

  [[ "$DRY_RUN" == true ]] && return 0

  # Verify rather than assume: if the shell refused the change, say so instead
  # of leaving the user believing the widget is gone.
  enabled=$(omarchy plugin list --json 2>/dev/null \
    | jq -r --arg id "$id" '.[] | select(.id == $id) | .enabled' 2>/dev/null || true)
  if [[ "$enabled" != "false" ]]; then
    warn "$id is still enabled (run: omarchy plugin disable $id)"
    return 0
  fi
  ok "$label disabled"
}

# ---------------------------------------------------------------------------
# 21. Disable Quickshell plugin: Omarchy menu
# ---------------------------------------------------------------------------
step_menu() {
  info "21. Disable plugin: Omarchy menu"
  disable_bar_widget omarchy.menu "Omarchy menu"
}

# ---------------------------------------------------------------------------
# 22. Remove Quickshell plugin: Elsewhen (world clock)
# ---------------------------------------------------------------------------
step_elsewhen() {
  info "22. Remove plugin: Elsewhen"
  # Elsewhen is a first-party plugin, so it cannot be deleted; disabling it
  # removes it from the bar and persists that to ~/.config/omarchy/shell.json.
  disable_bar_widget omarchy.elsewhen "Elsewhen"
}

# ---------------------------------------------------------------------------
# 23. Remove Quickshell plugin: Agents
# ---------------------------------------------------------------------------
step_agents() {
  info "23. Remove plugin: Agents"
  # Agents is a first-party bar widget, removed the same way as Elsewhen.
  disable_bar_widget omarchy.agents "Agents"
}

# ---------------------------------------------------------------------------
# 24. Remove Superwhisper (package + its shell plugin)
# ---------------------------------------------------------------------------
step_superwhisper() {
  info "24. Remove Superwhisper"
  local plugin="$HOME/.config/omarchy/plugins/superwhisper-panel"
  local installed=false
  pacman -Qi superwhisper-bin &>/dev/null && installed=true
  [[ -e "$plugin" || -L "$plugin" ]] && installed=true
  if [[ "$installed" == false ]]; then
    skip "Superwhisper already removed"
    return 0
  fi
  confirm "Remove the Superwhisper package and its shell plugin?" || { skip "skipped"; return 0; }

  # The plugin is a symlink into /opt/superwhisper; removing only the package
  # leaves the dangling symlink behind, so unlink it first.
  if [[ -e "$plugin" || -L "$plugin" ]]; then
    if ! run omarchy plugin remove superwhisper-panel --yes; then
      warn "could not remove the superwhisper-panel plugin"
    fi
    if [[ -e "$plugin" || -L "$plugin" ]]; then
      run rm -rf "$plugin"
    fi
  fi

  run omarchy pkg drop superwhisper-bin
  ok "Superwhisper removed"
}

# ---------------------------------------------------------------------------
# 25. Move the keyboard layout widget next to the clock
# ---------------------------------------------------------------------------
step_bar_keyboard_layout() {
  info "25. Move keyboard layout next to the clock"
  local shell_json="$HOME/.config/omarchy/shell.json"
  [[ -f "$shell_json" ]] || { skip "shell.json missing: $shell_json"; return 0; }

  # centerEnd hangs off the right edge of the centered clock box, so the first
  # widget in centerEnd sits immediately right of the clock.
  if jq -e '(.bar.layout.centerEnd // [])[0].id == "omarchy.keyboard-layout"' "$shell_json" >/dev/null 2>&1; then
    skip "keyboard layout already next to the clock"
    return 0
  fi
  confirm "Move the keyboard layout widget next to the clock?" || { skip "skipped"; return 0; }
  run omarchy bar move omarchy.keyboard-layout --section centerEnd --index 0
  ok "keyboard layout moved next to the clock"
}

# ---------------------------------------------------------------------------
# 26. Toggle screensaver to off
# ---------------------------------------------------------------------------
step_screensaver() {
  info "26. Disable screensaver"
  confirm "Disable the screensaver?" || { skip "skipped"; return 0; }
  run omarchy toggle screensaver off
}

# ---------------------------------------------------------------------------
# 27. SSH key + config for GitHub
# ---------------------------------------------------------------------------
step_ssh() {
  info "27. SSH key (ed25519) + github.com config"
  confirm "Generate the GitHub SSH key and configure ~/.ssh/config?" || { skip "skipped"; return 0; }

  mkdir -p "$HOME/.ssh"
  run chmod 700 "$HOME/.ssh"

  if [[ -f "$HOME/.ssh/id_ed25519" ]]; then
    skip "~/.ssh/id_ed25519 already exists"
  else
    run ssh-keygen -t ed25519 -C "$GITHUB_EMAIL" -f "$HOME/.ssh/id_ed25519" -N "" >/dev/null
    ok "key generated"
  fi

  if [[ "$DRY_RUN" == true ]]; then
    run eval 'ssh-agent -s'
    run ssh-add "$HOME/.ssh/id_ed25519"
  else
    eval "$(ssh-agent -s)" >/dev/null 2>&1 || true
    ssh-add "$HOME/.ssh/id_ed25519" 2>/dev/null || true
  fi
  ok "key added to ssh-agent"

  # Use id_ed25519 (and only it) for github.com.
  local cfg="$HOME/.ssh/config"
  if [[ -f "$cfg" ]] && grep -q 'IdentityFile ~/.ssh/id_ed25519' "$cfg"; then
    skip "~/.ssh/config already routes github.com to id_ed25519"
    return 0
  fi
  [[ -f "$cfg" ]] && run cp "$cfg" "$cfg.bak.$(date +%Y%m%d_%H%M%S)"
  append_file "$cfg" << 'EOF'

Host github.com
  HostName github.com
  User git
  IdentityFile ~/.ssh/id_ed25519
  IdentitiesOnly yes
EOF
  run chmod 600 "$cfg"
  ok "~/.ssh/config updated for github.com"
}

# ---------------------------------------------------------------------------
# 28. Set up fingerprint authentication
# ---------------------------------------------------------------------------
step_fingerprint() {
  info "28. Fingerprint setup"
  if [[ "$ASSUME_YES" == true ]]; then
    # Enrollment needs the user to touch the sensor; leave it to the manual steps.
    skip "fingerprint enrollment needs interaction (see manual steps)"
    return 0
  fi
  if ! omarchy-hw-fingerprint &>/dev/null; then
    warn "No fingerprint sensor detected"
    return 0
  fi
  if ! confirm "Set up fingerprint authentication (sudo, polkit, lock screen)?"; then
    skip "skipped"
    return 0
  fi
  run omarchy setup security fingerprint
}

# ---------------------------------------------------------------------------
# 29. Set a global Node.js version in mise
# ---------------------------------------------------------------------------
step_mise_node() {
  info "29. Set global Node.js version in mise"
  if ! command -v mise &>/dev/null; then
    skip "mise not installed"
    return 0
  fi
  # Omarchy declares node as a lazy mise tool, so it gets installed on demand
  # but no global version is set. The node shim then fails with "No version is
  # set for shim: node" (OpenCode is npm-backed, so this bites its users too).
  if mise ls -g node 2>/dev/null | grep -qE '^node[[:space:]]'; then
    skip "global Node.js version already set"
    return 0
  fi
  confirm "Set a global Node.js version in mise (fixes the node shim)?" || { skip "skipped"; return 0; }
  # Reuse the newest installed Node (or install the latest if there is none)
  # and pin it, so a future major release does not silently take over.
  run mise use -g --pin node
  ok "global Node.js version set"
}

# ---------------------------------------------------------------------------
# 30. Set default agent to OpenCode
# ---------------------------------------------------------------------------
step_default_agent() {
  info "30. Set default agent to OpenCode"
  confirm "Set the default coding agent to OpenCode?" || { skip "skipped"; return 0; }
  run omarchy default agent opencode
}

# ---------------------------------------------------------------------------
# 31. Configure fzf to skip hidden folders except .config
# ---------------------------------------------------------------------------
step_fzf() {
  info "31. Configure fzf search scope"
  local rc="$HOME/.bashrc"
  local marker="# fzf: skip dotted folders (except .config)"
  [[ -f "$rc" ]] || { skip "$rc missing"; return 0; }
  if grep -qF "$marker" "$rc"; then
    skip "fzf search scope already configured"
    return 0
  fi
  confirm "Limit fzf to non-dotted folders, but keep .config?" || { skip "skipped"; return 0; }

  # Ctrl-T asks for files and dirs, Alt-C only dirs. Pruning in the find
  # expression keeps fzf from descending into hidden directories other than
  # .config, at any depth. Hidden files themselves are still listed.
  run cp "$rc" "$rc.bak.$(date +%Y%m%d_%H%M%S)"
  append_file "$rc" << 'EOF'

# fzf: skip dotted folders (except .config)
# Applies to bare fzf/`ff`, Ctrl-T (files and dirs) and Alt-C (directories).
_FZF_ANY_CMD='find . -mindepth 1 \( -type d -name ".*" ! -name ".config" -prune \) -o -print'
_FZF_DIR_CMD='find . -mindepth 1 -type d \( -name ".*" ! -name ".config" -prune \) -o -type d -print'
export FZF_DEFAULT_COMMAND="$_FZF_ANY_CMD"
export FZF_CTRL_T_COMMAND="$_FZF_ANY_CMD"
export FZF_ALT_C_COMMAND="$_FZF_DIR_CMD"
EOF
  ok "fzf search scope configured"
}

# ---------------------------------------------------------------------------
# Final: reload Hyprland + restart shell
# ---------------------------------------------------------------------------
step_apply() {
  info "Applying changes"
  if command -v hyprctl &>/dev/null; then
    run hyprctl reload >/dev/null 2>&1 || true
    if hyprctl configerrors 2>/dev/null | grep -q .; then
      warn "Hyprland reported config errors (run: hyprctl configerrors)"
    else
      ok "Hyprland config clean"
    fi
  fi
}

# ---------------------------------------------------------------------------
# Manual steps
# ---------------------------------------------------------------------------
manual_open_browser() {
  run omarchy launch browser || true
}

manual_github_key() {
  if command -v wl-copy &>/dev/null && [[ -f "$HOME/.ssh/id_ed25519.pub" ]]; then
    run wl-copy < "$HOME/.ssh/id_ed25519.pub"
  fi
  run xdg-open "https://github.com/settings/ssh/new" >/dev/null 2>&1 || true
}

manual_battery() {
  run omarchy launch floating-terminal-with-presentation "sudo batctl" || true
}

MANUAL_FUNCS=(
  manual_open_browser
  manual_github_key
  manual_battery
)

MANUAL_TITLES=(
  "Open Chromium (apply policies, sign in, pin extensions)"
  "Copy the SSH public key and open the GitHub keys page"
  "Configure battery thresholds (batctl) in a floating terminal"
)

manual_steps() {
  printf '\n\033[1;38;5;75m=== Manual steps ===\033[0m\n'
  printf '  1. Open Chromium once so the policies apply (DuckDuckGo default, extensions,\n'
  printf '     no password manager, smooth scrolling off), then sign in to Proton Pass and\n'
  printf '     Dark Reader and pin the extensions.\n'
  printf '  2. Add your SSH key to GitHub (title: OMARCHY):\n'
  printf '         cat ~/.ssh/id_ed25519.pub\n'
  printf '     then open https://github.com/settings/ssh/new\n'
  printf '  3. Enroll your fingerprint (also done interactively by the script):\n'
  printf '         omarchy setup security fingerprint\n'
  printf '  4. Configure battery charge thresholds (40-80%%):\n'
  printf '         sudo batctl\n'

  # In interactive mode, offer the runnable ones as a selectable list.
  if [[ "$ASSUME_YES" == true || "$DRY_RUN" == true || ! -t 0 ]]; then
    printf '\n'
    return 0
  fi

  # The one-time step confirmation does not cover the manual walkthrough.
  STEP_CONFIRMED=false
  local rc=0
  choose_from_list "Manual steps you can run now" "manual steps" "${MANUAL_TITLES[@]}" || rc=$?
  case "$rc" in
    0) ;;
    2) printf '\n'; return 0 ;;
    *) info "Skipped"; printf '\n'; return 0 ;;
  esac

  local i
  for i in "${SELECTED[@]}"; do
    "${MANUAL_FUNCS[$((i - 1))]}"
  done

  printf '\n'
}

# ---------------------------------------------------------------------------
# Step registry and list-based selection (pacman-style)
# ---------------------------------------------------------------------------
STEP_FUNCS=(
  step_remove_preinstalls
  step_chromium_policies
  step_web_apps
  step_desktop_apps
  step_docker
  step_batctl
  step_remove_dirs
  step_monitors
  step_animations
  step_close_window
  step_input
  step_obsidian_shortcut
  step_terminal_font
  step_nvim
  step_nvim_indent
  step_nvim_extras
  step_nvim_spell
  step_nvim_typst
  step_theme
  step_active_window
  step_menu
  step_elsewhen
  step_agents
  step_superwhisper
  step_bar_keyboard_layout
  step_screensaver
  step_ssh
  step_fingerprint
  step_mise_node
  step_default_agent
  step_fzf
)

STEP_TITLES=(
  "Remove all preinstalled apps"
  "Chromium policies (search, extensions, privacy)"
  "Install web apps"
  "Install desktop apps"
  "Remove docker"
  "Install batctl-tui-bin"
  "Remove ~/Wallpapers and ~/Work/tries"
  "Monitor scaling 1x"
  "Disable Hyprland animations"
  "SUPER+Q to close window"
  "Keyboard & touchpad"
  "SUPER+SHIFT+O: Obsidian"
  "Foot font size 14"
  "Nvim relative line numbers"
  "Nvim indent 4 spaces + C/C++ newline fix"
  "Nvim LazyExtras: clangd + dap.core"
  "Disable Nvim spell checking"
  "Nvim Typst formatter: wrap at 60 columns, 4-space indent"
  "Gruvbox theme"
  "Enable the Active Window plugin"
  "Disable the Omarchy menu plugin"
  "Remove the Elsewhen (world clock) plugin"
  "Remove the Agents plugin"
  "Remove Superwhisper"
  "Move the keyboard layout next to the clock"
  "Disable the screensaver"
  "SSH key + github.com config"
  "Fingerprint setup"
  "Global Node.js version in mise"
  "Default agent OpenCode"
  "fzf search scope"
)

# Step sections for the numbered list: the 1-based number of the last step in
# each section, and the heading shown above that section.
STEP_SECTION_ENDS=(7 12 18 26 28 31)
STEP_SECTION_TITLES=(
  "System & apps"
  "Desktop & input"
  "Terminal & editor"
  "Shell & bar"
  "Security"
  "Tools"
)

# Print the 1-based section number a step belongs to.
step_section() {
  local step="$1" s
  for s in "${!STEP_SECTION_ENDS[@]}"; do
    if (( step <= STEP_SECTION_ENDS[s] )); then
      printf '%d' "$((s + 1))"
      return 0
    fi
  done
  printf '%d' "${#STEP_SECTION_ENDS[@]}"
}

# Print a section heading unless the previous item was already in that section.
print_section_heading() {
  local section="$1" previous="$2"
  if (( section == previous )); then
    return 0
  fi
  if (( previous > 0 )); then
    printf '\n'
  fi
  printf '\033[1;38;5;75m  %s\033[0m\n' "${STEP_SECTION_TITLES[$((section - 1))]}"
}

print_titles() {
  local -a titles=("$@")
  local i
  for i in "${!titles[@]}"; do
    printf '  %2d) %s\n' "$((i + 1))" "${titles[$i]}"
  done
}

print_step_list() {
  local i section last=0
  for i in "${!STEP_TITLES[@]}"; do
    section=$(step_section "$((i + 1))")
    print_section_heading "$section" "$last"
    last=$section
    printf '  %2d) %s\n' "$((i + 1))" "${STEP_TITLES[$i]}"
  done
}

print_selected_steps() {
  local i section last=0
  for i in "${SELECTED[@]}"; do
    section=$(step_section "$i")
    print_section_heading "$section" "$last"
    last=$section
    printf '  %2d) %s\n' "$i" "${STEP_TITLES[$((i - 1))]}"
  done
}

# Turn a selection spec into the global SELECTED array (1-based item numbers).
# Usage: parse_selection <spec> <count>
#   ""            all items (pacman's default answer)
#   all | none    everything or nothing
#   1 3 5-8       only these items
#   ^4 ^10-12     all items except these (prefix each token with ^ or -)
#   1-10 ^4       include a range, then exclude from it
parse_selection() {
  local spec="${1//,/ }"
  local n="$2"
  local -a tokens=()
  read -ra tokens <<< "$spec"

  local i
  if (( ${#tokens[@]} == 0 )); then
    SELECTED=()
    for (( i = 1; i <= n; i++ )); do SELECTED+=("$i"); done
    return 0
  fi
  if (( ${#tokens[@]} == 1 )); then
    case "${tokens[0],,}" in
      all)
        SELECTED=()
        for (( i = 1; i <= n; i++ )); do SELECTED+=("$i"); done
        return 0
        ;;
      none)
        SELECTED=()
        return 0
        ;;
    esac
  fi

  local -a include=() exclude=()
  local have_include=false
  local token mode start end
  for token in "${tokens[@]}"; do
    mode=include
    case "$token" in
      ^*|-*) mode=exclude; token="${token:1}" ;;
    esac
    if [[ ! "$token" =~ ^([0-9]+)(-([0-9]+))?$ ]]; then
      warn "not a number: $token" >&2
      return 1
    fi
    start=${BASH_REMATCH[1]}
    end=${BASH_REMATCH[3]:-${BASH_REMATCH[1]}}
    if (( start < 1 || end > n || start > end )); then
      warn "out of range (1-$n): $token" >&2
      return 1
    fi
    for (( i = start; i <= end; i++ )); do
      if [[ "$mode" == include ]]; then
        include+=("$i")
        have_include=true
      else
        exclude+=("$i")
      fi
    done
  done

  local -A chosen=()
  if [[ "$have_include" == true ]]; then
    for i in "${include[@]}"; do chosen[$i]=1; done
  else
    for (( i = 1; i <= n; i++ )); do chosen[$i]=1; done
  fi
  for i in "${exclude[@]}"; do unset 'chosen[$i]'; done

  SELECTED=()
  for (( i = 1; i <= n; i++ )); do
    [[ -n "${chosen[$i]:-}" ]] && SELECTED+=("$i")
  done
  return 0
}

# Show a numbered list, let the user include/exclude items, then confirm once.
# Usage: choose_from_list [--sections] <heading> <noun> <title...>
#   --sections  group the list with the STEP_SECTION_* headings
choose_from_list() {
  local sections=false
  if [[ "${1:-}" == "--sections" ]]; then
    sections=true
    shift
  fi
  local heading="$1" noun="$2"
  shift 2
  local -a titles=("$@")
  local n=${#titles[@]}

  printf '\n\033[1;38;5;75m%s:\033[0m\n' "$heading"
  if [[ "$sections" == true ]]; then
    print_step_list
  else
    print_titles "${titles[@]}"
  fi
  printf '\n'
  printf 'Run which %s? Enter = all. Numbers/ranges select, ^ or - excludes.\n' "$noun"
  printf 'Examples: "1 3 5-8"   "^4 ^10-12"   "1-10 ^4"\n\n'

  local spec=""
  while true; do
    if command -v gum &>/dev/null; then
      spec=$(gum input --prompt 'Selection: ' --placeholder 'all | 1 3 5-8 | ^4 ^10-12') || return 1
    else
      printf 'Selection: '
      read -r spec || return 1
    fi
    if parse_selection "$spec" "$n"; then
      break
    fi
  done

  if (( ${#SELECTED[@]} == 0 )); then
    info "Nothing selected"
    return 2
  fi

  printf '\n\033[1;38;5;75mSelected %d of %d %s:\033[0m\n' "${#SELECTED[@]}" "$n" "$noun"
  if [[ "$sections" == true ]]; then
    print_selected_steps
  else
    local i
    for i in "${SELECTED[@]}"; do
      printf '  %2d) %s\n' "$i" "${titles[$((i - 1))]}"
    done
  fi
  printf '\n'

  # Pacman-style: Enter accepts the selection.
  confirm "Proceed?" true || return 1
  return 0
}

choose_steps() {
  choose_from_list --sections "Steps" "steps" "${STEP_TITLES[@]}"
}

# ---------------------------------------------------------------------------
main() {
  case "${1:-}" in
    -h|--help)
      cat << 'EOF'
Usage: omarchy4-setup.sh [--noconfirm] [--list]

  (no args)     Show the numbered step list and choose what to run.
  --noconfirm   Run every step unattended (no list, no prompts).
  --list        Print the numbered step list and exit.
  -h, --help    Show this help.

Selection syntax (interactive prompt):
  Enter or "all"    run every step
  "none"            run nothing
  "1 3 5-8"         run only these steps
  "^4 ^10-12"       run everything except these steps
  "1-10 ^4"         include a range, then exclude from it

Environment:
  DRY_RUN=true  Preview commands without executing them (runs all steps).
EOF
      exit 0
      ;;
    -y|--yes|--noconfirm)
      ASSUME_YES=true
      ;;
    --list)
      print_step_list
      exit 0
      ;;
    "")
      ;;
    *)
      echo "Unknown option: $1 (try --help)" >&2
      exit 1
      ;;
  esac

  if [[ "$DRY_RUN" == true ]]; then
    info "Omarchy 4 personal setup (DRY RUN — no changes will be made)"
  elif [[ "$ASSUME_YES" == true ]]; then
    info "Omarchy 4 personal setup starting (--noconfirm)"
  else
    info "Omarchy 4 personal setup starting"
  fi
  [[ $EUID -eq 0 ]] && { echo "Do not run as root." >&2; exit 1; }

  if [[ "$ASSUME_YES" == true || "$DRY_RUN" == true ]]; then
    parse_selection "all" "${#STEP_FUNCS[@]}"
    STEP_CONFIRMED=true
  else
    if [[ ! -t 0 || ! -t 1 ]]; then
      echo "refusing to choose steps without an interactive terminal; re-run with --noconfirm" >&2
      exit 1
    fi
    local rc=0
    choose_steps || rc=$?
    case "$rc" in
      0) STEP_CONFIRMED=true ;;
      2) ok "Nothing to do"; return 0 ;;
      *) info "Aborted"; return 0 ;;
    esac
  fi

  local i
  for i in "${SELECTED[@]}"; do
    "${STEP_FUNCS[$((i - 1))]}"
  done

  step_apply
  ok "Setup complete"
  manual_steps
}

main "$@"
