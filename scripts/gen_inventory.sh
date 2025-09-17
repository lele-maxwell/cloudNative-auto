#!/usr/bin/env bash
############################################################
# generate_inventory.sh
# Generates Ansible inventory from Multipass VMs on host
# Day 1-2: k3s-server + k3s-agent1
############################################################

HOST_USER="maxwell"
HOST_IP="192.168.4.183"
VM_NAMES=("k3s-server" "k3s-agent1")
KEY_PATH="/home/ubuntu/.ssh/mgmt_id"   # <-- add this line

mkdir -p ansible

echo "[k3s_nodes]" > ansible/inventory.ini

for VM in "${VM_NAMES[@]}"; do
    VM_IP=$(ssh ${HOST_USER}@${HOST_IP} "multipass info ${VM} --format json" \
        | jq -r ".info[\"${VM}\"].ipv4[0]")
    echo "${VM} ansible_host=${VM_IP} ansible_user=ubuntu ansible_ssh_private_key_file=${KEY_PATH}" >> ansible/inventory.ini
done

# Add the host machine to the inventory using existing variables
echo "" >> ansible/inventory.ini
echo "[host_machine]" >> ansible/inventory.ini
echo "${HOST_IP} ansible_user=${HOST_USER} ansible_ssh_private_key_file=${KEY_PATH}" >> ansible/inventory.ini

echo "Inventory generated at ansible/inventory.ini:"
cat ansible/inventory.ini
