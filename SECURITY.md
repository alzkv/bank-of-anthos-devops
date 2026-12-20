# Security

This repository is a sanitized public portfolio copy of a team project.

- private keys and local certificates are not committed;
- runner, registry and notification credentials are represented by variables;
- Kubernetes Secrets should be created outside Git and injected during deployment;
- values in examples are placeholders and must not be used in production.

If a real credential is ever committed, revoke and replace it immediately, even if the commit is later deleted.
