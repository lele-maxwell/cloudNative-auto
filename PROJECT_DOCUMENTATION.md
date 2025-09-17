# Project Automation Documentation

This document provides a comprehensive overview of the project's automation, from infrastructure provisioning to application deployment and configuration.

## 1. High-Level Overview

The automation is orchestrated by the `run-all.sh` script, which executes a sequence of scripts to provision and configure the entire environment. The process can be broken down into the following stages:

1.  **Infrastructure Provisioning**: Terraform is used to create the virtual machines for the K3s cluster using Multipass.
2.  **Configuration Management**: Ansible is used to configure the nodes, set up a local Docker registry, install the K3s cluster, and prepare the environment for the cloud-native applications.
3.  **GitOps**: Argo CD is employed for GitOps, managing the deployment of Drone, Gitea, and Linkerd from a Git repository.
4.  **Application Deployment**: A series of shell scripts handles the deployment and configuration of other essential components, including CNPG, Keycloak, and the main application.

## 2. Main Entry Point

The main entry point for the automation is the `cloudNative/srcipts-auto/run-all.sh` script. This script is responsible for executing all the other automation scripts in the correct order.

```bash
#!/usr/bin/env bash
set -euo pipefail

SCRIPTS_DIR="/home/maxwell/projects/crash_k8s/cloudNative-auto/cloudNative/srcipts-auto"

# List scripts in the correct order
SCRIPTS=(
  "creatNamespace.sh"
  "gitea-setup.sh"
  "drone-gitea.sh"
  "drone-aplly.sh"
  "keycloak.sh"
  "cnpg.sh"
  "argocd-setup.sh"
  "linkerd-setup.sh"
  "todoapp-deploy.sh"
)

for script in "${SCRIPTS[@]}"; do
  SCRIPT_PATH="$SCRIPTS_DIR/$script"

  # Check if script exists
  if [[ ! -f "$SCRIPT_PATH" ]]; then
    echo "❌ Script not found: $SCRIPT_PATH"
    exit 1
  fi

  # Ensure it's executable
  if [[ ! -x "$SCRIPT_PATH" ]]; then
    echo "⚠️  Script not executable, fixing permissions: $SCRIPT_PATH"
    chmod +x "$SCRIPT_PATH"
  fi

  echo "▶️ Running $script..."
  "$SCRIPT_PATH"
  
  # Success message
  echo "✅ Successfully completed: $script"
done

echo "🎉 All scripts executed successfully!"
```

## 3. Terraform Infrastructure Provisioning

Terraform is used to provision the virtual machines for the K3s cluster. The main configuration file is `terraform/main.tf`.

### `terraform/main.tf`

This file defines the following resources:

*   **Multipass VMs**: It creates two virtual machines, `k3s-server` and `k3s-agent1`, using the `multipass` provider.
*   **SSH Key Injection**: It copies the SSH public key from the management VM to the host and then injects it into the newly created VMs to allow for passwordless access.

```terraform
############################################################
# Terraform main.tf for Day 1-2 (Option 1 with safe injection)
# - Terraform runs inside mgmt VM
# - Multipass runs on host
# - This will:
#     1) copy mgmt VM public key (local file) to the host
#     2) create multipass VMs on the host
#     3) transfer the public key from host into each VM and append to authorized_keys
############################################################

provider "null" {}

# Host connection info (host = machine where Multipass is installed)
variable "host_user" { default = "maxwell" }
variable "host_ip"   { default = "192.168.4.183" }

# VMs to create: name -> specs
variable "vm_specs" {
  default = {
    "k3s-server" = { cpus = 2, mem = "2G", disk = "10G" }
    "k3s-agent1" = { cpus = 2, mem = "3G", disk = "10G" }
  }
}

# Location of the mgmt VM public key (path on mgmt VM where Terraform runs)
variable "mgmt_pub_key_file" {
  default = "/home/ubuntu/.ssh/mgmt_id.pub"
}

# This null_resource will:
#  - copy the mgmt pubkey to the host (using file provisioner)
#  - run multipass commands on the host (using remote-exec)
resource "null_resource" "create_and_inject" {
  for_each = var.vm_specs

  # copy the mgmt public key from the mgmt VM -> host:/home/<host_user>/mgmt_id_${each.key}.pub
  provisioner "file" {
    connection {
      host        = var.host_ip
      user        = var.host_user
      # Terraform will use the mgmt VM's private key to SSH to the host.
      private_key = file("/home/ubuntu/.ssh/mgmt_id")
      # optionally add agent_forwarding = true if you prefer
    }

    # source is local to where Terraform runs (mgmt VM). destination is on the host.
    source      = var.mgmt_pub_key_file
    destination = "/home/${var.host_user}/mgmt_id_${each.key}.pub"
  }

  # Run commands on the host to create the multipass VM and transfer+inject the key
  provisioner "remote-exec" {
    connection {
      host        = var.host_ip
      user        = var.host_user
      private_key = file("/home/ubuntu/.ssh/mgmt_id")
    }

    inline = [
      # create VM (idempotent-ish: `|| true` prevents this failing if VM already exists)
      "echo 'Launching ${each.key} on host…'",
      "multipass launch --name ${each.key} --cpus ${each.value.cpus} --mem ${each.value.mem} --disk ${each.value.disk} 22.04 || echo 'launch returned non-zero (vm may already exist)'",

      # transfer the public key file that we uploaded to the host into the VM's filesystem
      "echo 'Transferring public key into ${each.key}…'",
      "multipass transfer /home/${var.host_user}/mgmt_id_${each.key}.pub ${each.key}:/home/ubuntu/mgmt_id.pub",

      # append to authorized_keys inside the VM, set perms and owner
      "echo 'Appending key inside ${each.key} and fixing perms…'",
      "multipass exec ${each.key} -- bash -lc \"mkdir -p /home/ubuntu/.ssh && cat /home/ubuntu/mgmt_id.pub >> /home/ubuntu/.ssh/authorized_keys && chmod 600 /home/ubuntu/.ssh/authorized_keys && chown ubuntu:ubuntu /home/ubuntu/.ssh/authorized_keys\"",

      "echo 'Cleaning up host-side temp pubkey file...'",
      "rm -f /home/${var.host_user}/mgmt_id_${each.key}.pub",

      # show info for debugging
      "multipass info ${each.key} --format json || true"
    ]
  }

  # Trigger re-run if the mgmt public key file changes (forces reprovisioning)
  triggers = {
    mgmt_pub_key_hash = filemd5(var.mgmt_pub_key_file)
  }
}

# Output the VM names created so you can fetch IPs later with multipass directly on host (or via script)
output "vm_names" {
  value = keys(var.vm_specs)
}
```

## 4. Ansible Configuration Management

Ansible is used to configure the nodes after they have been provisioned by Terraform. The main playbook is `ansible/playbooks/site.yml`.

### `ansible/playbooks/site.yml`

This playbook applies the following roles to all `k3s_nodes`:

*   **base**: Installs base packages, configures Docker, and sets up the `/etc/hosts` file.
*   **registry**: Sets up a local Docker registry on the `k3s-server` node and pre-pulls the required images.
*   **k3s**: Installs and configures the K3s cluster, setting up the server and agent nodes.
*   **cn**: Prepares the environment for the cloud-native applications, creating the necessary directories.

```yaml
- hosts: k3s_nodes
  become: true
  roles:
    - base
    - registry
    - k3s
    - cn
```

### `ansible/group_vars/all.yml`

This file defines the global variables used in the Ansible playbooks.

```yaml
ssh_public_key: ~/.ssh/mgmt_id.pub
registry_host: registry.local
registry_port: 5000
k3s_token: "K1053261e34c041493cc3c98362a6e453077009662b76bbdb65c73e7003a4199d43::server:a4e663090258447a03ca84c27558b0f1"

# Images to pre-pull into local registry (server only)
prepull_images:
  - quay.io/keycloak/keycloak:24.0.5
  - ghcr.io/cloudnative-pg/cloudnative-pg:1.23.0
  - ghcr.io/cloudnative-pg/postgresql:16.2
  - gitea/gitea:1.22.3
  - cr.l5d.io/linkerd/controller:edge-25.8.5
  - cr.l5d.io/linkerd/proxy:edge-25.8.5
  - nginx:1.25.5
  - alpine:3.19
  - busybox:1.36.0
  - quay.io/argoproj/argocd:v3.1.5
  - ghcr.io/dexidp/dex:v2.43.0
  - public.ecr.aws/docker/library/redis:7.2.7-alpine
  - drone/drone:2
  - drone/drone-runner-kube:1.0.0-rc.5
  - gitea/gitea:1.22.3
```

## 5. Kubernetes GitOps Setup

Argo CD is used for GitOps to manage the deployment of Drone, Gitea, and Linkerd.

### `cloudNative/infra/gitops/argocd/application.yaml`

This file defines the Argo CD application, which is configured to sync with a Git repository and deploy the application manifests.

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: myapp-argocd
  namespace: argocd
spec:
  project: default
  source:
    repoURL: "http://gitea.local/gitops-repo.git"
    targetRevision: HEAD
    path: manifests
  destination:
    server: https://kubernetes.default.svc
    namespace: myapp
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
```

## 6. Individual Automation Scripts

The `cloudNative/srcipts-auto` directory contains a series of scripts that are executed by the `run-all.sh` script. These scripts are responsible for deploying and configuring the various components of the infrastructure.

### `argocd-setup.sh`

This script installs and configures Argo CD.

### `cnpg.sh`

This script deploys the CloudNativePG operator and a PostgreSQL cluster.

### `creatNamespace.sh`

This script creates the necessary Kubernetes namespaces.

### `drone-aplly.sh`

This script applies the Drone CI manifests.

### `drone-gitea.sh`

This script configures the integration between Drone and Gitea.

### `gitea-setup.sh`

This script deploys and configures Gitea.

### `keycloak.sh`

This script deploys and configures Keycloak.

### `linkerd-setup.sh`

This script installs and configures Linkerd.

### `todoapp-deploy.sh`

This script deploys the main application.

## 7. Conclusion

This document has provided a comprehensive overview of the project's automation. By following the steps outlined in this document, you can provision and configure the entire environment from scratch.
