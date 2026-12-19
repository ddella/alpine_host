#!/usr/bin/env python3
# This script extracts and displays information about network interfaces managed by teamd.
# It uses the `teamdctl` command to get the state of the team interface and parses the JSON output.
# The script prints details such as interface name, link status, aggregator ID, partner system,
# partner port, partner state, and local state.

# This script extracts and displays information about network interfaces managed by teamd.
# It uses the `teamdctl` command to get the state of the team interface and parses the JSON output.
# The script prints details such as interface name, link status, aggregator ID, partner system,
# partner port, partner state, and local state.
import subprocess
import json

### Load JSON from a file or stdin
# with open("teamd_state_dump.json", "r") as f:
#     data = json.load(f)

# Run the command and capture output
cmd = ["sudo", "teamdctl", "team0", "state", "dump"]
result = subprocess.run(cmd, capture_output=True, text=True)

# Check for errors
if result.returncode != 0:
  print("Error running teamdctl:", result.stderr)
  exit(1)

# Parse JSON output
data = json.loads(result.stdout)
print("\nTeam Device Information")
print("-" * 40)

for team, details in data.get("team_device", {}).items():
  ifname = details.get("ifname", "unknown")
  dev_addr = details.get("dev_addr", "unknown")

team = data.get("setup", {})
talgo = team.get("kernel_team_mode_name", "unknown")
tmode = team.get("runner_name", "unknown")

print(f"Interface: {ifname}")
print(f"  MAC addr:  {dev_addr}")
print(f"  Team Mode: {tmode}")
print(f"  Team Algo: {talgo}")
print("-" * 40)

print("\nPhysical Device Information")
print("-" * 40)
# Loop through ports and extract desired info
for iface, details in data.get("ports", {}).items():
  runner = details.get("runner", {})
  partner = runner.get("partner_lacpdu_info", {})
  aggregator = runner.get("aggregator", {})
  link_up = details.get("link", {}).get("up", "unknown")
  state = runner.get("state", "unknown")

  print(f"Interface: {iface}")
  print(f"  Link Up: {link_up}")
  print(f"  Aggregator ID: {aggregator.get('id')}")
  print(f"  Partner System: {partner.get('system')}")
  print(f"  Partner Port: {partner.get('port')}")
  print(f"  Partner State: {partner.get('state')}")
  print(f"  Local State: {state}")

  print("-" * 40)
