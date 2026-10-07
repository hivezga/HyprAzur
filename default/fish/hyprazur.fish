# HyprAzur fish integration (sourced from ~/.config/fish/conf.d/hyprazur.fish).
# CachyOS's own fish config stays in charge; this only layers on top.

status is-interactive; or return

# System Settings > Terminal & Shell (prompt, modern tools, greeting, abbreviations).
set -l settings $HOME/.local/state/hyprazur/settings/fish.fish
test -f $settings; and source $settings

# Prompt: starship replaces CachyOS's pure prompt. Your own ~/.config/starship.toml
# wins (it skips the theme colors; ~/.config/hyprazur/themed/starship.toml.tpl keeps them).
if test "$hyprazur_starship" != 0; and command -q starship
    if not test -f $HOME/.config/starship.toml
        set -gx STARSHIP_CONFIG $HOME/.local/state/hyprazur/current/theme/starship.toml
        test -f $STARSHIP_CONFIG; or set -gx STARSHIP_CONFIG $HOME/.local/share/hyprazur/default/starship/starship.toml
    end
    starship init fish | source
end

# Smarter cd.
test "$hyprazur_modern_tools" != 0; and command -q zoxide; and zoxide init fish --cmd cd | source

# Theme colors for syntax highlighting.
test -f $HOME/.local/state/hyprazur/current/theme/fish.fish; and source $HOME/.local/state/hyprazur/current/theme/fish.fish

# Handy shortcuts.
abbr -a hz hyprazur
abbr -a theme 'hyprazur theme set'
if test "$hyprazur_modern_tools" != 0
    command -q eza; and alias ls 'eza --icons=auto --group-directories-first'
    command -q eza; and alias ll 'eza -l --icons=auto --git --group-directories-first'
    command -q eza; and alias lt 'eza --tree --level=2 --icons=auto'
    command -q bat; and alias cat 'bat --paging=never --style=plain'
end
