# gedcom-tools

This is an attempt at writing tools for dealing with Gedcom 7 files.

## gedcom parsing

It can parse file but only interprets very few fields:
- identifies families
- identifies individual
- get their name, date and place of birth and death
- link indiciduals and families
- identifies submitters

## gedcom2json

Convert gedcom to json.
```bash
zig build gedcom2json -- -l debug resources/samples/sample.ged
```

## File encoding

Gedcom files must be encoded in ut8. Use `recode` to convert to utf8:
```bash
recode iso8859-1..utf8 sample.ged
```
This will modify sample.ged in place.
