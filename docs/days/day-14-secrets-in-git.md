# Day 14 · Secrets in Git, safely: SOPS and age

**Date:** 2026-11-29 · **Course:** Phase 2, lesson 0011 · **Status:** prep notes from the official Flux docs, checked against the course lesson; lab to do

**Lab:** none yet. Runs in the `pe-fleet` GitOps repo once Flux is bootstrapped (lesson 0007).

**Win:** ciphertext in Git, plaintext only in-cluster.

> **Prep notes.** Written from the official Flux SOPS guide before I ran the lab. "What I
> built", "Verify" and "Break it" are the plan, not results.
>
> **Where this differs from lesson 0011.** The lesson encrypts any file under a `secrets`
> path; I match `*.enc.yaml`, so the name shows a file is encrypted. The lesson also creates
> the key Secret as `sops-age-pe-lab` but points Flux at `sops-age`. The two must match, so I
> use `sops-age` in both places.

## Why

GitOps says everything the cluster runs lives in Git. Secrets are part of what the cluster
runs, but a plain Kubernetes `Secret` is only base64, which anyone can decode. Committing
one leaks it to everyone with repo access, forever, because Git history keeps it.

SOPS solves this by encrypting only the **values** in the file. The structure stays
readable, so a merge request still shows which key changed, but not what it changed to.
age is the encryption key: a small, modern alternative to PGP, and the one Flux recommends.

## How it works

### The two keys

```mermaid
flowchart LR
  KG[age-keygen] --> PUB[Public key<br/>age1…]
  KG --> PRIV[Private key<br/>age.agekey]
  PUB -->|safe to share| SOPSY[.sops.yaml in pe-fleet<br/>anyone can encrypt]
  PRIV -->|kubectl create secret| KS[Secret sops-age<br/>namespace flux-system]
  PRIV -->|offline backup| VAULT[Password manager]
  PRIV -.->|then delete| LAPTOP[Laptop copy]
```

- **Public key** encrypts. It goes in `.sops.yaml` in the repo, so anyone who opens a merge
  request can add or change a secret.
- **Private key** decrypts. It lives only in the cluster (as the `sops-age` Secret) and in an
  offline backup. Lose it and every encrypted file in Git is unreadable.

### From laptop to pod

```mermaid
sequenceDiagram
  autonumber
  actor PE as Platform engineer
  participant L as Laptop (sops)
  participant G as pe-fleet (GitLab)
  participant SC as source-controller
  participant KC as kustomize-controller
  participant K as Kubernetes API
  participant P as Pod

  PE->>L: Write db-auth.yaml (plain Secret)
  L->>L: sops --encrypt --in-place (public key from .sops.yaml)
  Note over L: data values now ENC[AES256_GCM,…]<br/>metadata stays readable
  PE->>G: Merge request with the encrypted file
  Note over G: Reviewer sees which keys changed,<br/>never the values
  G->>SC: Merge to main, source-controller pulls
  SC->>KC: New revision
  KC->>K: Read private key from Secret sops-age
  KC->>KC: Decrypt in memory
  KC->>K: Apply plain Secret
  K->>P: Mount as volume or env var
```

Plaintext exists in two places only: on my laptop for the moment before encryption, and
inside the cluster. Git, GitLab and the CI never see it.

### What the encrypted file looks like

SOPS encrypts only `data` and `stringData`, set by `encrypted_regex`. kustomize-controller
can't decrypt a file whose `metadata`, `kind` or `apiVersion` is encrypted.

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: db-auth
  namespace: hello
type: Opaque
stringData:
  username: ENC[AES256_GCM,data:…,iv:…,tag:…,type:str]
  password: ENC[AES256_GCM,data:…,iv:…,tag:…,type:str]
sops:
  age:
    - recipient: age1…            # the public key it was encrypted for
      enc: |
        -----BEGIN AGE ENCRYPTED FILE-----
        …
  encrypted_regex: ^(data|stringData)$
  mac: ENC[…]                      # detects tampering
```

### Where it sits in pe-fleet

```text
pe-fleet/
├── .sops.yaml                      # creation rule: which files, which fields, which age key
├── clusters/pe-lab/
│   ├── flux-system/
│   └── hello.yaml                  # Kustomization with spec.decryption
└── apps/hello/
    ├── base/
    └── overlays/prod/
        └── db-auth.enc.yaml        # the encrypted Secret
```

## What I built

<!-- Plan. Replace with what actually happened. -->

1. Generate the key pair:
   ```bash
   age-keygen -o age.agekey          # prints "Public key: age1…"
   ```
2. Put the private key in the cluster. The file name inside the Secret must end in
   `.agekey` for Flux to detect it as an age key:
   ```bash
   cat age.agekey | kubectl create secret generic sops-age \
     --namespace=flux-system --from-file=age.agekey=/dev/stdin
   ```
3. Back up `age.agekey` offline, then delete the laptop copy.
4. Add the creation rule at the root of `pe-fleet`:
   ```yaml
   # .sops.yaml
   creation_rules:
     - path_regex: .*\.enc\.yaml$
       encrypted_regex: ^(data|stringData)$
       age: age1…                    # my public key
   ```
5. Write the Secret, encrypt it, then commit it through a merge request:
   ```bash
   sops --encrypt --in-place apps/hello/overlays/prod/db-auth.enc.yaml
   ```
6. Tell Flux to decrypt, in `clusters/pe-lab/hello.yaml`:
   ```yaml
   spec:
     decryption:
       provider: sops
       secretRef:
         name: sops-age
   ```

## Verify

```bash
# Git holds only ciphertext
git show HEAD:apps/hello/overlays/prod/db-auth.enc.yaml | grep ENC

# Flux applied it
flux get kustomizations hello

# The cluster holds the plaintext
kubectl -n hello get secret db-auth -o jsonpath='{.data.username}' | base64 -d

# Edit a secret later: sops decrypts in an editor, re-encrypts on save.
# Needs the private key locally (SOPS_AGE_KEY_FILE=age.agekey from the backup).
# Without it, write a fresh plain Secret and encrypt it again.
SOPS_AGE_KEY_FILE=age.agekey sops apps/hello/overlays/prod/db-auth.enc.yaml
```

## Break it

<!-- Plan: delete the sops-age Secret, push a change, and watch the Kustomization
     fail to decrypt. Record the exact error and the fix. -->

## My thinking

| | SOPS + age (this lesson) | Sealed Secrets | External Secrets + OpenBao (Phase 3) |
|---|---|---|---|
| Secret value lives in | Git, encrypted | Git, encrypted | The secret store |
| Decryption key | age key in the cluster | Controller key in the cluster | Store credentials in the cluster |
| Who can create a secret | Anyone with the public key | Anyone with the controller's cert | Anyone with write access to the store |
| Rotation | Re-encrypt and commit | Re-seal and commit | Change it in the store |
| Extra moving parts | None beyond Flux | A controller | A store and an operator |

<!-- After the lab: which would I pick for pe-fleet, and why? -->

## Gotchas

From the Flux docs, to confirm in the lab:

- **Encrypt only `data` and `stringData`.** Encrypting `metadata`, `kind` or `apiVersion`
  breaks kustomize-controller.
- **The key file name must end in `.agekey`** inside the `sops-age` Secret, or Flux won't use it.
- **`encrypted_regex` and patches can clash.** If a Kustomize patch adds fields matching the
  regex to an encrypted resource, decryption fails. Keep secrets in their own files.
- **Losing the private key** makes every encrypted file in Git unreadable. Keep an offline backup.
- **Never commit `age.agekey`.** Add it to `.gitignore`; `gitleaks` should also catch it.

## References

- Flux — Manage Kubernetes secrets with SOPS: https://fluxcd.io/flux/guides/mozilla-sops/
- SOPS — `.sops.yaml` creation rules: https://github.com/getsops/sops
- age — key generation and the encryption model: https://github.com/FiloSottile/age
