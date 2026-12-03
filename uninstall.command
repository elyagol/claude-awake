#!/bin/bash
# Double-click to remove and restore normal sleep.
sudo launchctl bootout system/com.elyagol.claude-lid-awake 2>/dev/null
sudo rm -f /Library/LaunchDaemons/com.elyagol.claude-lid-awake.plist /usr/local/libexec/claude-lid-awake.sh /var/run/claude-lid-awake.state
sudo pmset -a disablesleep 0
echo "Removed. Normal sleep restored. You can close this window."
