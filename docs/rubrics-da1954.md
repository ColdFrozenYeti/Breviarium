# The 1954 Roman office in Divinum Officium (2.0 Beta 1, M1)

Written on 12 December 2026 for 2.0 Beta 1 (`2.0_Beta_1_plan.md`), milestone M1: how
Divinum Officium (DO) builds the office for **`Divino Afflatu - 1954`**, and where the
1954 office reads DO differently from **`Rubrics 1960 - 1960`**, the office the app has
now (*Editio 1962*). Everything here was read at the pinned commit
`126a07f91ede04664108abb6fb20ace3f4de14b9` (`data/SOURCE.md`). Line numbers are at that
commit. This is a document only: no engine code changes in M1.

The lists are mechanical, so they can be rerun when the pin moves:
- `scripts/da1954/version-branches.pl` and `version-table.pl` find every `$version` test
  in DO's Perl and evaluate it against both version strings. They produce the table in
  the appendix.
- `scripts/da1954/text-conditionals.pl` does the same for the data files' own conditionals
  (`(sed rubrica 1960)` and the like).

## 1. In one example

Saturday 12 December 2026, Vespers (DO, both versions, the same command line):

| | *Editio 1962* | *Editio 1954* |
|---|---|---|
| Title | *Dominica III Adventus ~ I. classis* | *Dominica III Adventus ~ Semiduplex Dominica II. classis* |
| Under the title | — | *Commemoratio: De V die infra Octavam Concept. Immac. Beatæ Mariæ Virginis*; *Vespera de sequenti; commemoratio de præcedenti* |
| Commemorations | — | the day within the octave of the Immaculate Conception; St Lucy |

The 1954 office keeps an octave that 1955 abolished. Its title block uses the old rank
names. Its Vespers carry two commemorations and a concurrence line ("of the following, with
a commemoration of the preceding") that the 1962 office doesn't print.

## 2. The version and its tables

`Tabulae/data.txt` (columns: version, kalendar, transfer, stransfer, base, transferbase):

```
Tridentine - 1570,1570,1570,1570
Tridentine - 1888,1888,1888,1888,Tridentine - 1570
Tridentine - 1906,1906,1906,1906,Tridentine - 1888
Divino Afflatu - 1939,1939,DA,DA,Tridentine - 1906
Divino Afflatu - 1954,1954,1954,1954,Divino Afflatu - 1939,Divino Afflatu - 1939
Reduced - 1955,1955,1960,DA,Divino Afflatu - 1954
Rubrics 1960 - 1960,1960,1960,1960,Reduced - 1955
```

- **The calendar.** `Kalendaria/1954.txt` (18 lines) "only notes the differences to
  Divino Afflatu - 1939". DO looks a date up in the version's own file, then down the
  `base` chain (`Directorium.pm:204-230`, `get_from_directorium`).
  - 1954 reads `1954 → 1939 → 1906 → 1888 → 1570`.
  - 1960 reads `1960 → 1955 → 1954 → 1939 → …`.

  So the 1954 calendar is the 1960 chain **without its top two layers**. It is not "the
  root of the 1960 chain", as the first draft of the plan said. The data tool flattens
  `CalendarChainReader.chainOldestFirst` into one table for 1960; 1954 needs a second
  table, flattened from `1570…1954`.
- **Transfers.** `get_from_directorium` looks a transfer up under the version's own key,
  then under its **`transferbase`**.
  - 1954 has the key `1954` and the transferbase `Divino Afflatu - 1939`, whose key is `DA`.
    So a transfer line applies to 1954 if it is untagged, tagged `1954`, or (failing that)
    tagged `DA`. Tags are matched as words: `/\b1954\b/` (`Directorium.pm:172`).
  - 1960 has no transferbase, which is why `TransferResolver` and `TemporaRedirectResolver`
    read only the `1960` tag. Both need the version's key and the fallback.
  - In the tables there are 43 lines tagged `1954` and about 200 tagged `DA`, alone or with
    others.
- **Scripture transfers** (`Stransfer`) work the same way, with the keys `1954`, then `DA`.
- **Tempora redirects** (`Tabulae/Tempora/Generale.txt`) are matched with the unanchored
  `$ver =~ $_data{$version}{transfer}` (`Directorium.pm:120`), here `/1954/`, and fall back
  in the same way.

## 3. The Martyrology

`specprima.pl:145-149`, `martyrologium`: the folder is `Martyrologium`, with `1570`,
`1960` or `1955R` appended only for those versions. **1954 reads the plain `Martyrologium/`**
(368 files, against `Martyrologium1960/`'s 367). This settles the plan's first open
question: under *1954* the Martyrology is the 1954 one, as DO has it. The pack bundles only
`Martyrologium1960` today (`BreviariumDataCore.swift:16`).

## 4. The texts' own conditionals

The data files choose their text with conditionals evaluated by `vero()`
(`SetupString.pl:255-303`). The subject `rubrica` is the version string, and an unknown
predicate is a case-insensitive regex on it.

The Kit's `ConditionalEvaluator` is a faithful port, with no version built in. So these
conditionals work under 1954 with **no change**, once the context carries the 1954 string.

How many read differently. In `Latin`, `Latin-Bea`, `English` and `Ordinarium` (7,159
files), **about 400 conditionals in 381 files** have a different result under the two
versions. The commonest:

| Count | Condition | 1960 | 1954 |
|---:|---|---|---|
| 119 | `rubrica 1960` | true | false |
| 59 | `rubrica 196 aut rubrica 1955` | true | false |
| 50 | `rubrica tridentina aut rubrica divino` | false | true |
| 26 | `rubrica 1955 aut rubrica 196` | true | false |
| 23 | `rubrica divino` | false | true |
| 13 | `rubrica 196 aut rubrica 1930` | true | false |
| 11 | `rubrica 1955 aut rubrica 1960` | true | false |
| 4 | `rubrica 1954` | false | true |

(The rest, about 80 more, are the same tests with other versions added.)

One quirk carries over. `summorum pontificum` tests `/194[2-9]]|195[45]|196/`. The stray
`]` (`SetupString.pl:53`) means it matches 1954 through `195[45]`, as it does 1960 through
`196`, so it gives the same result for both.

## 5. DO's code: where 1954 takes the other branch

**155 tests on 147 lines** of DO's Perl give a different result for the two versions.
This excludes `monastic.pl`, whose functions run only for the Monastic versions
(`specmatins.pl:238`, `:1002`). They are all in the appendix. By area:

### 5.1 Occurrence (`horascommon.pl:20-841`, 25 tests)

What the 1954 branches do, compared with 1960:
- The office of **All Souls** takes Compline from All Saints, "from 1911 to 1959"
  (`:297-306` when All Souls is tomorrow, `:333` at All Saints' own Compline).
- On **Ash Wednesday** and in **Holy Week**, a saint is only commemorated (`:312`, `:356`,
  `Feria privilegiata`).
- **`No secunda Vespera`** is honoured (`:326`). (Simple feasts end after None for both
  versions, `:338`; it matters only under 1954, whose calendar has simples.)
- Every **vigil** loses its second Vespers, without 1960's exception for St Lawrence
  (`:328-330`).
- The thresholds for a saint against the season: **7, not 6** (`:365`).
  - The 1955/1960 rules that suppress a Sunday vigil or an abolished octave
    (`:373-377`, `nooctnat`) don't apply.
  - Nor does 1960's Sunday rule (`:379-382`).
- **Sundays**: a semidouble Sunday below 5.1 is ranked **4.9** (`:453-456`), so that a
  double of the II class can win.
- **Octaves.** The common octaves and the octave days (*infra octavam*, *post Octavam
  Asc.*, *Vigilia Pent.*) enter through the 1954 calendar and the `Tempora` files. The
  occurrence code treats them by rank (`:363-372`), not by version.

### 5.2 Concurrence (`horascommon.pl:842-1478`, 24 tests)

What the 1954 branches do, compared with 1960:
- **First Vespers for doubles** and the old concurrence table: a semidouble Sunday is
  ranked 4.9 at first Vespers (`:909-917`) and second Vespers (`:898-901`), so that it
  gives way to a double of the I or II class.
- **Octave Vespers** (`$octvespera`, `:918-935`): the commemoration of an octave on a
  Saturday from second Vespers, and of a resumed octave on a Sunday from first Vespers
  ("Divino only", `:930`). The Kit has none of this.
- The **title-block lines** *Vespera de Officio occurente* and *Vespera de Tempore
  occurente* (`:1050-1052`) are printed for 1954 only.
- **The commemorations at Vespers**:
  - the 1955/1960 limits on first-Vespers commemorations don't apply (`:1365`, `:1462`);
  - Sunday commemorations are kept (`:1214-1242`).
- **Ash Wednesday** at second Vespers keeps its rank of 2.99 (`:890`). The Kit already
  does this for the Dominican office (`rubrics-op1962.md`).

### 5.3 Precedence and the title block (`:1573-1912`, `rankname` `:1930-2035`; 23 tests)

- **`precedence`**:
  - under 1954 the vigil's prayer is commemorated at Lauds (`Oratio Vigilia`, `:1676`);
  - the 3 January Saturday rule applies (`:1686`);
  - none of 1960's *No Sunday commemoratio* or *Festum Domini* rules (`:1690-1706`) apply.
- **The Little Office and the Office of the Dead.** Under Divino Afflatu a votive office
  is made a **greater double with three nocturns** (`rank 4.91`, `9 lectiones`,
  `:1829-1834`), where 1960 makes it I. classis (`:1835`). `Officium.votiveRank` is
  1960's.
- **`climit1960`** (`:1891`) returns 1 at once for 1954: there is no limit on
  commemorations.
- **`rankname`** gives the title-block wording. It reads `Psalterium/Comment.txt`'s
  `[Festa]`, `[Dominicae]` and `[Feriae]` lists. Under 1960 it reads `[Festa] (rubrica
  196)` instead.
  - The 1954 names are *Simplex*, *Semiduplex*, *Duplex*, *Duplex majus*, *Duplex II.
    classis* and *Duplex I. classis*.
  - The Sundays read *Semiduplex Dominica I./II. classis*, *Semiduplex Dominica
    anticipata* and *Semiduplex Dominica minor*.
  - The ferias read *Feria*, *Feria major* and *Feria privilegiata*.
  - The octaves (`:2010-2019`) read *Semiduplex/Duplex majus II./III. ordinis* and
    *Semiduplex Vigilia I. classis*.
  - Ported in M8's snapshot pass (2026-12-14): `RankDisplayName1954` (`OfficeRank.swift`)
    gives the name, `DayHeadLine1954.swift` the line under the title (`$officename[2]`
    from `occurrence`, cleaned as `precedence` cleans it; at Vespers the concurrence's
    note, *Vespera de præcedenti; commemoratio de sequenti* and the rest). *Scriptura ut
    in …* shows at Matins only, as `webdia.pl` shows it. The Kalendarium's class column
    abbreviates the 1954 ranks (*I cl.*, *II cl.*, *dupl. maj.*, *dupl.*, *semid.*,
    *simpl.*, *fer. maj.*, *fer. priv.*). `edition1954TitleAudit` and `edition1954RankAudit`
    check the head of every DO page, 2025-2040.
  - Two DO quirks the port keeps: `occurrence`'s leap-year vigil rule tests the base
    date even for tomorrow, so from 23 February of a leap year the 24th has no vigil
    (23 February 2028); and the Saturday All Souls rule is in the evening branch only,
    so tomorrow's All Souls stays at Vespers of All Saints (1 November 2030).
- **`setChantTone`** (9 tests) is chant only. The app has no chant, so these are ignored.

### 5.4 The hours

- **Prime** (`psalmi.pl:297-318`, `specprima.pl`):
  - on Sundays with Lauds II, psalms 92 and 99 open Prime (`:297`);
  - the **Quicumque** is said on the Sundays after Epiphany and after Pentecost when the
    suffrage is said, and on Trinity Sunday (`:306-318`);
  - the short lesson and responsory follow the old seasonal forms (`specprima.pl:19`,
    `:66`, `:122-130`).
- **Preces** (`preces.pl:28-31`): before 1955 the *Preces feriales* are said on every
  weekday in Advent and Lent and on certain vigils, not only on Wednesdays, Fridays and
  Ember days. The *Preces dominicales* follow the commemoration's rank (`:36-45`).
- **The suffrage of the saints** (`specials.pl:699-767`, `checksuffragium`;
  `orationes.pl:614`, `getsuffragium` `:884`). Under 1955 and 1960 it is never said, so
  the Kit has no port of it at all. Under 1954 it is said at Lauds and Vespers of
  semidoubles, simples and ferias, outside Advent, Passiontide and the privileged seasons.
- **The minor hours' psalms** (`psalmi.pl:105-134`, `:220-238`, `:277`): the festal
  psalms at Prime and the minor hours on more days, without 1960's rank 6 limit.
- **Hymns** (`hymni.pl:47`): the seasonal doxology is added to hymns marked `*`. 1960
  does not add it.
- **Collects** (`orationes.pl`, 12 tests):
  - commemorations without 1960's limits (`:218`, `:309`, `:432`, `:543`, `:591`);
  - octave commemorations at Vespers (`:327`, Divino only);
  - the conclusion moved to the last collect when the suffrage follows (`:614-628`).
- **Matins** (`specmatins.pl`, 25 tests):
  - **three nocturns on more days**: these come from the data, not from a version test.
    Under 1954 the `[Rule]` of doubles and semidoubles reads `9 lectiones` through the
    files' conditionals (§4). The version test at `:1572` only gives such a weekday in
    Eastertide its *Alleluia* antiphon at each nocturn;
  - the old **lesson and responsory rules** (`:871`, `:986`, `:1026`, `:1055`), with no
    *Responsory … 1960* sections (`:1262-1296`);
  - the **Te Deum** on octave days (`:1420-1434`, including the octaves of Corpus Christi
    and, Divino only, of the Sacred Heart);
  - the paschal Matins antiphons (`:1567-1599`);
  - the invitatory exceptions for the Ascension, Pentecost and St Joseph (`:60`).
- **Other**:
  - the `*` column layout of `horas.pl:78`;
  - `duplexf` (`horas.pl:521`, `specmatins.pl:224`, `psalmi.pl:14`): whether a double
    doubles its antiphons. **All antiphons are doubled at doubles only, not on every day
    as in 1960.** This changes every hour's psalmody.

## 6. What the Kit lacks, not only what it chose

The Kit is a port of the branches 1960 takes (`Commemorations.swift:29`: "filtered to the
branches `Rubrics 1960 - 1960` takes"). The 1954 work is therefore not a switch at 147
places. Whole pieces of DO were never ported, because 1960 never reaches them:

1. the **suffrage** (`checksuffragium`, `getsuffragium`);
2. **octave Vespers** (`$octvespera`) and the octaves' commemorations;
3. the **old concurrence table** (semidouble Sundays at 4.9, first Vespers of doubles);
4. **half-doubled antiphons** at simples and semidoubles (`duplexf`);
5. the **1954 rank names** and the Kalendarium's abbreviations;
6. the **transferbase fallback** (`1954`, then `DA`);
7. a **second flattened calendar** and the plain **Martyrologium** in the pack;
8. the **votives' 1954 rank** (greater double, three nocturns).

Other code depends on ranks and rules that the 1960 calendar never produces: simples,
semidoubles below 2.2, octaves of the II and III order. The Kit may have dropped it as
unreachable, and no version test points at it. The oracle audits (M2) will find it.

## 7. For the fixtures (M2)

- `scripts/docker/oracle-worker.sh` passes `version=${ORACLE_VERSION:-Rubrics 1960}`.
  `generate-fixture-set.sh` takes the rite as its sixth argument. A `da1954` rite, with
  `do_version="Divino Afflatu - 1954"` and the prefix `da1954/`, gives the 1954 sets the
  same layout as `op/`.
- DO renders it from the host checkout, given Perl and `CGI.pm` (checked on 12 December
  2026).
- **Size.** Today the 1960 sets are about 375 MB, and the Dominican ones 347 MB. The 1954
  sets should be about **350–400 MB**, bringing `data/oracle-fixtures` to about 1.1 GB.
- **CI.** The Dominican audits run as nine jobs. The 1954 audits would add as many, so a
  round of Oracle audits takes more runners, but no job longer than now.

## 8. Settled by this reading

- **The Martyrology** under *1954* is the plain `Martyrologium` (open question 1 of the
  plan): yes.
- **The 1954 calendar** is a second flattened chain, `1570…1954`, not a reuse of 1960's.
- **No change to the conditional evaluator.** Its only version knowledge is the string.
- **Iube, domne / Iube, Dómine** (decided by the user, 14 December 2026, after trying the
  beta on the phone): the one place the 1954 office departs from DO. DO's `[Jube domne]`
  gives the rubric *Extra Chorum, quando ab uno tantum recitatur Officium dicitur: Iube,
  Dómine…* (`Rubricae.txt` `[Jube]`, with no English) and then *Iube, domne* whoever prays.
  The app leaves the rubric out and follows it: *Iube, domne* with the priest switch on,
  *Iube, Dómine* with it off (`HourAssembler.iubeAsSaid`: Matins, Prime, Compline). The
  oracle audits turn it off (`HourAssembler.saysIubeAsSaid`) to check the rest against
  DO. The 1962 office keeps *Iube, Dómine* always, as the 1960 rubrics and DO have it.

## Appendix: every differing `$version` test

Generated by `scripts/da1954/version-table.pl`. `monastic.pl` is left out. "true" means the
condition, as written, holds for that version.

| Place | Function | Test | 1960 | 1954 |
|---|---|---|---|---|
| `horas.pl:78` | `horas` | `$version !~/(1570\|1955\|196\|Altovadensis)/` | false | true |
| `horas.pl:521` | `canticum` | `$version =~/196/` | true | false |
| `horascommon.pl:297` | `occurrence` | `$version !~/196\|Trident/` | false | true |
| `horascommon.pl:307` | `occurrence` | `$version =~/196/` | true | false |
| `horascommon.pl:312` | `occurrence` | `$version !~/196/` | false | true |
| `horascommon.pl:326` | `occurrence` | `$version !~/196/` | false | true |
| `horascommon.pl:330` | `occurrence` | `$version !~/196/` | false | true |
| `horascommon.pl:333` | `occurrence` | `$version !~/1960\|Trident/` | false | true |
| `horascommon.pl:348` | `occurrence` | `$version !~/196/` | false | true |
| `horascommon.pl:356` | `occurrence` | `$version !~/196/` | false | true |
| `horascommon.pl:365` | `occurrence` | `$version =~/19(?:55\|6)/i` | true | false |
| `horascommon.pl:373` | `occurrence` | `$version =~/19(?:55\|6)/i` | true | false |
| `horascommon.pl:379` | `occurrence` | `$version =~/1960/` | true | false |
| `horascommon.pl:389` | `occurrence` | `$version =~/196/` | true | false |
| `horascommon.pl:428` | `occurrence` | `$version =~/196/` | true | false |
| `horascommon.pl:453` | `occurrence` | `$version =~/divino\|altovadensis/i` | false | true |
| `horascommon.pl:456` | `occurrence` | `$version =~/divino/i` | false | true |
| `horascommon.pl:457` | `occurrence` | `$version =~/196/` | true | false |
| `horascommon.pl:479` | `occurrence` | `$version =~/19(?:55\|6)\|Monastic.*Divino/i` | true | false |
| `horascommon.pl:489` | `occurrence` | `$version =~/196/` | true | false |
| `horascommon.pl:555` | `occurrence` | `$version !~/196/` | false | true |
| `horascommon.pl:560` | `occurrence` | `$version =~/196/i` | true | false |
| `horascommon.pl:619` | `occurrence` | `$version =~/196/` | true | false |
| `horascommon.pl:690` | `occurrence` | `$version =~/1960/` | true | false |
| `horascommon.pl:735` | `occurrence` | `$version =~/196/i` | true | false |
| `horascommon.pl:754` | `occurrence` | `$version =~/196/i` | true | false |
| `horascommon.pl:770` | `occurrence` | `$version =~/196/i` | true | false |
| `horascommon.pl:885` | `concurrence` | `$version !~/196[03]/i` | false | true |
| `horascommon.pl:890` | `concurrence` | `$version !~/1960\|1955/` | false | true |
| `horascommon.pl:898` | `concurrence` | `$version =~/divino\|cist/i` | false | true |
| `horascommon.pl:901` | `concurrence` | `$version =~/divino/i` | false | true |
| `horascommon.pl:912` | `concurrence` | `$version !~/1955\|196/` | false | true |
| `horascommon.pl:924` | `concurrence` | `$version =~/196/` | true | false |
| `horascommon.pl:930` | `concurrence` | `$version =~/divino/i` | false | true |
| `horascommon.pl:938` | `concurrence` | `$version =~/19(?:55\|6)\|altovadensis/i` | true | false |
| `horascommon.pl:974` | `concurrence` | `$version =~/196/` | true | false |
| `horascommon.pl:1001` | `concurrence` | `$version =~/19(?:55\|6)/i` | true | false |
| `horascommon.pl:1004` | `concurrence` | `$version =~/19(?:55\|6)/` | true | false |
| `horascommon.pl:1014` | `concurrence` | `$version !~/1955\|196/` | false | true |
| `horascommon.pl:1026` | `concurrence` | `$version !~/1955\|196/` | false | true |
| `horascommon.pl:1050` | `concurrence` | `$version =~/1955\|196/` | true | false |
| `horascommon.pl:1052` | `concurrence` | `$version =~/1955\|196/` | true | false |
| `horascommon.pl:1126` | `concurrence` | `$version =~/divino/i` | false | true |
| `horascommon.pl:1138` | `concurrence` | `$version =~/19(?:55\|6)/` | true | false |
| `horascommon.pl:1141` | `concurrence` | `$version =~/196/` | true | false |
| `horascommon.pl:1168` | `concurrence` | `$version =~/196/` | true | false |
| `horascommon.pl:1214` | `concurrence` | `$version !~/196/` | false | true |
| `horascommon.pl:1236` | `concurrence` | `$version !~/196/` | false | true |
| `horascommon.pl:1242` | `concurrence` | `$version =~/196/` | true | false |
| `horascommon.pl:1365` | `concurrence` | `$version =~/1955\|196/` | true | false |
| `horascommon.pl:1462` | `concurrence` | `$version =~/1955\|196/` | true | false |
| `horascommon.pl:1659` | `precedence` | `$version =~/19(?:55\|6)/` | true | false |
| `horascommon.pl:1676` | `precedence` | `$version !~/196/` | false | true |
| `horascommon.pl:1686` | `precedence` | `$version !~/1960/` | false | true |
| `horascommon.pl:1690` | `precedence` | `$version =~/1960/` | true | false |
| `horascommon.pl:1699` | `precedence` | `$version =~/1960/` | true | false |
| `horascommon.pl:1706` | `precedence` | `$version =~/196/` | true | false |
| `horascommon.pl:1829` | `precedence` | `$version =~/Trident\|Divino/i` | false | true |
| `horascommon.pl:1835` | `precedence` | `$version =~/196/` | true | false |
| `horascommon.pl:1874` | `precedence` | `$version !~/19(?:55\|60)/` | false | true |
| `horascommon.pl:1891` | `climit1960` | `$version !~/196/` | false | true |
| `horascommon.pl:1947` | `rankname` | `$version =~/19(?:55\|6)/` | true | false |
| `horascommon.pl:1948` | `rankname` | `$version !~/196/` | false | true |
| `horascommon.pl:1949` | `rankname` | `$version !~/196/` | false | true |
| `horascommon.pl:1965` | `rankname` | `$version !~/196/` | false | true |
| `horascommon.pl:1987` | `rankname` | `$version =~/196/` | true | false |
| `horascommon.pl:1989` | `rankname` | `$version =~/196/` | true | false |
| `horascommon.pl:1991` | `rankname` | `$version =~/196/` | true | false |
| `horascommon.pl:1993` | `rankname` | `$version =~/196/` | true | false |
| `horascommon.pl:1997` | `rankname` | `$version !~/196/` | false | true |
| `horascommon.pl:2010` | `rankname` | `$version =~/Divino/` | false | true |
| `horascommon.pl:2020` | `rankname` | `$version !~/196/` | false | true |
| `horascommon.pl:2023` | `rankname` | `$version !~/196/` | false | true |
| `horascommon.pl:2026` | `rankname` | `$version =~/196/` | true | false |
| `horascommon.pl:2072` | `setChantTone` | `$version !~/196/` | false | true |
| `horascommon.pl:2074` | `setChantTone` | `$version =~/19(?:55\|60)/` | true | false |
| `horascommon.pl:2082` | `setChantTone` | `$version !~/196/` | false | true |
| `horascommon.pl:2103` | `setChantTone` | `$version !~/19(?:55\|6)/` | false | true |
| `horascommon.pl:2106` | `setChantTone` | `$version =~/196/` | true | false |
| `horascommon.pl:2110` | `setChantTone` | `$version !~/196/` | false | true |
| `horascommon.pl:2112` | `setChantTone` | `$version !~/196/` | false | true |
| `horascommon.pl:2120` | `setChantTone` | `$version =~/Divino/` | false | true |
| `horascommon.pl:2132` | `setChantTone` | `$version !~/196/` | false | true |
| `horascommon.pl:2180` | `nooctnat` | `$version =~/19(?:55\|6)/` | true | false |
| `horascommon.pl:2188` | `spell_var` | `$version =~/196/` | true | false |
| `horascommon.pl:2325` | `gettempora` | `$version =~/monastic\|196/i` | true | false |
| `specials.pl:98` | `specials` | `$version !~/Cist\|1955\|196/i` | false | true |
| `specials.pl:108` | `specials` | `$version !~/1955\|196/` | false | true |
| `specials.pl:348` | `specials` | `$version !~/1960/` | false | true |
| `specials.pl:349` | `specials` | `$version =~/1960/` | true | false |
| `specials.pl:360` | `specials` | `$version !~/1960/` | false | true |
| `specials.pl:538` | `checkmtv` | `$version =~/1955\|196[03]/` | true | false |
| `specials.pl:550` | `getanthoras` | `$version =~/(1960\|Newcal)/` | true | false |
| `specials.pl:772` | `loadspecial` | `$version =~/196/` | true | false |
| `specmatins.pl:60` | `invitatorium` | `$version =~/trident\|divino/i` | false | true |
| `specmatins.pl:224` | `nocturn` | `$version =~/196/` | true | false |
| `specmatins.pl:271` | `psalmi_matutinum` | `$version =~/1960/` | true | false |
| `specmatins.pl:372` | `psalmi_matutinum` | `$version =~/196/` | true | false |
| `specmatins.pl:614` | `get_absolutio_et_benedictiones` | `$version !~/196[02]/` | false | true |
| `specmatins.pl:716` | `getC10readingname` | `$version !~/196/` | false | true |
| `specmatins.pl:744` | `lectio` | `$version !~/196\|Cist/` | false | true |
| `specmatins.pl:832` | `lectio` | `$version =~/196/` | true | false |
| `specmatins.pl:871` | `lectio` | `$version =~/1960/` | true | false |
| `specmatins.pl:986` | `lectio` | `$version =~/1960/i` | true | false |
| `specmatins.pl:1026` | `lectio` | `$version !~/1960\|Cist/i` | false | true |
| `specmatins.pl:1055` | `lectio` | `$version !~/196/` | false | true |
| `specmatins.pl:1254` | `lectio` | `$version =~/1960/` | true | false |
| `specmatins.pl:1262` | `lectio` | `$version =~/1955\|1960/` | true | false |
| `specmatins.pl:1265` | `lectio` | `$version =~/1960/` | true | false |
| `specmatins.pl:1279` | `lectio` | `$version =~/1960/` | true | false |
| `specmatins.pl:1296` | `lectio` | `$version =~/1960/` | true | false |
| `specmatins.pl:1420` | `tedeum_required` | `$version =~/19(?:55\|6[02])/` | true | false |
| `specmatins.pl:1433` | `tedeum_required` | `$version !~/19(?:55\|6)/` | false | true |
| `specmatins.pl:1434` | `tedeum_required` | `$version =~/Divino/` | false | true |
| `specmatins.pl:1458` | `gettype1960` | `$version =~/196/` | true | false |
| `specmatins.pl:1567` | `ant_matutinum_paschal` | `$version =~/196/` | true | false |
| `specmatins.pl:1572` | `ant_matutinum_paschal` | `$version !~/196/` | false | true |
| `specmatins.pl:1599` | `ant_matutinum_paschal` | `$version =~/196/` | true | false |
| `specmatins.pl:1801` | `contract_scripture` | `$version !~/196/` | false | true |
| `specials/hymni.pl:47` | `gethymn` | `$version !~/196[02]/` | false | true |
| `specials/orationes.pl:50` | `oratio` | `$version =~/1955\|196/` | true | false |
| `specials/orationes.pl:56` | `oratio` | `$version !~/196\|cist/i` | false | true |
| `specials/orationes.pl:218` | `oratio` | `$version !~/196/` | false | true |
| `specials/orationes.pl:270` | `oratio` | `$version =~/196/` | true | false |
| `specials/orationes.pl:309` | `oratio` | `$version =~/19(?:55\|6)/` | true | false |
| `specials/orationes.pl:327` | `oratio` | `$version =~/divino\|1906/i` | false | true |
| `specials/orationes.pl:393` | `oratio` | `$version =~/196/` | true | false |
| `specials/orationes.pl:432` | `oratio` | `$version =~/19(?:55\|6)/` | true | false |
| `specials/orationes.pl:506` | `oratio` | `$version =~/196/` | true | false |
| `specials/orationes.pl:543` | `oratio` | `$version =~/19(?:55\|6)/` | true | false |
| `specials/orationes.pl:591` | `oratio` | `$version =~/1960/` | true | false |
| `specials/orationes.pl:614` | `oratio` | `$version =~/1955\|196/` | true | false |
| `specials/orationes.pl:628` | `delconclusio` | `$version !~/196/` | false | true |
| `specials/orationes.pl:662` | `getcommemoratio` | `$version =~/1960/` | true | false |
| `specials/orationes.pl:833` | `vigilia_commemoratio` | `$version =~/1955\|1960/` | true | false |
| `specials/preces.pl:28` | `preces` | `$version !~/1955\|1960\|Newcal/` | false | true |
| `specials/preces.pl:30` | `preces` | `$version !~/1955\|1960\|Newcal/` | false | true |
| `specials/psalmi.pl:14` | `psalmi` | `$version =~/196/` | true | false |
| `specials/psalmi.pl:105` | `psalmi_minor` | `$version =~/19(?:55\|60\|62)/` | true | false |
| `specials/psalmi.pl:122` | `psalmi_minor` | `$version =~/196/` | true | false |
| `specials/psalmi.pl:134` | `psalmi_minor` | `$version !~/1960/` | false | true |
| `specials/psalmi.pl:220` | `psalmi_minor` | `$version =~/1955\|1960/` | true | false |
| `specials/psalmi.pl:234` | `psalmi_minor` | `$version =~/1955\|196/` | true | false |
| `specials/psalmi.pl:238` | `psalmi_minor` | `$version =~/1955\|1960/` | true | false |
| `specials/psalmi.pl:277` | `psalmi_minor` | `$version =~/1960/` | true | false |
| `specials/psalmi.pl:297` | `psalmi_minor` | `$version !~/196/` | false | true |
| `specials/psalmi.pl:306` | `psalmi_minor` | `$version !~/1955\|196/` | false | true |
| `specials/psalmi.pl:308` | `psalmi_minor` | `$version !~/Divino/i` | true | false |
| `specials/psalmi.pl:415` | `psalmi_major` | `$version !~/divino/i` | true | false |
| `specials/specprima.pl:19` | `lectio_brevis_prima` | `$version !~/1955\|196\|cist/i` | false | true |
| `specials/specprima.pl:66` | `capitulum_prima` | `$version !~/196[03]/` | false | true |
| `specials/specprima.pl:122` | `get_prima_responsory` | `$version !~/196/` | false | true |
| `specials/specprima.pl:126` | `get_prima_responsory` | `$version =~/196/` | true | false |
| `specials/specprima.pl:130` | `get_prima_responsory` | `$version =~/196/` | true | false |
| `specials/specprima.pl:147` | `martyrologium` | `$version =~/1960\|Newcal/` | true | false |
