# platform-engineering-bootcamp

Building an internal developer platform from scratch on Kubernetes, one component
at a time, during a Platform Engineering Bootcamp (Oct 2026 – May 2027).

Everything here is my own work. Course slides and instructor material are not published.

Notes are plain Markdown in [`docs/days/`](docs/days/), one page per session, read
directly on GitHub. Start with [Day 1](docs/days/day-01-intro.md).

## The lab today

[![Lab architecture: a Mac reaches three control planes through kyl-vip, and apps on two workers through lab-gateway](docs/images/lab-architecture.svg)](labs/kubeadm-ha/)

Moving dots show the traffic that works now. Dashed purple boxes come in Phase 2. Select
the picture to open the build guide.

## The full picture

The platform I'm building, laid out in the five planes of the internal developer platform
reference architecture (platformengineering.org). Each box is colored by my progress.

```mermaid
flowchart TB
  dev(["Developers and AI agents"])
  lan(["End users on the LAN"])

  subgraph DCP["1 · Developer control plane · Phase 5"]
    direction LR
    portal["Backstage<br/>catalog · scaffolder · TechDocs"]
    paths["Golden paths<br/>templates + escape hatch"]
    xp["Crossplane<br/>self-service infra claims"]
  end

  subgraph IDL["2 · Integration and delivery plane · Phase 2"]
    direction LR
    scm["GitLab<br/>repos · merge requests"]
    ci["GitLab CI<br/>build · test · SBOM"]
    reg["Container registry"]
    flux["Flux CD<br/>GitOps · SOPS secrets"]
  end

  subgraph SEC["3 · Security plane · Phases 3–4"]
    direction LR
    kc["Keycloak<br/>OIDC SSO"]
    bao["OpenBao + ESO<br/>secrets"]
    kyv["Kyverno<br/>admission policy"]
    cm["cert-manager<br/>TLS"]
    falco["Falco<br/>runtime detection"]
  end

  subgraph RES["4 · Resource plane · Phase 1"]
    direction LR
    gw["Gateway API<br/>HTTPRoute by hostname"]
    lb["Cilium L2 LB<br/>LAN IP pool"]
    cp["3× control plane<br/>kubeadm · etcd · VIP"]
    wk["2× workers<br/>containerd · tuned kernel"]
    net["Cilium eBPF CNI<br/>no kube-proxy"]
    ten["Tenancy<br/>namespaces · RBAC · quotas"]
    sto["Storage<br/>OpenEBS LocalPV · NFS"]
  end

  subgraph OBS["5 · Monitoring and logging plane · Phase 4"]
    direction LR
    otel["OpenTelemetry Collector"]
    lgtm["Loki · Grafana · Tempo · Mimir"]
    slo["SLOs · alerts · DORA"]
  end

  dev -->|self-service| portal
  portal --> paths
  portal --> xp
  paths -->|new repo| scm
  dev -->|git push| scm
  scm --> ci --> reg
  scm -->|desired state| flux
  reg -->|image updates| flux
  flux -->|reconcile| wk
  xp -->|claims| wk
  lan --> lb --> gw --> wk
  cp --- wk
  net --- wk
  ten --- wk
  sto --- wk
  kc -. SSO .-> portal
  kc -. SSO .-> scm
  bao -. secrets .-> wk
  kyv -. admit or deny .-> cp
  cm -. certificates .-> gw
  falco -. watches syscalls .-> wk
  wk -->|metrics · logs · traces| otel --> lgtm --> slo
  slo -. adoption and DORA .-> portal

  classDef done fill:#d1fae5,stroke:#059669,color:#064e3b
  classDef wip fill:#fef3c7,stroke:#d97706,color:#78350f
  classDef todo fill:#f3f4f6,stroke:#9ca3af,color:#374151
  class cp,net,lb,wk,gw,sto done
  class ten wip
  class portal,paths,xp,scm,ci,reg,flux,kc,bao,kyv,cm,falco,otel,lgtm,slo todo
```

🟩 built · 🟨 in progress · ⬜ not started

| Plane | What it answers | Bootcamp tools |
|---|---|---|
| Developer control plane | Where do developers start? | Backstage, golden paths, Crossplane |
| Integration and delivery | How does a commit reach the cluster? | GitLab + CI, registry, Flux CD |
| Security | Who is allowed, with which secrets, under which rules? | Keycloak, OpenBao, Kyverno, cert-manager, Falco |
| Resource | Where does it run, and how is it reached? | kubeadm HA, Cilium, Gateway API, storage, tenancy |
| Monitoring and logging | Is it healthy, and is the platform being used? | OpenTelemetry, LGTM, SLOs, DORA |

## Course

The bootcamp runs in phases. Each phase pairs concepts with a hands-on build, and each
day page below has my notes, the commands I ran, and my own thinking on the topic.


⬜ not started · 🟨 in progress · ✅ done

| Status | Phase | Stack | Done when |
|--------|-------|-------|-----------|
| ✅ | 0 · Thinking in platforms | — | I can name the platform's users, value, and scope |
| 🟨 | 1 · Compute foundation | kubeadm, Cilium, OpenEBS, Gateway API | A self-managed cluster is safe to be a platform |
| 🟨 | 2 · Platform control plane | GitLab CI, Flux CD | Everything ships from Git through one delivery loop |
| ⬜ | 3 · Cross-cutting capabilities | cert-manager, Keycloak, OpenBao, Kyverno | Identity, secrets, policy, and TLS reach every workload |
| ⬜ | 4 · Observability and security ops | OpenTelemetry + LGTM, Falco | The platform is measurable and defensible in production |
| ⬜ | 5 · Portal and golden paths | Backstage, Crossplane | A developer self-serves a new service end to end |
| ⬜ | 6 · Operate as a product | DORA, SPACE | The platform survives its own team and keeps its users |
| ⬜ | Capstone | — | One golden path, idea → production, measured |

## Session log

| Day | Date | Topic | Course |
|-----|------|-------|--------|
| 1 | 2026-10-17 | [Intro: what is platform engineering?](docs/days/day-01-intro.md) | — |
| 2 | | [Thinking in platforms](docs/days/day-02-thinking-in-platforms.md) | Phase 0 · lessons 0001–0006 |
| 3 | | [Kubernetes cluster provisioning](docs/days/day-03-k8s-cluster-provisioning.md) | Phase 1 · lessons 0001–0003 |
| 4 | | [Cilium load balancer and kernel tuning](docs/days/day-04-cilium-lb-kernel-tuning.md) | Phase 1 · lessons 0004–0005 |
| 5 | | [Multi-tenancy](docs/days/day-05-multi-tenancy.md) | Phase 1 · lesson 0007 |
| 6 | 2026-11-07 | [Gateway API](docs/days/day-06-gateway-api.md) | Phase 1 · lesson 0012 |
| 7 | 2026-11-08 | [Sizing for production](docs/days/day-07-sizing-for-production.md) | Phase 1 · lesson 0013 |
| 8 | | _notes to write_ | |
| 9 | | _notes to write_ | |
| 10 | | _notes to write_ | |
| 11 | | _notes to write_ | |
| 12 | | _notes to write_ | |
| 13 | | _notes to write_ | |
| 14 | 2026-11-29 | [Secrets in Git, safely: SOPS and age](docs/days/day-14-secrets-in-git.md) | Phase 2 · lesson 0011 |
| 15 | | _notes to write_ | |
| 16 | | _notes to write_ | |
| 17 | | _notes to write_ | |
| 18 | | _notes to write_ | |
| 19 | | _notes to write_ | |
| 20 | | _notes to write_ | |

## Labs

- [`labs/kubeadm-ha/`](labs/kubeadm-ha/) — Phase 1 kubeadm HA cluster on Vagrant. Every
  later phase runs on it.

## Guides

- [How pe-fleet ships changes](docs/guides/pe-fleet-gitops.md) — Phase 2 GitOps model:
  the two repos, the merge-request flow, the review gate and labels.

## Local setup

```bash
direnv allow            # .envrc: bootcamp-only KUBECONFIG at .kube/bootcamp.yaml
mise install            # .mise.toml: pinned kubectl, helm, flux, cilium, sops, age, cmctl, bao...
brew install --cask virtualbox vagrant
cd labs/kubeadm-ha && vagrant up # then follow labs/kubeadm-ha/README.md
kubectl config current-context   # must print kubernetes-admin@kubernetes
```

Inside this repo `kubectl`, `k9s`, `helm` and `flux` only see the bootcamp kubeconfig, so
work clusters are unreachable. Machine-local overrides go in `.envrc.local` (gitignored).

## Working rules

- **Own cluster.** Confirm `kubectl config current-context` prints the lab context before
  every apply. Never point this repo at a work cluster.
- **Notes after doing.** Each session gets a page in `docs/days/`, filled in after the lab from
  `templates/day-notes.md`. Add it to the session log and update the phase status above.
- **No secrets in git.** `pre-commit` runs gitleaks; install with `pre-commit install`.
  OpenBao and Keycloak dev credentials stay in local env files, which are gitignored.
- **GitOps state lives outside this repo.** Phase 2 uses two GitLab projects: `hello` (app
  code and CI) and `pe-fleet` (the GitOps repo Flux reconciles, with `clusters/` and `apps/`).
  This repo keeps only notes and labs, never cluster state.
