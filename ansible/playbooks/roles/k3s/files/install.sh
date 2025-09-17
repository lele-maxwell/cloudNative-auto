#!/usr/bin/env bash
set -euo pipefail

ROLE="${K3S_ROLE:-server}"
K3S_BIN="/usr/local/bin/k3s"
SYSTEMD_DIR="/etc/systemd/system"

echo "Configuring K3s as ${ROLE}..."

if [[ ! -f "$K3S_BIN" ]]; then
  echo "K3s binary not found at $K3S_BIN"
  exit 1
fi

chmod +x "$K3S_BIN"

if [[ "$ROLE" == "server" ]]; then
  echo "Creating K3s server systemd unit..."
  cat <<EOF | sudo tee ${SYSTEMD_DIR}/k3s.service
[Unit]
Description=Lightweight Kubernetes
After=network.target

[Service]
ExecStart=${K3S_BIN} server --disable-agent
Restart=always
RestartSec=5s

[Install]
WantedBy=multi-user.target
EOF

  sudo systemctl daemon-reload
  sudo systemctl enable k3s
  sudo systemctl start k3s

  echo "K3s server service installed and started."

else
  SERVER_IP="${K3S_SERVER_IP:-}"
  if [[ -z "$SERVER_IP" ]]; then
    echo "K3S_SERVER_IP is required for agent nodes"
    exit 1
  fi

  echo "Fetching server node-token from $SERVER_IP..."
  TOKEN=$(ssh -o StrictHostKeyChecking=no ubuntu@"$SERVER_IP" "sudo cat /var/lib/rancher/k3s/server/node-token")

  echo "Creating K3s agent systemd unit..."
  cat <<EOF | sudo tee ${SYSTEMD_DIR}/k3s-agent.service
[Unit]
Description=Lightweight Kubernetes Agent
After=network.target

[Service]
ExecStart=${K3S_BIN} agent --server https://${SERVER_IP}:6443 --token ${TOKEN}
Restart=always
RestartSec=5s

[Install]
WantedBy=multi-user.target
EOF

  sudo systemctl daemon-reload
  sudo systemctl enable k3s-agent
  sudo systemctl start k3s-agent

  echo "K3s agent service installed and started."
fi
