---
okf_version: "0.2"
---

# Files

- [profile.dhall](profile.dhall)

# Review

- [Boundary review of the public endpoint before first exposure: changes requested](1-boundary-review-of-the-public-endpoint-before-first-exposure.md) - A model reviewer attacked mondo-public and visitor discards against running processes at 5574157; eleven of fourteen abuse cases pass, a dropped submission is distinguishable, two README statements are missing, and the global bucket and the public role's write reach must be fixed or accepted.
- [Independent review of the public form scripts and content security policy](2-review-public-form-scripts-and-content-security-policy.md) - The public form renderer keeps authored data escaped, derives its inline script hashes from the emitted scripts, and preserves whole-form validation.
