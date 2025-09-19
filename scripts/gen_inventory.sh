#!/usr/bin/env bash
############################################################
# generate_inventory.sh
# Generates Ansible inventory from Multipass VMs on host
############################################################

HOST_USER="maxwell"
HOST_IP="192.168.0.150"
VM_NAMES=("k3s-server" "k3s-agent1")
KEY_PATH="/home/ubuntu/.ssh/mgmt_id"

# Use existing ansible folder
ANSIBLE_DIR="/home/ubuntu/host-home/projects/crash_k8s/cloudNative-auto/ansible"
INVENTORY_FILE="$ANSIBLE_DIR/inventory.ini"

# Make sure ansible folder exists
mkdir -p "$ANSIBLE_DIR"

# Start writing inventory
echo "[k3s_nodes]" > "$INVENTORY_FILE"

for VM in "${VM_NAMES[@]}"; do
    VM_IP=$(ssh ${HOST_USER}@${HOST_IP} "multipass info ${VM} --format json" \
        | jq -r ".info[\"${VM}\"].ipv4[0]")
    echo "${VM} ansible_host=${VM_IP} ansible_user=ubuntu ansible_ssh_private_key_file=${KEY_PATH}" >> "$INVENTORY_FILE"
done

# Add the host machine to the inventory
echo "" >> "$INVENTORY_FILE"
echo "[host_machine]" >> "$INVENTORY_FILE"
echo "${HOST_IP} ansible_user=${HOST_USER} ansible_ssh_private_key_file=${KEY_PATH}" >> "$INVENTORY_FILE"

echo "✅ Inventory generated at $INVENTORY_FILE"
cat "$INVENTORY_FILE"
