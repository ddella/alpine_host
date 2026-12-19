#!/bin/bash
# Add "/etc/profile.d/motd.sh"
# delete "sudo vi /etc/motd"
# Clear ANSI color escape codes
RESET="\033[0m"
BOLD="\033[1m"
GREEN="\033[32m"
CYAN="\033[36m"
YELLOW="\033[33m"

echo -e "${BOLD}${CYAN}================================= SYSTEM STATS =================================${RESET}"
echo -e "${GREEN}.... Hostname:${RESET}  $(hostname)"
echo -e "${GREEN}.... Uptime:${RESET}   $(uptime)"
echo -e "${GREEN}.... Memory:${RESET}    $(free -h | awk '/Mem:/ {print $3 " used / " $2 " Total"}')"
echo -e "${GREEN}.... Disk:${RESET}      $(df -h / | awk 'NR==2 {print $3 " / " $2}')"
echo -e "${GREEN}.... Load Avg:${RESET}  $(cat /proc/loadavg | awk '{print $1 ", " $2 ", " $3}')"
echo -e "${GREEN}.... Kernel:${RESET}    $(uname -r)"
echo -e "${BOLD}${CYAN}================================================================================${RESET}"

