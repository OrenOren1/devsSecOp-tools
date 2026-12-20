# Learning guide: what each gate proves, and how to break it

For each control: the risk, how it is enforced, an exercise that makes it fail on purpose,
and how to talk about it in an interview. Do the exercises on a branch and watch the PR go red.

## 1. Supply chain of the pipeline itself
**Risk:** a compromised action or scanner runs with your repo token (real case: tj-actions/changed-files, March 2025, where moved tags leaked CI secrets).
**Controls:** third-party actions pinned to full commit SHAs; scanner images pinned by digest; Trivy downloaded with a hard-coded SHA-256; `permissions: {}` at the top and granted per job; `persist-credentials: false`; zizmor lints all of it; Dependabot bumps pins with a 7-day cooldown.
**Exercise:** change one `uses:` to `@v7` and push. The workflow-lint job fails with `unpinned-uses`.
**Interview:** "Why pin to a SHA if Dependabot updates it anyway?" A tag can be moved by whoever controls the repo; a SHA cannot. The cooldown gives the community time to spot a malicious release.

## 2. Secrets (gitleaks)
**Risk:** a credential in git history is leaked forever, even after deletion.
**Control:** full-history scan on every PR, findings redacted in logs.
**Exercise:** commit a file with a fake key like `AKIA` + 16 capitals. Watch it fail. Then note that deleting it in a new commit does **not** make the job pass: you must rotate the key and rewrite history. That is the incident-response story (assignment task 10).
**Allowlisting:** a repo `gitleaks.toml` with a reason per entry, reviewed like code.

## 3. SAST (Semgrep)
**Risk:** insecure code patterns. Public packs catch generic ones; `actions/sast/rules/node-secrets.yml` catches ours: secret values in logs, error details in responses, `ClientSecretCredential`.
**Exercise:** in `app.js` add `console.log(value)` after the Key Vault read. Then write your own rule for something the packs miss.
**Interview:** false positives are handled with `// nosemgrep: rule-id` plus a reason in the PR, so the exception is reviewed and visible in history.

## 4. Dependencies (SCA)
**Controls:** `npm ci` installs only what the lockfile pins; `--ignore-scripts` and `.npmrc` block install-time malware; `npm audit --audit-level=high`; `npm audit signatures` checks registry signatures and provenance; Dependabot groups Azure SDK updates.
**Exercise:** `npm install lodash@4.17.15` in `app/` and push. The audit fails on a known prototype-pollution CVE.
**Interview:** lockfile + exact versions = reproducible builds; SBOM = proof of what shipped.

## 5. IaC (Checkov) and the baseline
**Risk:** insecure cloud config reaches Azure.
**Control:** Checkov on Terraform, Dockerfile, workflows and the rendered Helm chart.
**Baseline vs. skip:** `.checkov.baseline` in the service repo lists the 7 existing Terraform findings (Key Vault network access, purge protection, VM public IP...). They pass for now; **any new finding fails**. Burning the baseline down is the infra phase. An inline `checkov:skip` (see the Dockerfile HEALTHCHECK) is a permanent, justified exception.
**Exercise:** set `min_tls_version = "TLS1_0"` on any resource. New finding, pipeline fails.

## 6. Container image (Trivy) and SBOM
**Controls:** distroless runtime (no shell, no npm, no package manager), base images pinned by digest, non-root UID 65532, files owned by root. Trivy blocks HIGH/CRITICAL vulnerabilities, secrets and misconfigurations, then writes a CycloneDX SBOM.
**Measured:** `node:22-alpine` had 3 HIGH OS CVEs plus 35 in the bundled npm; the distroless image has 0 HIGH/CRITICAL.
**Exceptions:** a `.trivyignore.yaml` entry needs an ID, a `statement` (why) and `expired_at`, so the exception lapses on its own:
```yaml
vulnerabilities:
  - id: CVE-2026-00000
    statement: "Not reachable: we never call the affected API. Approved by <owner> in PR #12."
    expired_at: 2027-01-31
```
**Interview (assignment Q3, critical CVE with no fix on release day):** check reachability, compensating controls (network policy, WAF, feature flag), a time-boxed exception with a named approver, and a tracked follow-up. Never a silent `ignore-unfixed`.

## 7. Signing and attestation (release only)
**Control:** the release job builds, scans, pushes by digest, then `cosign sign` and `cosign attest` the SBOM with keyless signing: GitHub's OIDC token proves *which workflow in which repo* signed it. No signing key to store or leak.
**Trade-off:** keyless signatures are written to the public Rekor transparency log, which reveals the private repo's name. Alternatives: a KMS-held key in Azure Key Vault (`cosign sign --key azurekms://...`) or GitHub artifact attestations.
**Next (infra phase):** enforce "only signed images run" in AKS with Ratify or Kyverno + Azure Policy.
**Verify:**
```bash
cosign verify ghcr.io/orenoren1/seclab-app@sha256:<digest> \
  --certificate-identity-regexp 'https://github.com/OrenOren1/devsSecOp-tools/.github/workflows/node-service-release.yml@.*' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

## 8. Terraform guardrails
**Static (every PR touching `infra/`):** `terraform fmt -check`, `init -backend=false -lockfile=readonly` (CI may only use provider hashes already committed), `validate`, and TFLint with the Azure ruleset (catches invalid VM sizes, missing `prevent_destroy` on data stores, retired SKUs). Runs on environment roots **and** modules: a module change can break every environment that uses it.
**Plan (once Azure is ready):** OIDC instead of a client secret: the Azure identity trusts only `repo:OrenOren1/azure-seops-lab:pull_request`, so a token from a fork or another repo is useless. The plan is uploaded as evidence (who changed what, when, and the reviewed plan), and any delete or replace fails the job until a human adds `allow-destroy`.
**Exercise:** rename a resource in the module. The plan shows destroy + create; the job blocks. Then add a `moved {}` block and watch it become a no-op. That is the refactoring lesson.
**Interview:** "How do you stop someone deleting production with a PR?" Plan on PR, destroy detection, required review, apply only from main with an environment approval, and `prevent_destroy` on stateful resources.

## 9. PR guardrails (policy on the change, not the code)
Scanners check code; guardrails check **what the PR is doing**. Editing `.checkov.baseline`, an ignore file, or adding `nosemgrep` / `checkov:skip` / `tflint-ignore` fails until the `security-exception` label is set, and the summary lists every exception. Pipeline file changes raise a warning.
**Honest limit:** anyone with triage rights can add a label. The real control is CODEOWNERS on exception files + "require review from code owners" in the `main` ruleset; the label makes the decision visible and searchable for audits.
**Exercise:** add `# nosemgrep` to a line in the app. CI blocks it. Add the label: it passes, and the run summary is your audit evidence.

## 10. Why split platform and service repos
- **Separation of duties:** the service team cannot weaken a gate in their own PR; changing a gate is a PR to the platform repo with its own reviewers.
- **Consistency:** every service gets the same controls; auditors review one place.
- **Versioning:** services pin `@v1`; the platform's self-test proves a change still blocks bad code before `v1` moves.
- **Cost of the split:** two repos to release, and a cross-repo access setting for private repos.

## Compliance mapping (start of assignment task 9)
| Control | ISO 27001:2022 Annex A | SOC 2 | 21 CFR Part 11 angle | Evidence |
|---|---|---|---|---|
| Gates on every PR, branch protection | 8.25, 8.28, 8.32 | CC8.1 | change control | PR checks, run logs |
| SCA, image scan, Dependabot | 8.8 | CC7.1 | system integrity | `npm audit`, Trivy reports |
| Secret scan, OIDC, no stored keys | 8.24, 5.17 | CC6.1 | access control | gitleaks report, workflow permissions |
| SBOM + signature | 5.21, 8.30 | CC8.1 | record integrity | SBOM artifact, `cosign verify` |
| Terraform plan on PR, destroy label, plan artifact | 8.32, 8.9 | CC8.1 | change control, audit trail | plan artifact, PR labels |
| Exception label + CODEOWNERS | 5.4, 8.32 | CC8.1 | authorised changes | PR history filtered by label |
| Structured request log with request ID | 8.15 | CC7.2 | audit trail | app logs in Log Analytics |
