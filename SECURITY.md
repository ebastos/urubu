# Security policy

## Reporting a vulnerability

Please report suspected vulnerabilities in Urubu, its installer, or its
release packages privately. Do not post sensitive details in public issues,
pull requests, or CI logs.

Use [GitHub's private vulnerability reporting form](https://github.com/ebastos/urubu/security/advisories/new).
If the form is unavailable, [open an issue](https://github.com/ebastos/urubu/issues/new)
asking for a private reporting channel. Include no vulnerability details in
that request.

In the private report, include:

- The affected Urubu release or commit, operating system, and architecture.
- Blood and Git versions, if relevant, or the installer URL and archive name
  for installation problems.
- The command and minimal steps to reproduce the problem, preferably using
  a small example with synthetic data.
- What you expected, what happened, and who could be affected.

Remove credentials and private code before sharing logs or reports. Urubu
reports can include source comments, identifiers, and local paths.

## Supported versions

Security fixes target the latest stable release. If you use an older version,
check the [latest release](https://github.com/ebastos/urubu/releases/latest)
for a fix. If you cannot safely retest, report the affected version anyway.

## Running Urubu safely

Urubu does not run the target application or its tests. It does invoke Blood
and, for history and diff commands, Git. Blood may update its project store.
When scanning untrusted repositories in CI, use an isolated runner without
deployment credentials or write access to the upstream repository.

The installer checks the downloaded archive against the release's
`SHA256SUMS.txt`. If verification fails, do not install the archive.
Report the release tag, archive name, and expected and actual checksums
privately.
