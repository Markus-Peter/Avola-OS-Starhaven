#!/usr/bin/bash
# Before the start-up picture: lays the words of the chosen language where its script looks first.
folder=/usr/share/plymouth/themes/avola-supernova
read -ra args < /proc/cmdline
for arg in "${args[@]}"; do
    [[ $arg =~ ^avola\.words=([a-zA-Z_]+)$ && -s $folder/words-${BASH_REMATCH[1]}.png ]] || continue
    cp "$folder/words-${BASH_REMATCH[1]}.png" /run/avola-words.png
done
exit 0
