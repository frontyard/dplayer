# Translations

Same pipeline as the other Dux apps: strings are wrapped in
`I18n.tr(term, context)` in QML, extracted to a POEditor-compatible
`en.json`, and translated exports go into `poexports/` as `<locale>.json`
files.

## Adding strings

```qml
text: I18n.tr("Open file", "controls bar tooltip")
```

- The second argument tells translators where and how the term is used. A
  term is translated once, whatever its contexts, so reuse an existing term
  where it reads right (search `en.json`).
- Placeholders use `%1`/`%2` with `.arg()`; never build a sentence from
  pieces. Counts get a "1 …" term and a "%1 …" term.
- Don't wrap icon names, ids/keys, or log messages. IPC and CLI replies stay
  plain English.
- Strings under `DCommon/` belong to dux-qml-common.

## Extracting

```sh
make i18n-extract    # or: python3 quickshell/translations/extract_translations.py
```

Regenerates `en.json` (the POEditor source) and `template.json` (an empty
template). Run it after adding or changing strings; never edit them by hand.
Translated exports in `poexports/` are POEditor-managed too.

## Translated exports

`poexports/<locale>.json` files are nested `context -> term -> translation`
objects. `Common/I18n.qml` tries the full locale tag first, then the language
code, and falls back to the built-in English strings. DCommon ships its own
exports; app terms win on collision.
