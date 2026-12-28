# Changelog

## [0.4.4](https://github.com/bond-os/nexus-cleanup/compare/v0.4.3...v0.4.4) (2026-12-28)


### Bug Fixes

* **deps:** update ghcr.io/nushell/nushell docker tag to v0.118.0 ([2471c8e](https://github.com/bond-os/nexus-cleanup/commit/2471c8edf6e2e9758e764278465c63902a179e8e))
* treat a response without a status as a transport failure ([a649da6](https://github.com/bond-os/nexus-cleanup/commit/a649da6e0175d9f96e4361cbcae26e24e875f3fa))

## [0.4.3](https://github.com/bond-os/nexus-cleanup/compare/v0.4.2...v0.4.3) (2026-12-22)


### Bug Fixes

* **deps:** update ghcr.io/nushell/nushell:0.117.0-alpine docker digest to 7a16748 ([1b19a4c](https://github.com/bond-os/nexus-cleanup/commit/1b19a4c5d71b7f5da3b3e55271ca8bdde43fac04))

## [0.4.2](https://github.com/bond-os/nexus-cleanup/compare/v0.4.1...v0.4.2) (2026-12-16)


### Bug Fixes

* **deps:** update ghcr.io/nushell/nushell:0.117.0-alpine docker digest to 4a28472 ([3d60bc0](https://github.com/bond-os/nexus-cleanup/commit/3d60bc004b933b68480ddd7223636215ad324833))

## [0.4.1](https://github.com/bond-os/nexus-cleanup/compare/v0.4.0...v0.4.1) (2026-12-09)


### Bug Fixes

* **deps:** update ghcr.io/nushell/nushell:0.117.0-alpine docker digest to a53cac6 ([f08dc87](https://github.com/bond-os/nexus-cleanup/commit/f08dc87c1b5befd915feacfab1f7f836093926d4))

## [0.4.0](https://github.com/bond-os/nexus-cleanup/compare/v0.3.0...v0.4.0) (2026-11-25)


### ⚠ BREAKING CHANGES

* a repository whose URL is set and whose only configuration is the unedited example now passes doing nothing, where it used to fail naming replace-me. Existing repositories keep their file until they replace it.

### Features

* add --check to init and upgrade ([7ed2bfb](https://github.com/bond-os/nexus-cleanup/commit/7ed2bfb3e47c46a9ea3f355bda0196d1db5d87a2))
* add init --only to act on groups of files ([a0d0590](https://github.com/bond-os/nexus-cleanup/commit/a0d05906bad52ebff18405be662d64f0efea4498))
* add init --skip-existing to keep existing files ([dd7bcfb](https://github.com/bond-os/nexus-cleanup/commit/dd7bcfbb900d25005dedbd33d47c8c56af112004))
* ship the example configuration disabled ([418125a](https://github.com/bond-os/nexus-cleanup/commit/418125a8e18598ac3ea1fc30b3e83a248e589794))
* warn when init finds files pinning another version ([fa1861a](https://github.com/bond-os/nexus-cleanup/commit/fa1861a883710a1348ff2ae68b508b2cc8b29800))


### Bug Fixes

* **ci:** preserve repaired commit ancestry ([455221e](https://github.com/bond-os/nexus-cleanup/commit/455221e059f953ba6605cfb0e16d731814ce7e60))
* **ci:** validate full repair pull request ([be1abd0](https://github.com/bond-os/nexus-cleanup/commit/be1abd0cb4755e4eb65843d51b7cbef2a5d8e0dc))
* **deps:** update ghcr.io/nushell/nushell docker tag to v0.117.0 ([7b8891c](https://github.com/bond-os/nexus-cleanup/commit/7b8891c0d14b373c2ca159d59791d32edf4b5fb5))
* **deps:** update ghcr.io/nushell/nushell:0.116.1-alpine docker digest to 9e1440d ([a3a7bb6](https://github.com/bond-os/nexus-cleanup/commit/a3a7bb67ea34b8a27054ad7ec1b751a7a5394956))
* refuse scaffold writes through symlinks ([0e015ed](https://github.com/bond-os/nexus-cleanup/commit/0e015ed26eecc94e53f3e302c7ac650fc5aa0df3))
* refuse symlinked upgrade candidates ([d846ea8](https://github.com/bond-os/nexus-cleanup/commit/d846ea84841f4ff0fe15108d52286eb12f3e847d))

## [0.3.0](https://github.com/bond-os/nexus-cleanup/compare/v0.2.1...v0.3.0) (2026-11-03)


### Features

* add an upgrade subcommand that moves a configuration repository's pins ([00ed377](https://github.com/bond-os/nexus-cleanup/commit/00ed3773cd5461db85c610cf7c45ae098c46247e))
* let a configuration file pause itself with disabled: true ([a802f45](https://github.com/bond-os/nexus-cleanup/commit/a802f45668a9f0c681c1630ba9cdd0167cab6729))
* refuse an unparseable or placeholder Nexus URL before any request ([81ed40c](https://github.com/bond-os/nexus-cleanup/commit/81ed40c49f2acdec2de54f47f5e402c7c101c945))
* write varlock files on request with init --env varlock ([a537ecc](https://github.com/bond-os/nexus-cleanup/commit/a537eccc227b33b0cec6960573fe2a10feea3a63))


### Bug Fixes

* **deps:** update ghcr.io/nushell/nushell docker tag to v0.116.1 ([4dbc086](https://github.com/bond-os/nexus-cleanup/commit/4dbc086166dfeceba418b236f7c291458b9e9931))
* **deps:** update ghcr.io/nushell/nushell:0.116.1-alpine docker digest to 06a4f0c ([f26ba16](https://github.com/bond-os/nexus-cleanup/commit/f26ba162d9356fe3d82c4a59130dead90bde50fa))
* report a refused deletion without a JSON body as a failure ([f7ea7e1](https://github.com/bond-os/nexus-cleanup/commit/f7ea7e1a91ed2b3782d2fa97169ff74562586efc))
* say an unknown repository may be one the user cannot see ([5766183](https://github.com/bond-os/nexus-cleanup/commit/5766183f1665d4cd0a637fe565e9f25d67967346))

## [0.2.1](https://github.com/bond-os/nexus-cleanup/compare/v0.2.0...v0.2.1) (2026-10-26)


### Bug Fixes

* name each run-configs report after its format ([dc3fc95](https://github.com/bond-os/nexus-cleanup/commit/dc3fc95441398af8a80b76f7d7d436c87dd9939d))

## [0.2.0](https://github.com/bond-os/nexus-cleanup/compare/v0.1.0...v0.2.0) (2026-10-22)


### Features

* add the --allow-hosted switch and allow-hosted file key ([035c5d3](https://github.com/bond-os/nexus-cleanup/commit/035c5d31c37374d2e732033b59763096127150b0))
* add the init subcommand ([9acf5db](https://github.com/bond-os/nexus-cleanup/commit/9acf5db6bf31fa2374e42cd2933ac7b34374b070))
* admit named raw hosted repositories behind an opt-in ([be653ce](https://github.com/bond-os/nexus-cleanup/commit/be653ce83225ef7d95e38c7503be0c16b8dbffb0))
* publish a JSON Schema for configuration files ([85e672b](https://github.com/bond-os/nexus-cleanup/commit/85e672b2cef1900612dd2f2a85adfa73c1ec3a09))
* read run settings from a configuration file ([4dbfa27](https://github.com/bond-os/nexus-cleanup/commit/4dbfa27954b3b93301639745fac37f2c0459c708))
* render a configuration repository from templates ([a2f5812](https://github.com/bond-os/nexus-cleanup/commit/a2f58124e4bd559cf9b2132de2a690df81fb13d9))
* say when a raw hosted repository is run without a path pattern ([e534065](https://github.com/bond-os/nexus-cleanup/commit/e534065c55dd6e787c54e01164a06d598613e1a5))

## 0.1.0 (2026-10-06)


### Features

* add --version and record the tool version in the report summary ([2b1e54b](https://github.com/bond-os/nexus-cleanup/commit/2b1e54b10b5372f165dc5e027aa7d64861f9f9b9))
* add Nushell cleanup for Nexus 3 proxy repositories ([46b94dd](https://github.com/bond-os/nexus-cleanup/commit/46b94ddfa8cdf1f71be77efb8500a62f8993f0e5))
* install the tool under /opt in the image with a nexus-cleanup launcher ([ee1c421](https://github.com/bond-os/nexus-cleanup/commit/ee1c421b44c9960dc03ea19d4c3f3107f46ada4f))
* run the image as a numeric non-root user ([7f321d3](https://github.com/bond-os/nexus-cleanup/commit/7f321d3a77dd7a2a517073419789e6addfd8bbbe))
