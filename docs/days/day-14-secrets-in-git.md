# Day 14 · Secrets in Git, safely: SOPS and age

**Date:** 2026-11-29 · **Course:** Phase 2, lesson 0011 · **Status:** class attended, lesson not published yet, lab to do

**Lab:** none yet. Runs in the `pe-fleet` GitOps repo once Flux is bootstrapped (lesson 0007).

**Win:** ciphertext in Git, plaintext only in-cluster.

## What I built

<!-- Fill in after the lab. -->

## How it works

<!-- Architecture in my own words. A small Mermaid diagram beats a paragraph. -->

## Verify

```bash
# Commands that prove it works
```

## Break it

<!-- One failure I caused on purpose, what it looked like, how I fixed it. -->

## My thinking

<!-- Trade-offs, e.g. SOPS + age vs Sealed Secrets vs External Secrets with OpenBao (Phase 3). -->

## Gotchas

## References

- Flux — Manage Kubernetes secrets with SOPS: https://fluxcd.io/flux/guides/mozilla-sops/
- SOPS — `.sops.yaml` creation rules: https://github.com/getsops/sops
- age — key generation and the encryption model: https://github.com/FiloSottile/age
