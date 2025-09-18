#!/usr/bin/env bash
############################################################
# ansible_apply.sh
# Run pre-tasks and all roles via site.yml
############################################################

# Absolute or relative paths
PRE_TASKS_PLAYBOOK="../ansible/playbooks/pre_tasks/add_host_keys.yml"
INVENTORY="../ansible/inventory.ini"
SITE_PLAYBOOK="../ansible/playbooks/site.yml"

echo "Running pre-tasks: adding host keys..."
ansible-playbook -i "$INVENTORY" "$PRE_TASKS_PLAYBOOK"

echo "Running all roles via site.yml..."
ansible-playbook -i "$INVENTORY" "$SITE_PLAYBOOK"

# New playbook for updating the host machine's /etc/hosts
HOST_DNS_PLAYBOOK="../ansible/playbooks/update_host_dns.yml"

echo "Updating host machine's /etc/hosts for cluster access..."
ansible-playbook -i "$INVENTORY" "$HOST_DNS_PLAYBOOK" --ask-become-pass

echo "All tasks completed successfully."

