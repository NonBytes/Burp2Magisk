# Security Policy

## Supported Versions

Only the latest minor release receives security fixes.

| Version | Supported |
| ------- | --------- |
| 1.2.x   | Yes       |
| < 1.2.0 | No        |

## Reporting a Vulnerability

Please **do not** report security vulnerabilities through public GitHub issues.

Instead, report them privately using [GitHub Security Advisories](https://github.com/NonBytes/Burp2Magisk/security/advisories/new) (Private Vulnerability Reporting). Include:

- A clear description of the issue and its potential impact
- Steps to reproduce or a minimal proof of concept
- Affected version(s) and macOS / Android environment details

You can expect an initial acknowledgement within a few days. Once a fix is prepared, we will coordinate disclosure and credit you if desired.

## Security Model & Scope

Burp2Magisk is designed with the following boundaries:

- **macOS trust store untouched**: The app never installs certificates into the macOS Keychain or system trust store.
- **Public CA certificates only**: Input files are validated to be single X.509 certificates with `Basic Constraints: CA:TRUE`. Files containing private keys or PEM bundles are rejected.
- **Opt-in ADB actions**: Detecting connected devices runs read-only `adb devices` only. Pushing a module (`magisk --install-module`) and rebooting an Android device only happen when explicitly triggered by the user.
- **Local Burp fetch**: Fetching `/cert` connects directly to the user-specified Burp Proxy address (bypassing macOS system proxy settings). Local `.burp` project name auto-detection inspects only the listening PID on localhost via `lsof` and requires no Accessibility or Screen Recording permissions.
- **Release verification**: Official release binaries are ad hoc signed (not Apple notarized) and published alongside `SHA256SUMS.txt` on GitHub Releases. Always verify checksums or build from source.
