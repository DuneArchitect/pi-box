Install Pi under `/opt/pi` instead of the Pi agent directory, so the host ~/.pi/agent can be mounted at /home/agent/.pi/agent without conflict.
- Remove PI_CODING_AGENT_SESSION_DIR and PI_TELEMETRY env variables.
