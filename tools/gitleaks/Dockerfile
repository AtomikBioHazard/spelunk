# A version manifest, not a build file: it pins the gitleaks image that scripts/run-gitleaks.sh runs.
# Dependabot (docker ecosystem) updates the tag and the digest together, after its cooldown.
# Keep this file outside .github: Dependabot's docker ecosystem does not update manifests under it
# (verified in a throwaway repository: the same image in an ordinary directory was updated).
FROM ghcr.io/gitleaks/gitleaks:v8.30.1@sha256:c00b6bd0aeb3071cbcb79009cb16a60dd9e0a7c60e2be9ab65d25e6bc8abbb7f
