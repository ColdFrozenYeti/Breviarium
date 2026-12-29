# Hymni antiqui: the hymns before 1632

2.1, decided by the user on 26 December 2026. A switch in Settings, *Hymni antiqui*, off by
default, gives the Roman office its hymns as they were before Urban VIII had them rewritten
in classical metre (1632): *Cónditor alme síderum* for *Creátor alme síderum*, *Ad cenam Agni
próvidi* for *Ad régias Agni dapes*, *Urbs beáta Ierúsalem* for *Cæléstis Urbs Ierúsalem*.

## 1. Where it applies

- Under *Romanus*, 1962 and 1954, with either psalter: the day's office, the Little Office
  and the votive offices. The Office of the Dead has no hymns.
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

### The words as printed in 1912

The user supplied *Hymni Officii Romani ad Laudes et Horas diei secundum antiquum usum*, the
appendix *Hymni antiqui* of the Vatican *Antiphonale* of 1912 (51 pages, from IMSLP; not
committed). It has the older hymns of Lauds, the little hours, Vespers and Compline, and
none for Matins. Every hymn it prints was compared with DO's on 26 December 2026. Most agree,
spelling and punctuation aside; the rest keep words or doxologies of the 1632 revision in DO,
and the app takes the book's (`OldHymnBook`; decided by the user on 26 December 2026):

| Hymn | DO | The book (page) |
|---|---|---|
| *Ætérne rerum Cónditor*, Sunday Lauds | *Et vota solvámus tibi* | *Et ora solvámus tibi* (2) |
| *Splendor patérnæ glóriæ*, Monday Lauds | *Confírmet actus strénuos* | *Infórmet* (3) |
| *Lux ecce surgit áurea*, Thursday Lauds | *Pallens facéssat cǽcitas* | *fatíscat* (3) |
| *Ætérna cæli glória*, Friday Lauds | *Qua maior exstat cáritas* | *Quo maior exstet* (4) |
| *Imménse cæli Cónditor*, Monday Vespers | *Ut vana cuncta próterat* | *térreat* (7) |
| *Cæli Deus sanctíssime*, Wednesday Vespers | *Qui lúcidas centrum poli* | *lúcidum* (8) |
| *Magnæ Deus poténtiæ*, Thursday Vespers | *Ut stirpe ab una pródita* | *Ut stirpe una* (8) |
| *Iam Christe sol iustítiæ*, Lent | *Mentis diéscant ténebræ* | *dehíscant* (16) |
| *Beáta nobis gáudia*, Pentecost | *Dimítte nostra crímina* | *Dimítte nunc peccámina* (22) |
| *O nimis felix*, St John the Baptist | *nemorúmque cultor* | *eremíque cultor* (25) |
| *Iste Conféssor* | *Ob sacrum cuius túmulum* | *Ad sacrum* (39) |
| *Iesu coróna célsior* | *Et luculénta prǽdia* | *lutulénta* (43) |

Doxologies:

- *Iesu, tibi sit glória* gives way to *Glória tibi, Dómine … Cum Patre, et Sancto Spíritu*
  wherever it ends *Qui natus es de Vírgine* (pages 23 and 48, for every feast of Our Lady),
  on the Epiphany and the Transfiguration (*Qui apparuísti hódie*, 15 and 30), and on the
  Seven Sorrows (30). Christ the King's, later than the book, stays.
- Pentecost: *Glória Patri Dómino, Natóque, qui a mórtuis* in 1962 as in 1954 (21-22).
- Our Lady of Lourdes and the Seven Founders: *Glória Patri, genitǽque Proli … Témpore sæcli*
  (24).
- *Deo Patri sit glória* ends *Et nunc et in perpétuum*, never *Nunc, et per omne sǽculum*.

Feasts:

- 17 September, 1954: the older *Iste Conféssor* and *Iesu coróna célsior*, with the
  Stigmata's own lines (30).
- 24 March, 1954: St Michael's older *Christe sanctórum decus* (48); the stanzas of St Michael
  and St Raphael have no English. St Raphael's own feast keeps its hymn (48).
- 22 July: Vespers keeps *Pater supérni lúminis* (28), written before 1632, with the common
  doxology; DO's option gives the earlier *Lauda mater Ecclésia*.

The older Matins hymns are DO's, unchecked against print, except where they share a hymn or a
doxology with these. The Dominican office keeps DO's text throughout.

## 4. The English

DO has English made for the older text for nine hymns. For the others the app shows the
revised hymn's English and, where the Latin's wording differs, a small grey line under it:
*Translation of the revised hymn; the older Latin differs.* (`OldHymnEnglish`).

- A hymn whose stanzas are the same in both forms has no line.
- *Primo diérum ómnium* has one stanza more than the revised *Primo die*: each stanza is
  paired with the one it became, and the extra one (*Quo carnis actu*) has no English.
- A stanza the revised hymn doesn't have is Latin only.

## 5. Tests

- `HymniAntiquiAuditOracleTests`: the hymn of every hour, Latin and English, 1962 and 1954,
  every day 2025-2040, the Little Office's in 2026, and the 19 votive Communes' on 62 dates
  of 2026, against DO's. The fixtures
  (`data/oracle-fixtures/hymni-antiqui/`, made by `scripts/hymni-antiqui-fixtures.py`) keep
  the hymn alone; the ordinary audits cover the rest of the page. The gaps in section 3 are
  accepted only on their own dates, and the 1912 readings only as the audit lists them.
- `HymniAntiquiTests`: section 3 and 4 in words, only the hymn changing, and the Dominican
  office unaffected by the switch.
- `HymniAntiquiUITests`: the switch redraws the office, and is greyed out under
  *Dominicanus*; captures with and without English.
