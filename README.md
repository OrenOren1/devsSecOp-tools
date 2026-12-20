# devsSecOp-tools

Shared, versioned security gates for my services. Service repos say **what** to scan;
this repo owns **how**. One fix here reaches every service at its next `v1` bump.

| Gate | Action | Tool | Blocks on |
|------|--------|------|-----------|
| Secrets | `actions/secret-scan` | gitleaks (image pinned by digest) | any secret in git history |
| SAST | `actions/sast` | Semgrep packs + `actions/sast/rules/` | any finding |
| Build, test, SCA | `actions/sca-node` | `npm ci --ignore-scripts`, `node --test`, `npm audit`, `npm audit signatures` | failing test, HIGH+ CVE, bad signature |
| IaC | `actions/iac-scan` | Checkov (Terraform, Dockerfile, workflows, rendered Helm) | new finding not in the repo baseline |
| Workflow lint | `actions/workflow-lint` | zizmor | unpinned action, injection, broad permissions |
| Image | `actions/image-scan` | Trivy binary (checksum verified) + CycloneDX SBOM | HIGH/CRITICAL vuln, secret or misconfig |
| Terraform static | `actions/terraform-checks` | `terraform fmt`, `init -lockfile=readonly`, `validate`, TFLint + Azure ruleset | bad format, invalid config, lint warnings |
| Terraform plan | `actions/terraform-plan` | plan via OIDC (no client secret), plan kept as evidence | a delete or replace without the `allow-destroy` label |
| PR guardrails | `actions/pr-guardrails` | policy on the diff itself | a new security exception without the `security-exception` label; flags CI changes |
| Release | `actions/sign` | cosign keyless (GitHub OIDC) | runs only after the image gate passes |

Reusable workflows:
- `.github/workflows/node-service-ci.yml`: all gates, read-only permissions. Call it on every PR.
- `.github/workflows/node-service-release.yml`: build, scan, push to GHCR, sign and attest the SBOM. Manual only.
- `.github/workflows/terraform-ci.yml`: static Terraform checks for every root and module; no cloud access.
- `.github/workflows/terraform-plan.yml`: plan against Azure with OIDC; enable once an Azure identity trusts the repo.
- `.github/workflows/pr-guardrails.yml`: PR policy; call it with `types: [opened, synchronize, reopened, labeled, unlabeled]`.
- `.github/workflows/self-test.yml`: proves each gate **blocks** the planted fixtures in `fixtures/vulnerable/`.

## Use it from a service repo
```yaml
jobs:
  devsecops:
    permissions: { contents: read }
    uses: OrenOren1/devsSecOp-tools/.github/workflows/node-service-ci.yml@v1
    with:
      app-dir: app
      image-name: my-service
```

## One-time setup
1. Repo Settings → Actions → General → Access: "Accessible from repositories owned by the user". Needed because this repo is private.
2. Tag a release: `git tag v1 && git push origin v1`. After a change, move `v1` only after self-test passes.
3. Settings → Rules → new tag ruleset for `v*`: restrict updates and deletions. That is what makes trusting `@v1` (instead of a SHA) acceptable; see `.github/zizmor.yml`.

Learning notes and exercises: [docs/learning-guide.md](docs/learning-guide.md).
