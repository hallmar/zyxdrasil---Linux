#!/bin/bash
ps -ef | grep 'oscnotify' | grep -v grep | grep -v run | awk '{print $2}' | xargs -r kill -9
cd "$(dirname "$0")"
nohup ./oscnotify -path /home/we/dust/code/zyxdrasil/ >/dev/null 2>&1 &
nohup ./oscnotify -path /home/we/dust/data/zyxdrasil/pages/ -addr "/oscpage" >/dev/null 2>&1 &
