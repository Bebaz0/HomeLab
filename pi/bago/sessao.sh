#!/bin/sh
# Corre dentro do labwc: roda o ecrã e mantém o teclado e o Bago abertos.
wlr-randr --output DSI-2 --transform 90
export XDG_CURRENT_DESKTOP=labwc
# Teclado português e escuro, que só aparece quando se toca num campo de texto.
gsettings set org.gnome.desktop.input-sources sources "[('xkb', 'pt')]"
gsettings set org.gnome.desktop.a11y.applications screen-keyboard-enabled true
GTK_THEME=Adwaita:dark squeekboard &
(sleep 3; wtype -M logo -k h -m logo) & # esconde o rato, ver labwc/rc.xml
while :; do
  "$HOME/bago/bin/bago-screen" localhost:7300
  sleep 2
done
