# Source layout

Source files are grouped by responsibility. The root `Makefile` discovers `.xm`, `.x`, and `.m` files recursively and adds every directory under `Sources/` to the header search path, so adding a new domain folder does not require updating the source list.

## Folders

- `Core/` — shared uYouEnhanced hooks and patches.
- `Downloads/` — download pipeline, format extraction, SABR, and download database code.
- `Features/` — independent product features and integrations.
- `MediaKit/` — media conversion and playback support.
- `Playback/` — video-player behavior and controls.
- `Settings/` — settings UI, controllers, keys, themes, and version spoofing.
- `Shared/` — cross-cutting utilities used by multiple areas.

Keep headers beside their implementation where practical. Name uYouEnhanced-owned source files and APIs for uYouEnhanced; isolate compatibility hooks for MiRO92's uYou in `Core/uYouCompatibilityPatches.*`. The packaged `uYouPlus.bundle` resource name is intentionally unchanged for now because existing resource lookups depend on it. Put new code in the folder that owns its behavior, and avoid changing runtime behavior as part of a file-only reorganization. When a change does affect behavior, keep it isolated and describe it separately in the pull request.
