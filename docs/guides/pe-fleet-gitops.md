# How pe-fleet ships changes

**Course:** Phase 2, lessons 0001–0010 · **Status:** reference guide, written before the labs

`hello` is what you build. `pe-fleet` is what you run. This guide covers the two-repo
GitOps model, the merge-request flow that moves a change into the cluster, and the labels
that keep it all traceable.

## 1 · Two repos, one boundary

CI in `hello` only publishes images. Flux runs inside the cluster and pulls from two
places: manifests from `pe-fleet` and images from the registry. Nothing outside the
cluster holds cluster credentials.

```mermaid
flowchart LR
  DEV([Developer]) -->|MR: code change| HELLO[hello repo<br/>code + .gitlab-ci.yml]
  PLAT([Platform engineer]) -->|MR: state change| FLEET[pe-fleet repo<br/>desired cluster state]
  HELLO -->|CI: lint, test, build,<br/>SBOM, push| REG[(registry.gitlab.com<br/>image:sha / image:vX.Y.Z)]
  subgraph CLUSTER[Phase 1 VM cluster]
    FLUX[Flux controllers]
    APPS[Workloads]
  end
  FLUX -->|pull manifests| FLEET
  FLUX -->|pull images| REG
  FLUX -->|reconcile| APPS
  FLUX -.->|alerts| HOOK[Webhook]
```

The registry is the only link between the two repos. Flux never reads `hello`, and CI
never talks to the cluster.

| | `hello` | `pe-fleet` |
|---|---|---|
| Holds | App source, Dockerfile, CI pipeline | Kubernetes manifests, HelmReleases, Flux config |
| Answers | What is the app? | What should the cluster run? |
| Changes | Often, by developers | Rarely, after platform review |
| Produces | An image in the registry | The live state of the cluster |
| Who has a token | CI job token (registry only) | Flux token (`read_api`, `write_repository`) |

## 2 · Why Flux pulls instead of CI pushing

| | Push-based CI | Pull-based GitOps (Flux) |
|---|---|---|
| Who touches the cluster | CI, with a kubeconfig | Flux, from inside the cluster |
| Credentials outside the cluster | Yes | None |
| Source of truth | CI logs | The Git repo |
| Manual drift | Unnoticed until it breaks | Detected and reverted |
| Rollback | Re-run an old job | `git revert` |

## 3 · From a code change to a running pod

GitLab calls a pull request a **merge request** (MR). Every change to either repo goes
through one. The full path for a new release of `hello`:

```mermaid
sequenceDiagram
  autonumber
  actor Dev as Developer
  participant H as hello (GitLab)
  participant CI as GitLab CI
  participant R as Registry
  actor PE as Platform engineer
  participant F as pe-fleet (GitLab)
  participant FX as Flux (in cluster)
  participant K as Kubernetes

  Dev->>H: Open MR (feature branch → main)
  H->>CI: MR pipeline: lint, test, build
  CI-->>H: Pipeline green
  Dev->>H: Review passes, merge to main
  Dev->>H: Push tag v1.2.0
  H->>CI: Tag pipeline: build once, SBOM, release
  CI->>R: Push hello:sha and hello:v1.2.0
  PE->>F: Open MR: image tag → v1.2.0
  Note over PE,F: Review gate: protected main,<br/>diff shows exactly what changes
  PE->>F: Merge to main
  FX->>F: Poll: new commit on main
  FX->>R: Pull hello:v1.2.0
  FX->>K: Apply manifests, wait for health
  FX-->>PE: Event / alert: reconciled
```

> **Lesson 0012 changes step 8.** With Flux image automation, Flux sees the new tag in the
> registry and commits the tag change to `pe-fleet` itself, so no one edits the tag by
> hand. CI still never writes to `pe-fleet`.

## 4 · The review gate

```mermaid
flowchart LR
  B[feature branch] --> MR{Merge request}
  MR --> P[Pipeline must pass]
  MR --> RV[Reviewer reads the diff]
  P --> M[Merge to protected main]
  RV --> M
  X[Direct git push to main] -. rejected .-> M
```

- **Protected branch:** nobody pushes to `main` directly. Settings → Repository →
  Protected branches.
- **Pipelines must succeed:** the MR can't merge on a red pipeline. Settings → Merge
  requests → Merge checks.
- **Review:** on the gitlab.com free tier, approvals can't be made mandatory, so the review
  step is a team habit. Paid tiers add required approval rules. *(To verify in lesson 0001.)*
- **Protected tags:** only maintainers can create `v*` tags, so releases are deliberate.

A good MR description:

```markdown
## Summary
Bump hello to v1.2.0 in prod. Adds the /healthz endpoint.

## Risk
hello only. Flux applies on merge; 3 replicas roll one at a time.

## Rollback
Revert this MR; Flux rolls back to v1.1.0 on the next reconcile.
```

## 5 · Inside pe-fleet

Layout by lesson 0010:

```text
pe-fleet/
├── clusters/pe-lab/            # Flux's entry point (--path)
│   ├── flux-system/            # Flux's own manifests, committed by bootstrap
│   ├── hello.yaml              # Kustomization → apps/hello/overlays/prod
│   └── podinfo.yaml            # Kustomization → apps/podinfo
└── apps/
    ├── hello/
    │   ├── base/               # Deployment, Service: shared by every env
    │   └── overlays/prod/      # only the differences (replicas: 3)
    └── podinfo/                # HelmRepository + HelmRelease + values
```

How the Flux objects link:

```mermaid
flowchart TD
  GR[GitRepository: flux-system<br/>source = pe-fleet main] --> ROOT[Kustomization: flux-system<br/>path ./clusters/pe-lab]
  ROOT --> KH[Kustomization: hello<br/>path ./apps/hello/overlays/prod]
  ROOT --> KP[Kustomization: podinfo<br/>path ./apps/podinfo]
  KH --> OV[overlays/prod patch: replicas 3]
  OV --> BASE[base: Deployment + Service]
  KP --> HR[HelmRelease: podinfo]
  KH -. dependsOn .-> KP
```

Check this tree on the live cluster with `flux tree kustomization flux-system`.

## 6 · Labels in three places

Labels make the system searchable: which MRs touch prod, which pods belong to which app,
and which Flux object created a resource.

### GitLab MR labels

Sort and filter merge requests. Create them under Manage → Labels.

| Group | Labels |
|---|---|
| Type | `type:feature`, `type:fix`, `type:chore` |
| Environment | `env:prod`, `env:dev` |
| Risk | `risk:high`, `risk:low` |
| Area | `area:flux`, `area:ci` |

Scoped labels (`type::fix`, only one per scope) need a paid tier, so use a plain
`type:fix` naming habit on free. *(To verify in lesson 0001.)*

### Kubernetes labels you write

The recommended set, in `base/`, on every Deployment and Service:

```yaml
metadata:
  labels:
    app.kubernetes.io/name: hello
    app.kubernetes.io/instance: hello-prod
    app.kubernetes.io/version: "1.2.0"
    app.kubernetes.io/part-of: pe-platform
    app.kubernetes.io/managed-by: flux
```

### Labels Flux adds

Flux stamps every object it applies, so any resource traces back to its source in Git:

```yaml
kustomize.toolkit.fluxcd.io/name: hello
kustomize.toolkit.fluxcd.io/namespace: flux-system
# from the Helm controller:
helm.toolkit.fluxcd.io/name: podinfo
helm.toolkit.fluxcd.io/namespace: flux-system
```

### Query with labels

```bash
# everything the hello Kustomization owns
kubectl get all -A -l kustomize.toolkit.fluxcd.io/name=hello

# pods for one app
kubectl get pods -A -l app.kubernetes.io/name=hello

# Deployments NOT managed by Flux (drift suspects)
kubectl get deploy -A -l '!kustomize.toolkit.fluxcd.io/name'
```

## 7 · Rollback and drift

```mermaid
flowchart LR
  BAD[v1.2.0 is broken] --> REV[MR: git revert the bump]
  REV --> MERGE[Merge to pe-fleet main]
  MERGE --> FX[Flux reconciles]
  FX --> OLD[v1.1.0 running again]
  HAND[Someone runs kubectl edit] --> DRIFT[Cluster ≠ Git]
  DRIFT --> FX2[Next reconcile]
  FX2 --> FIX[Flux puts Git's version back]
```

> **Hotfix rule:** even in an incident, change the cluster through a `pe-fleet` MR. A
> `kubectl edit` is undone at the next reconcile, and it leaves no record. To pause Flux
> on purpose, use `flux suspend kustomization hello`, then `flux resume`.

## 8 · Cheat sheet

```bash
flux check                                         # controllers healthy?
flux get kustomizations -A                         # what's reconciled, what's failing
flux get helmreleases -A
flux reconcile kustomization hello --with-source   # don't wait for the next poll
flux tree kustomization flux-system                # the whole platform as a tree
flux events --for Kustomization/hello              # why did it fail?
kustomize build apps/hello/overlays/prod           # preview an overlay before the MR
```

## 9 · What comes after lesson 0010

| Lesson | Adds to `pe-fleet` |
|---|---|
| 0011 | Encrypted Secrets with SOPS and age: [Day 14](../days/day-14-secrets-in-git.md) |
| 0012 | Flux commits image bumps itself, within a bounded version range, and sends alerts |
| 0013 | A webhook receiver, so a merge deploys in seconds and polling is only the safety net |
| 0014 | Higher concurrency, sharding, and an alert on sustained reconcile failure |

Two details to take from the Flux docs rather than lesson 0014: the shard label is
`sharding.fluxcd.io/key`, and the main controller must select `!sharding.fluxcd.io/key` so
unlabelled objects are still reconciled.
