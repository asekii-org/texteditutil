# Changelog

All notable changes to this project are documented in this file.

## [0.2.0] - 2026-12-27

### Added

- let layouts leave out lines, as for closed folds

## [0.1.0] - 2026-12-27

### Added

- syntax: add symbol index, goto definition, rename and diagnostics
- add texteditutil, the headless text editing backend

### Fixed

- depend on treesitter 0.12
- let insert mode up and down reach line ends

### Changed

- Add calamus text editing backend
- Rename textedit leftovers to calamus
- Use treesitter/ide for locals, indents and folds
- Fix what live testing in KDE found, in asekii and poltergeist
- Depend on asekii-org/treesitter 0.6
