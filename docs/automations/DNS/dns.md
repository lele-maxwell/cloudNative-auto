Perfect! We can extend the playbook so it handles all your services:

* `gitea.local`
* `keycloak.local`
* `drone.local`
* `argocd.local`
* `linkerd.local`

Here’s the updated **Ansible playbook**:

---

### **File:** `ansible/playbooks/update_ingress_hosts.yml`

```yaml
---
- name: Update /etc/hosts with Ingress IP for local services
  hosts: k3s_nodes
  become: yes
  gather_facts: yes
  vars:
    ingress_namespace: kube-system
    ingress_service_name: traefik
    hostnames_to_update:
      - gitea.local
      - keycloak.local
      - drone.local
      - argocd.local
      - linkerd.local

  tasks:

    - name: Get Ingress Service info
      k8s_info:
        kind: Service
        namespace: "{{ ingress_namespace }}"
        name: "{{ ingress_service_name }}"
      register: ingress_svc
      ignore_errors: yes

    - name: Determine Ingress IP
      set_fact:
        ingress_ip: >-
          {{ ingress_svc.resources[0].status.loadBalancer.ingress[0].ip
             if ingress_svc.resources[0].status.loadBalancer is defined
             else ansible_host }}
      when: ingress_svc.resources is defined and ingress_svc.resources | length > 0

    - name: Ensure ingress_ip is set
      fail:
        msg: "Cannot determine Ingress IP. Check your ingress service."
      when: ingress_ip is not defined

    - name: Update /etc/hosts for each hostname
      lineinfile:
        path: /etc/hosts
        regexp: "{{ item }}"
        line: "{{ ingress_ip }} {{ item }}"
        state: present
      loop: "{{ hostnames_to_update }}"
      notify:
        - Print updated hosts

  handlers:
    - name: Print updated hosts
      debug:
        msg: "/etc/hosts updated with {{ ingress_ip }} for {{ hostnames_to_update }}"
```

---

### **How This Works**

1. Fetches Traefik service in `kube-system` and tries to read its **LoadBalancer IP**.
2. If no LB IP is available (e.g., bare-metal), it defaults to the node’s IP.
3. Loops through all hostnames and writes them to `/etc/hosts`.
4. Ensures your browser and any processes on the node resolve `gitea.local`, `keycloak.local`, `drone.local`, `argocd.local`, `linkerd.local`.

---

If you want, I can **also modify this playbook** so it **waits until each pod is actually ready** and only then updates `/etc/hosts`. This prevents DNS pointing to an Ingress IP before services are accessible.

Do you want me to do that?
