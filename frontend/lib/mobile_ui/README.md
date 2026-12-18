# Mobile UI

Phone pieces shared by every page.

| File | Purpose |
|---|---|
| `mobile_bottom_nav.dart` | Bottom navigation with a "More" sheet, shown when the window is narrower than 760 px |

Each page handles its own phone layout through `ScreenSize.of(context).isCompact`. Tests for this folder live in `test/mobile_ui/`.
