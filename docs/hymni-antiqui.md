# Hymni antiqui: the hymns before 1632

2.1, decided by the user on 26 December 2026. A switch in Settings, *Hymni antiqui*, off by
default, gives the Roman office its hymns as they were before Urban VIII had them rewritten
in classical metre (1632): *Cónditor alme síderum* for *Creátor alme síderum*, *Ad cenam Agni
próvidi* for *Ad régias Agni dapes*, *Urbs beáta Ierúsalem* for *Cæléstis Urbs Ierúsalem*.

## 1. Where it applies

- Under *Romanus*, 1962 and 1954, with either psalter: the day's office and the Little
  Office. The Office of the Dead has no hymns.
- Under *Dominicanus* the switch is greyed out: that office always has the older hymns
  (`rubrics-op1962.md`). Under *Ambrosianus* it is greyed out too.
- The widgets show no hymn, so they don't follow it.

## 2. How Divinum Officium does it

DO has the option as *Use antique hymns* (`$oldhymns`; on its command line, `oldhymns=1`):

- `tryoldhymn` (`specials.pl:520-530`) reads `[HymnusM ...]` in place of `[Hymnus ...]`
  wherever a file has one;
- `hymni.pl:154` takes the older doxology, the one whose name ends in `T`, where the 1954
  rubrics change a hymn's last stanza.

Rendering every hour of every day of 2026 with and without it, 1962 and 1954, changed the
hymns and nothing else on the page.

In the Kit: `ConditionalContext.hymniAntiqui`, read through `readsOldHymns`, which is also
true for the Dominican rite. With the switch off nothing changes.

## 3. Where the app goes further than DO

DO's option misses some places although its own files have the older text. The app fills
them; with `SectionResolver.correctsDOErrors` off it gives DO's page, which is how the audit
checks them.

| Where | DO with the option on | The app |
|---|---|---|
| Matins in Epiphany's week, both editions; Vespers of 12 January, 1962 | *Crudélis Heródes* | *Hostis Heródes ímpie* |
| Lauds of the Epiphany and its week, 1962 (*O sola magnárum úrbium*) | the revised doxology, *Iesu, tibi sit glória* | the older one, *Glória tibi, Dómine*, as DO has it in 1954 |
| Lauds of 5 January, 1954 (*A solis ortus cárdine*) | the revised doxology | the older hymn whole |
| The Little Office, Prime to None and Compline | *Meménto, rerum Cónditor* | *Meménto salútis Auctor* |
| Confessors, *Hac die lætus méruit suprémos laudis honóres* | the English of the other form of the stanza | its own English, as with the option off |

Left as DO has them until a printed book says otherwise: the hymns of 17 September (the
Stigmata of St Francis, 1954), 24 March (St Gabriel) and 24 October (St Raphael). On 22 July
DO gives St Mary Magdalene other hymns, not older forms of the revised ones (*Lauda mater
Ecclésia* at Vespers); the app follows it.

**Not yet checked against a printed book.** The texts are DO's.

## 4. The English

DO has English made for the older text for nine hymns. For the others the app shows the
revised hymn's English and, where the Latin's wording differs, a small grey line under it:
*Translation of the revised hymn; the older Latin differs.* (`OldHymnEnglish`).

- A hymn whose stanzas are the same in both forms has no line.
- *Primo diérum ómnium* has one stanza more than the revised *Primo die*: each stanza is
  paired with the one it became, and the extra one (*Quo carnis actu*) has no English.
- A different hymn, as on 22 July at Vespers, is Latin only.

## 5. Tests

- `HymniAntiquiAuditOracleTests`: the hymn of every hour, Latin and English, 1962 and 1954,
  every day 2025-2040, and the Little Office's in 2026, against DO's. The fixtures
  (`data/oracle-fixtures/hymni-antiqui/`, made by `scripts/hymni-antiqui-fixtures.py`) keep
  the hymn alone; the ordinary audits cover the rest of the page. The gaps in section 3 are
  accepted only on their own dates.
- `HymniAntiquiTests`: section 3 and 4 in words, only the hymn changing, and the Dominican
  office unaffected by the switch.
- `HymniAntiquiUITests`: the switch redraws the office, and is greyed out under
  *Dominicanus*; captures with and without English.
