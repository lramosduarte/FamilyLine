# Extension Spec — Locale Packs (`FamilyLine_Locale_<xxXX>`)

> **Extension ID Pattern:** `locale_<code_lower>` (e.g., `locale_ptbr`)  
> **Addon Folder Pattern:** `FamilyLine_Locale_<xxXX>/` (e.g., `FamilyLine_Locale_ptBR/`)  
> **Dependencies:** `FamilyLine` (`FamilyLineAPI.API_VERSION >= 1`)  
> **OptionalDeps:** None  
> **Category:** `locale`  
> **Default Enabled:** `true`  
> **Master Spec:** [specs/specs.md](../specs.md)  
> **Contract Reference:** [specs/modules/extension-platform.md](../modules/extension-platform.md)  
> **Status:** Active (`FamilyLine_Locale_ptBR` shipped in v0.2.0+)

---

## 1. Purpose & User Value

Ships non-English translations strictly as optional satellite addons while keeping `FamilyLine` Core 100% English (`enUS`). Users can install one or more language packs and switch languages live in-game (`/fl lang ptBR`, `/fl lang AUTO`, or UI Language dropdown) without `/reload`.

---

## 2. Owned Files & Packaging

```text
FamilyLine_Locale_<xxXX>/
  FamilyLine_Locale_<xxXX>.toc
  <xxXX>.lua
```

- **Reference Implementation:** `FamilyLine_Locale_ptBR/FamilyLine_Locale_ptBR.toc` + `ptBR.lua`.
- **`.toc` Requirements:**
  - `## Interface: 16001, 16002, 16003`
  - `## Dependencies: FamilyLine`
  - `## IconTexture: Interface\AddOns\FamilyLine\Media\Icon`
- **`.pkgmeta` Entry:**
  ```yaml
  move-folders:
    FamilyLine/FamilyLine_Locale_ptBR: FamilyLine_Locale_ptBR
  ```

---

## 3. Core Integration Contract (`FamilyLineAPI` Only)

### 3.1 Core Strings
```lua
if not FamilyLineAPI or not FamilyLineAPI.RegisterLocale then return end
FamilyLineAPI.RegisterLocale("ptBR", "Português (Brasil)", {
    -- Complete key parity with Locales/enUS.lua
})
```

### 3.2 Extension Strings (v0.4.0+)
When first-party extensions (`questsync`, `headhunter`, `diagrams`, etc.) register their own English string keys via `FamilyLineAPI.RegisterExtensionStrings(extId, "enUS", {...})`, locale packs can translate them either:
- In the same `RegisterLocale` table (flat global key space, matching `enUS` keys), **or**
- Via `FamilyLineAPI.RegisterExtensionStrings(extId, "ptBR", {...})` for per-extension scoped overrides.

Fallback chain enforced by Core (`Locales/Locale.lua`):
`activeLocale -> enUS -> key`.

---

## 4. Language Policy & Quality Invariants

1. **Zero Non-English Strings in Core:** Never place translated strings inside `Locales/enUS.lua` or any Core Lua file.
2. **Format Specifier Parity:** Every `string.format` placeholder (`%s`, `%d`, `%%`, etc.) in a locale pack MUST match the corresponding `enUS` key in count and type order so runtime formatting never throws a Lua error.
3. **100% Key Parity for Official Packs:** First-party locale packs (`FamilyLine_Locale_ptBR`) MUST cover every key defined in `Locales/enUS.lua` (enforced by CI in `Tests/run_tests.lua`).
4. **Live Refresh:** Switching locales fires `LOCALE_CHANGED`; Core UI and Extensions re-bind displayed text immediately.

---

## 5. Offline Test Coverage

- Every key in `Locales/enUS.lua` exists in `FamilyLine_Locale_ptBR/ptBR.lua` (and no stale orphan keys remain).
- Format-placeholder (`%s`, `%d`, `%f`) parity test across all keys.
- Live `SetLanguage("ptBR")` -> `SetLanguage("enUS")` -> `SetLanguage("AUTO")` fallback verification.
