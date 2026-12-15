# Wayland-specifikus aliasok

# Vágólap
if (( $+commands[wl-copy] && $+commands[unbuffer] && $+commands[tee] && $+commands[sed] )); then
  function clip {
    if (( $# )); then
      unbuffer "$@" | tee >(sed -E 's/\x1b\[[0-9;]*[mK]//g' | wl-copy)
    else
      tee >(sed -E 's/\x1b\[[0-9;]*[mK]//g' | wl-copy)
    fi
  }
  alias clip='clip '
elif (( $+commands[wl-copy] && $+commands[tee] )); then
  alias -g clip='tee >(wl-copy)'
elif (( $+commands[wl-copy] )); then
  alias -g clip='wl-copy'
fi
