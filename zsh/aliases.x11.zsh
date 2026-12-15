# X11-specifikus aliasok

# Vágólap
if (( $+commands[xclip] )); then
  alias clip='xclip -selection clipboard'
elif (( $+commands[xsel] )); then
  alias clip='xsel --clipboard --input'
fi
