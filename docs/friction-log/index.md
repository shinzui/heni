---
okf_version: "0.2"
---

# Files

- [profile.dhall](profile.dhall)

# Friction Entry

- [Registered directory source is absent](1-registered-directory-source-is-absent.md) - The Mori directory entry lacked source files, requiring an upstream source fetch before API inspection.
- [Fourmolu rejects nested explicit case braces](2-fourmolu-rejects-nested-explicit-case-braces.md) - Fourmolu refused a compiling nested case expression because its formatted output changed the AST.
- [Cross-package CLI test tools create a Cabal dependency cycle](3-cross-package-cli-test-tools-create-a-cabal-dependency-cycle.md) - Cabal rejected the core migration test when its CLI build tool depended back on the core package.
- [Restricted Cabal tool paths need an explicit TLS transport](4-restricted-cabal-tool-paths-need-an-explicit-tls-transport.md) - Cabal transport auto-selection hid the missing curl capability behind failing HTTP mirrors during isolated archive validation.
- [Haddock instance origins link to hidden module pages](5-haddock-instance-origins-link-to-hidden-module-pages.md) - Haddock generated broken local links for public instances defined in non-exposed modules, requiring selective implementation documentation.
- [Cabal 3.14 hides requested Haddock definition pages](6-cabal-3-14-hides-requested-haddock-definition-pages.md) - Cabal 3.14.1.1 omitted requested implementation documentation despite --show, blocking the archive link gate until a released newer Cabal was used.
- [Base-only fixture builds used the host Cabal state directory](7-base-only-fixture-builds-used-the-host-cabal-state-directory.md) - Native cold-build verification spent material time using the host Cabal state despite an offline base-only project and a repository-free configuration.
