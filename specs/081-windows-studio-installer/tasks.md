# Installer Implementation Tasks

## User Story 2: Safe upgrade

- [x] T001 Record Red and Green evidence for the real running-process gate and repeat check. Extend the shared setup service in `script/install_studio_windows.ps1` and its Windows tests.
- [x] T002 Preserve recovery, integrate current-user uninstall, and test the setup service with an extracted fixture in `script/`.

## User Story 1: Interactive setup

- [ ] T003 Build the WPF window and offline payload bootstrap under `Editor/Platforms/Windows/Installer/`. The native English ready and blocked states were verified. Native progress, completion, Russian and high-contrast checks remain open.
- [x] T004 Build the executable from the portable ZIP and integrate packaging in `script/` and `.github/workflows/studio-windows-release.yml`.

## Delivery

- [ ] T005 Studio CLI, Studio Guide, offline catalog, packaging tests and ready/blocked visual evidence are ready. An end-to-end graphical clean install and uninstall in an isolated Windows account remain open.
- [ ] T006 Run convergence and independent review, resolve findings, and capture the review evidence.
