# Security Policy

## Supported Versions

Security fixes are released for the latest major version. We recommend always
pinning to the newest major release tag (currently `v7`), which continuously
receives the most recent `v7.x.x` releases.

| Version | Supported          |
| ------- | ------------------ |
| v7.x    | :white_check_mark: |
| < v7    | :x:                |

## Reporting a Vulnerability

**Please do not report security vulnerabilities through public GitHub issues,
discussions, or pull requests.**

Instead, use one of the following private channels:

- **Preferred:** Open a private report through GitHub's
  [Security Advisories](https://github.com/stefanzweifel/git-auto-commit-action/security/advisories/new)
  ("Report a vulnerability" button on the repository's **Security** tab).
- **Alternatively:** Email **stefan@stefanzweifel.dev**.

Please include as much of the following as you can, to help us triage quickly:

- A description of the vulnerability and its potential impact.
- The version or commit SHA affected.
- Step-by-step instructions to reproduce the issue.
- A proof-of-concept workflow or minimal reproduction, if available.
- Any suggested mitigation or fix.

## What to Expect

- **Acknowledgement:** We aim to acknowledge your report within **5 business days**.
- **Assessment:** We will investigate and share our assessment, including whether
  we consider it a vulnerability and its severity.
- **Fix & disclosure:** For confirmed vulnerabilities we will work on a fix,
  release a patched version, and publish a
  [GitHub Security Advisory](https://github.com/stefanzweifel/git-auto-commit-action/security/advisories)
  crediting you (unless you prefer to remain anonymous).
- **Coordinated disclosure:** Please give us a reasonable amount of time to
  release a fix before any public disclosure. We are a small, volunteer-run
  project, so timelines may vary — we appreciate your patience.

## Scope

This policy covers the `git-auto-commit-action` code in this repository
(`entrypoint.sh`, `index.js`, and `action.yml`).

Because this Action runs inside your GitHub Actions workflows, the most common
security risks come from **how it is used** rather than from the Action itself.
Please review these sections of the README before reporting:

- **`pull_request_target` usage.** Running this Action on a `pull_request_target`
  trigger can expose your repository secrets to malicious pull requests. See
  [Workflow should run in base repository](../README.md#workflow-should-run-in-base-repository)
  and [GitHub's guidance on `pull_request_target`](https://docs.github.com/en/actions/reference/security/securely-using-pull_request_target).
- **Script injection via hooks.** Interpolating attacker-controlled values (PR
  title/body, branch names, fork commit messages, etc.) directly into
  [hook](../README.md#hooks) snippets can allow arbitrary command execution on
  your runner. Pass such values through an `env:` block and reference them as
  shell variables instead. See the [Security note in the Hooks section](../README.md#security) and
  [GitHub's script-injection guidance](https://docs.github.com/en/actions/security-guides/security-hardening-for-github-actions#understanding-the-risk-of-script-injections).

## Best Practices for Users

To use this Action safely:

- **Pin the Action** to a full-length commit SHA for builds that can't change,
  or to the major version tag (`@v7`) to receive fixes automatically. Both tags
  and branches can be moved; only a commit SHA can't.
- **Grant the minimum permissions** the workflow needs — typically only
  `contents: write`.
- **Avoid `pull_request_target`** unless you fully understand the risks, and
  never combine it with untrusted input in hooks.
- **Keep the Action updated** — [Dependabot](https://docs.github.com/en/code-security/dependabot)
  can automate this for your workflows.

Thank you for helping keep `git-auto-commit-action` and its users safe.
