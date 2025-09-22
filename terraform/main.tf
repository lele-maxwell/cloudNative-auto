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
variable "host_ip"   { default = "192.168.1.115" }

# VMs to create: name -> specs
variable "vm_specs" {
  default = {
    "k3s-server" = { cpus = 2, mem = "2G", disk = "10G" }
    "k3s-agent1" = { cpus = 4, mem = "5G", disk = "25G" }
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
