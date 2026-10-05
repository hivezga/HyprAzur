# HyprAzur fish integration (sourced from ~/.config/fish/conf.d/hyprazur.fish).
# CachyOS's own fish config stays in charge; this only layers on top.

status is-interactive; or return

# Prompt: starship replaces CachyOS's pure prompt.
if command -q starship
    set -gx STARSHIP_CONFIG $HOME/.local/state/hyprazur/current/theme/starship.toml
    test -f $STARSHIP_CONFIG; or set -gx STARSHIP_CONFIG $HOME/.local/share/hyprazur/default/starship/starship.toml
    starship init fish | source
end

# Smarter cd.
command -q zoxide; and zoxide init fish --cmd cd | source

# Theme colors for syntax highlighting.
test -f $HOME/.local/state/hyprazur/current/theme/fish.fish; and source $HOME/.local/state/hyprazur/current/theme/fish.fish

# Handy shortcuts.
abbr -a hz hyprazur
abbr -a theme 'hyprazur theme set'
alias ls 'eza --icons=auto --group-directories-first'
alias ll 'eza -l --icons=auto --git --group-directories-first'
alias lt 'eza --tree --level=2 --icons=auto'
alias cat 'bat --paging=never --style=plain'
