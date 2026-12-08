# Security policy

This repository holds benchmark workflows and scripts; it ships no product. It runs third-party
tools (Go, Node, Playwright, vtc, NSXBet/test-orchestrator) and third-party test suites on GitHub-hosted
runners with read-only tokens and no secrets.

To report a problem (for example a workflow that could leak a token or run untrusted code with write
access), open a private advisory: **Security → Report a vulnerability** on this repository. Please do
not open a public issue for it. We answer within a week.
