#!/bin/sh
set -eu
file=$1
ext=${file##*.}
tmp="$file.mdp.$ext"
ffmpeg -y -loglevel error -i "$file" -map 0:v:0 -map_metadata 0 -c copy -an "$tmp"
mv "$tmp" "$file"
