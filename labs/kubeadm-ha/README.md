# PE Bootcamp Phase 1 lab (VirtualBox + Vagrant)

The course's Phase 1 cluster, built on one 24 GB Mac. It has 3 control planes and 2
workers on a VirtualBox host-only network, so it works on any Wi-Fi. keepalived floats
one VIP straight onto the apiservers. Cilium runs with no kube-proxy, announces
LoadBalancer IPs on that network, and serves the Gateway API.

```
            Host-only network 192.168.56.0/24        this Mac = admin workstation
                              │
                 kyl-vip 192.168.56.10:6443   ← keepalived, health-checks the apiserver
                              │
        kyl-cp1 .11 ────── kyl-cp2 .12 ────── kyl-cp3 .13     apiserver + stacked etcd
        kyl-w1  .14        kyl-w2  .15                         Cilium (no kube-proxy)
                              │
         LoadBalancer IPs .200–.207 ← Cilium L2 announcement ← Cilium Gateway
```

| Pinned | Version |
|---|---|
| Ubuntu | 26.04 (`bento/ubuntu-26.04`) |
| Kubernetes | 1.36.5, the newest minor Cilium 1.20 tests |
| containerd | 2.x from Docker's apt repo |
| Cilium | 1.20.3, the course's pin |
| Gateway API CRDs | v1.6.3, the version Cilium 1.20.3 builds against |
| OpenEBS chart | 4.6.2 |
| nfs-subdir-external-provisioner chart | 4.0.18 |

**How this lab differs from the course:**
- **Sizing.** Control planes are 2 vCPU / 2.5 GB and there are two 2 vCPU / 3 GB workers,
  about 13.5 GB in total. The course suggests 4 GB control planes and three 8 GB workers,
  which needs 36 GB. On a 32 GB Mac: `CP_MEMORY=3072 WK_MEMORY=4096 WORKER_COUNT=3`.
- **Network.** The course puts the nodes on the LAN. Here they are host-only, so only this
  Mac reaches the VIP and LoadBalancer IPs. Bridging over Wi-Fi stops the host itself
  reaching the VIP. To expose the lab on a LAN, bridge to Ethernet: see the `Vagrantfile`.
- **Interfaces.** Each VM also has a VirtualBox NAT adapter for internet access. So
  kubelet, kubeadm and Cilium are pinned to the lab IP.
- **API certificate.** It also lists the VIP's IP. The course's `kubeadm init` only adds the
  name `kyl-vip`, but Cilium connects by IP.
- **keepalived** uses unicast VRRP with no password, and its check is a single `curl -f`.
  Without `-f`, curl succeeds even when the apiserver answers with an error.
- **Tuning** (lesson 0005) runs at provision time, with a smaller conntrack table to suit
  3 GB nodes.

An earlier build put HAProxy on `:8443` in front of the apiservers. It is still on the
`feat/phase1-kubeadm-ha-lab` branch; this one uses the course's `:6443` so lesson commands
work unchanged.

## 0. Before you start

1. **Install the tools:** `brew install --cask virtualbox vagrant`, and `mise install` in the
   repo root for `kubectl`, `helm` and `cilium`. If macOS asks, approve Oracle under
   **System Settings → Privacy & Security** and restart.
2. **Allow local network access.** If macOS asks whether your terminal may find devices on
   the local network, allow it, or `kubectl` can't reach the VMs.
3. **Turn Cloudflare WARP off.** It takes over routing and DNS.
4. **Free some memory.** Close heavy apps and leave Colima stopped.
5. **Keep the Mac awake** while you work: run `caffeinate -i` in a spare terminal.
6. **Optional: graph every VM in Beszel.** With the Beszel hub running on `mbp`, create a
   universal token under **Settings → Tokens**, then export these before `vagrant up`
   (or put them in the repo's gitignored `.envrc.local`). Each node's agent dials the
   hub and registers itself under its hostname:
   ```bash
   export BESZEL_KEY="$(ssh-keygen -y -f ~/.local/beszel/beszel_data/id_ed25519)"
   export BESZEL_TOKEN="<universal token>"
   export BESZEL_HUB_URL="http://192.168.1.120:8090"
   ```
   Agents dial the hub, not the other way round: macOS Local Network privacy blocks an
   unsigned hub running as a background service from opening LAN connections.

## Lesson 0001: Hosts and the container runtime

```bash
cd labs/kubeadm-ha
vagrant up            # 5 VMs, 10–15 min
```

Every node gets swap off, `overlay` and `br_netfilter`, sysctls, and containerd 2.x
with the systemd cgroup driver, held like the course's step 8 (the package is
`containerd.io` from Docker's repo). It also gets pinned kubelet, kubeadm and kubectl, and
`--node-ip` set to its lab IP. Clock sync, kernel limits
and the journal cap from lesson 0005 are applied too. The control planes also get keepalived.

**Check your win:**
```bash
for n in kyl-cp1 kyl-cp2 kyl-cp3 kyl-w1 kyl-w2; do
  vagrant ssh $n -c "sudo crictl info >/dev/null && echo $n ok"
done
ping -c1 192.168.56.10      # VIP already answers: kyl-cp1 holds it before init
```

## Lesson 0002: The HA control plane with kubeadm

**First control plane:**
```bash
vagrant ssh kyl-cp1
sudo kubeadm init --config kubeadm-config.yaml --upload-certs | tee init.out
exit
```

The generated `kubeadm-config.yaml` sets these options:
- `controlPlaneEndpoint: kyl-vip:6443`
- `advertiseAddress: 192.168.56.11`
- `apiServer.certSANs: [192.168.56.10]`. kubeadm only adds the endpoint's name, and
  Cilium reaches the API by the VIP's IP.
- `skipPhases: [addon/kube-proxy]`

`init.out` holds two join commands, and the `--certificate-key` expires after 2 hours.

**kubectl through the VIP.** Run these on the Mac:
```bash
grep -q kyl-vip /etc/hosts || echo "192.168.56.10 kyl-vip" | sudo tee -a /etc/hosts
umask 077                  # it holds cluster-admin credentials
KC=../../.kube/bootcamp.yaml     # the repo's .envrc already points KUBECONFIG here
# Write to a temp file first: if the login fails, `> $KC` would leave it empty.
vagrant ssh kyl-cp1 -c "sudo cat /etc/kubernetes/admin.conf" > $KC.new \
  && grep -q client-key-data $KC.new && mv $KC.new $KC
kubectl get nodes          # kyl-cp1 NotReady: expected, no CNI yet
```

> **If kubectl tries `localhost:8080`, the kubeconfig is empty or missing.** Fetch it
> again with the commands above.

**Join kyl-cp2 and kyl-cp3.** Use the `--control-plane` command from `init.out`,
adding each node's own lab IP:
```bash
vagrant ssh kyl-cp2 -c "sudo kubeadm join kyl-vip:6443 --token <token> \
  --discovery-token-ca-cert-hash sha256:<hash> \
  --control-plane --certificate-key <key> \
  --apiserver-advertise-address 192.168.56.12"
```
Use `192.168.56.13` on kyl-cp3. **Don't drop `--apiserver-advertise-address`.** Without
it, kubeadm uses the NAT interface (10.0.2.15, the same on every VM), and the etcd
members can't reach each other.

**Join the workers** with the plain join command:
```bash
for w in kyl-w1 kyl-w2; do
  vagrant ssh $w -c "sudo kubeadm join kyl-vip:6443 --token <token> --discovery-token-ca-cert-hash sha256:<hash>"
done
```

If more than 2 hours have passed, or `init.out` is lost, generate fresh credentials on
kyl-cp1. Pass `--config`: without it, `upload-certs` can time out bootstrapping the
admin user.
```bash
sudo kubeadm init phase upload-certs --upload-certs --config kubeadm-config.yaml
sudo kubeadm token create --print-join-command
```

**Never re-run `kubeadm init` to get the join commands back.** On an initialised node
it fails its preflight checks, and `| tee init.out` overwrites the file with the
failure. Check `kubectl get nodes` first.

**Check your win:**
```bash
kubectl get nodes -o wide        # 5 nodes, all NotReady, INTERNAL-IP all 192.168.56.x
kubectl -n kube-system exec etcd-kyl-cp1 -- etcdctl \
  --cacert /etc/kubernetes/pki/etcd/ca.crt \
  --cert /etc/kubernetes/pki/etcd/server.crt \
  --key /etc/kubernetes/pki/etcd/server.key \
  member list -w table           # 3 members, all started
kubectl get --raw /healthz       # ok
kubectl -n kube-system get ds kube-proxy   # NotFound: correct
```

## Lesson 0003: Cilium, the kube-proxy-free CNI

The Gateway API CRDs go in first, because Cilium only creates its `GatewayClass` if they
already exist.

```bash
kubectl apply -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.6.3/standard-install.yaml
helm repo add cilium https://helm.cilium.io/ && helm repo update
helm install cilium cilium/cilium --version 1.20.3 -n kube-system -f manifests/cilium-values.yaml
cilium status --wait
```

Key values in `manifests/cilium-values.yaml`:
- `kubeProxyReplacement: true`
- `k8sServiceHost: 192.168.56.10` (the VIP). It must be an IP, because the agent starts
  before CoreDNS. If the operator crash-loops with `x509: certificate is valid for …
  not 192.168.56.10`, the apiserver certs lack that SAN: see `certSANs` in Lesson 0002.
- `ipam.mode: kubernetes`. Cilium's default pod range overlaps the NAT network.
- `l2announcements` on, ready for the next lesson.

**Check your win:**
```bash
cilium status                                  # KubeProxyReplacement: True, all OK
kubectl get nodes                              # all 5 Ready
kubectl -n kube-system rollout restart deploy coredns   # both pods often start on one node
kubectl -n kube-system get pods -l k8s-app=kube-dns -o wide   # want two different nodes
cilium connectivity test                       # several minutes; all green
cilium connectivity test --cleanup
```

## Lesson 0004: The LAN-facing load balancer

Follows the course lesson 0004 and Cilium's L2 announcement docs. Notes:
[Day 4](../../docs/days/day-04-cilium-lb-kernel-tuning.md).

```bash
kubectl apply -f manifests/cilium-lb.yaml      # pool .200–.207 + L2 policy on workers
kubectl create deployment hello --image=traefik/whoami:v1.11.0
kubectl expose deployment hello --port 80 --type LoadBalancer
kubectl get svc hello                          # EXTERNAL-IP 192.168.56.200
```

**Check your win.** `curl` the IP from the Mac, outside the cluster:
```bash
curl http://192.168.56.200/
kubectl get leases -n kube-system | grep l2announce   # which worker answers ARP
kubectl delete svc,deploy hello
```

## Lesson 0005: Node and kernel tuning

Already applied by `scripts/tuning.sh`. Prove it survives a reboot:
```bash
vagrant reload kyl-w1
vagrant ssh kyl-w1 -c "sysctl net.netfilter.nf_conntrack_max net.core.somaxconn"
kubectl get nodes                              # kyl-w1 returns Ready on its own
```

## Lesson 0011: Persistent storage

**Node-local class (default):**
```bash
helm repo add openebs https://openebs.github.io/openebs
helm upgrade --install openebs openebs/openebs --version 4.6.2 \
  -n openebs --create-namespace -f manifests/openebs-values.yaml
```

**Shared class.** kyl-cp3 doubles as the NFS server, and every node needs the NFS client:
```bash
vagrant ssh kyl-cp3 -c 'sudo apt-get install -y nfs-kernel-server && sudo mkdir -p /srv/nfs/pe-lab /etc/exports.d &&
  echo "/srv/nfs/pe-lab 192.168.56.0/24(rw,sync,no_subtree_check,no_root_squash)" | sudo tee /etc/exports.d/pe-lab.exports &&
  sudo exportfs -ra && sudo systemctl enable --now nfs-server && sudo exportfs -v'
for n in kyl-cp1 kyl-cp2 kyl-cp3 kyl-w1 kyl-w2; do vagrant ssh $n -c "sudo apt-get install -y nfs-common"; done

helm repo add nfs-subdir-external-provisioner https://kubernetes-sigs.github.io/nfs-subdir-external-provisioner/
helm upgrade --install nfs-subdir nfs-subdir-external-provisioner/nfs-subdir-external-provisioner \
  --version 4.0.18 -n nfs-provisioner --create-namespace -f manifests/nfs-values.yaml
kubectl get storageclass                       # openebs-hostpath (default), nfs
kubectl get pods -n nfs-provisioner            # 1/1 Running
```

**If the NFS pod stays in `ContainerCreating`**, read the reason with
`kubectl -n nfs-provisioner get events`:
- `bad option … need a /sbin/mount.<type> helper`: that node has no `nfs-common`.
- `access denied by server`: kyl-cp3 isn't exporting the folder. `sudo exportfs -v` there
  must list `/srv/nfs/pe-lab`.

After fixing it, run `kubectl -n nfs-provisioner rollout restart deploy` to retry at once.

## Lesson 0012: HTTP routing with the Gateway API

Notes: [Day 6](../../docs/days/day-06-gateway-api.md).

```bash
kubectl get gatewayclass                       # cilium
kubectl apply -f manifests/gateway.yaml -f manifests/hello.yaml
kubectl -n platform-ingress get gateway        # PROGRAMMED True, ADDRESS 192.168.56.200
curl -s http://hello.192-168-56-200.nip.io | head -1
```

If `curl` can't resolve the name, your router is blocking DNS answers with private IPs.
Use `curl -H "Host: hello.192-168-56-200.nip.io" http://192.168.56.200/`.

**Optional: Envoy Gateway instead.** `manifests/envoy-gateway.yaml` and `demo-app.yaml` run
the same idea on Envoy Gateway v1.9.2, for the comparison in Day 6:
```bash
helm install eg oci://docker.io/envoyproxy/gateway-helm --version v1.9.2 \
  -n envoy-gateway-system --create-namespace
kubectl apply -f manifests/envoy-gateway.yaml -f manifests/demo-app.yaml
```

## Lesson 0006 preview: lose a control plane

```bash
vagrant halt kyl-cp1
kubectl get nodes                     # still answers: VIP moved, etcd 2/3 quorum
vagrant ssh kyl-cp2 -c "ip -br -4 a | grep 192.168.56.10"
vagrant up kyl-cp1                    # VIP moves back once its apiserver is healthy
```

## Tear down

```bash
vagrant destroy -f
```
