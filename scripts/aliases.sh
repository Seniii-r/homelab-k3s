# Homelab shortcuts — source from ~/.bashrc on the devbox
alias gui-up='kubectl scale deploy/desktop -n workspace --replicas=1'
alias gui-down='kubectl scale deploy/desktop -n workspace --replicas=0'
alias lab-up='kubectl scale deploy --all -n lab --replicas=1'
alias lab-down='kubectl scale deploy --all -n lab --replicas=0'

# "gui up" / "lab up" style (space instead of dash)
gui() { case "$1" in up) gui-up ;; down) gui-down ;; *) echo "usage: gui up|down" ;; esac; }
lab() { case "$1" in up) lab-up ;; down) lab-down ;; *) echo "usage: lab up|down" ;; esac; }
