# The votive commons and the Dedication: how Divinum Officium builds them, and what the rubrics ask

Version 2.1, milestone V-M1 (`2.1_votives_plan.md`). Read at the pinned commit
(`data/SOURCE.md`) and checked against DO's own renders. Paths are under
`data/divinum-officium/web/`. It continues `rubrics-1960-votives.md`, which covers the two
votives the app already has: the Little Office (`C12`) and the Office of the Dead (`C9`).

## 1. What these offices are for

There are no weekday votive offices to restore. Leo XIII granted a set in 1883, and Pius X
withdrew them in *Divino Afflatu* (1911, title VIII), before both of the app's editions.

What the app lacks is the feasts a church has of its own. It follows the Universal Calendar
only, so it never shows them. The 1960 rubrics (`Help/Rubrics/General Rubrics.html`) name:

- the anniversary of a consecrated church's **dedication**, and its **titular**, both I class
  (n. 45);
- the **principal patron** of a nation, region, diocese or town, I class, and the secondary
  patron, II class (nn. 42-44);
- an order's own titular, founder and patron (n. 46).

A saint with no office of their own is said from the **common**. Choosing one by hand covers
these feasts without a local calendar.

## 2. The offices

`officium.pl` takes `votive=<code>` for each.

| Code | Office (`[Officium]`) | Its own Dominican file |
|---|---|---|
| `C1` | Commune Apostolorum | yes |
| `C1a` | Commune Evangelistarum | yes |
| `C2` | Commune Unius Martyris Pontificis | yes |
| `C2a` | Commune Unius Martyris | yes |
| `C3` | Commune Plurimorum Martyrum Pontificum | yes |
| `C3a` | Commune Plurimorum Martyrum | yes |
| `C4` | Commune unius Confessoris Pontificis | yes |
| `C4a` | Commune Doctoris Pontificis | yes |
| `C4c` | Commune plurium Confessorum Pontificum | no: the Roman |
| `C5` | Commune Confessoris non pontificis | yes |
| `C5a` | Commune Doctoris non Pontificis | yes |
| `C5b` | Commune Abbatis | yes |
| `C5c` | Commune plurium Confessorum non Pontificum | no: the Roman |
| `C6` | Commune Unius Virginis et Martyris | yes |
| `C6a` | Commune Virginum tantum | yes |
| `C6b` | Commune Plurium Virginum Martyrum | yes |
| `C7` | Commune Unius non Virginis Martyris | yes |
| `C7a` | Commune non Virginum non Martyrum | yes |
| `C7b` | Commune plurimarum non Virginum Martyrum | no: the Roman |
| `C8` | Commune Dedicationis Ecclesiae | no: the Roman |
| `C11` | In Festis Beatae Mariae Virginis | yes |

Most of the files inherit from another (`C2a` is `@Commune/C2` with its own sections). The
resolver already follows this.

- **The name.** The collects print *N.* (two saints: *N. et N.*), and so do some lessons. The
  app prints it as it stands.
- **The Apostles and Evangelists have no collect.** `C1`'s `[Oratio]` is the rubric *Oratio
  propria.*, as each Apostle's feast has its own. DO prints the rubric and no prayer. Every
  Apostle and Evangelist is in the Universal Calendar, so the app already has their offices.
  They are left out of the app's list (decided 26 December 2026); the fixtures have them.
- **The Dedication's collect** opens with the rubric *In Anniversario Dedicationis Ecclesiæ*.
  `[Oratio in 2 loco]` holds the other form.
- **English.** The Roman commons have it, except parts of `C5c`. Several Dominican commons
  have more Latin only, and follow the app's rule for them (`CLAUDE.md`).

## 3. How DO builds the office

`horascommon.pl:1770-1862`, after occurrence and concurrence have run:

1. **Eastertide.** `C1`, `C2` and `C3`, with their `a` forms, take their Paschal file
   (`C2p`, `C3ap`) when the week is `Pasc…` (`:1793`).
2. **The winner** becomes `Commune/<code>.txt`, or `CommuneOP/` where the rite has the file.
   It is its own Commune, `ex`.
3. **The day it replaces is kept as the first commemoration** (`:1796-1807`). See section 4.
4. **The rank** (`:1816-1845`). The commons have no number in their rank, so it is always
   set to 6 under 1960 (*I. classis*) and to 4.91 under *Divino Afflatu* (*Duplex majus*),
   whatever the day. `C8` has its own, 6 (*Duplex I classis*). The title block shows the
   office's name and the rank, with no line under it.
5. **Psalms.** `[Rule]` has *Psalmi Dominica; Antiphonas horas*: Sunday's psalms, and the
   common's antiphons at the little hours.
6. **First or second Vespers** follows the day's concurrence, not the votive. `C2` ends with
   psalm 116 at first Vespers and 115 at second. On 28 June 2026, the eve of Saints Peter
   and Paul, DO gives first Vespers; on 8 July 2026, second.

**Matins has three lessons where it should have nine.** DO means to give nine. Its comment
at `:1831` reads "Make Votive Matutinum fully Sanctoral (Duplex majus, 3 Nocturns)", and the
code is:

```perl
$rule .= "\n" . $version =~ /Monastic/i ? '12' : '9' . ' lectiones';
```

Perl joins `"\n" . ($version =~ …)` first, which is always true, so the rule gains `12`
and never `9 lectiones`. The same line is at `:1840` for 1960.

- As it stands, DO gives three lessons to `C1`, `C2`, `C4a`, `C6a`, `C7b` and `C11` on 8
  July 2026, in all three rites. `C8` has nine, because its own `[Rule]` says so.
- With the brackets put in, `($version =~ /Monastic/i ? '12' : '9') . ' lectiones'`, all of
  them have nine, in all three rites.
- The rubrics agree: feasts of the I and II class have three nocturns with nine lessons
  (1960, n. 161 a).

The reference pages are rendered from a copy of DO with those two lines corrected
(`scripts/votives/generate-all.sh`). The submodule is untouched.

## 4. Where DO and the rubrics differ

DO doesn't treat the chosen office as the first class feast it is.

- **Commemorations.** It commemorates the day at Lauds and Vespers whatever its rank. In
  2026, `C2` has a commemoration at Lauds on 329 days under 1962 (at most three) and on 342
  under 1954 (at most four). On 8 July it is Saint Elizabeth, III class. **The app follows
  the rubrics** (decided 26 December 2026):
  - **1960 and the Dominican rite**, n. 111 a: on I class days "no commemoration is admitted
    except a privileged one", and one at most. Privileged (n. 108) are a Sunday, a I class
    day, the days in the octave of Christmas, the September Ember days (at Lauds), and the
    ferias of Advent, Lent and Passiontide. A feast of the Lord that takes a II class
    Sunday's place (n. 16) has its rights. The Dedication, a feast of the Lord, excludes a
    Sunday, and Our Lady's common excludes another office of hers (n. 112). Of two, the
    season's is kept (nn. 113-114).
  - **1954**, *Divino Afflatu*'s Titulus VII (`Help/Rubrics/N7.txt`), nn. 1 and 5, for a
    double of the I class: any Sunday, a privileged octave, the vigil of the Epiphany and the
    greater ferias; the doubles and semidoubles at Lauds only; at Vespers the office that
    follows, unless it is a simple or a day within a common octave. The office that follows
    is said first, then in n. 5's order. It takes the place of title IX, n. 4 of the older
    rubrics (`R09.txt`).
  - The Office of the Dead is never commemorated. On 24 December the vigil is commemorated,
    not the Advent feria.
- **The doxology and Prime's versicle, 1954** (Titulus VIII, n. 1, `N8.txt`). They are those
  of the first commemorated office that has one, else the season's. DO takes the day's own
  office, commemorated or not.
- **The Athanasian Creed.** It belongs to the Sunday's own office (`N8.txt`, n. 2). DO adds it
  to a votive on Trinity Sunday; the app doesn't.
- **The ninth lesson, 1954** (`R09.txt`, nn. 9-10; `R26.txt`, n. 3). It is the homily of a
  commemorated Sunday, feria or vigil, else the life of the worthiest saint commemorated,
  never a day within an octave. DO reads it from the day's office, commemorated or not.
- **Transferred Scripture.** When a book's beginning is moved to the day, DO reads it in the
  first nocturn over the common's own lessons. The app keeps the common's, as on a feast of
  the I class.
- **The name in the lessons.** DO prints the name of the *day's* saint in the common's
  sermon ("Triumphális beáti Mártyris Claræ dies"). The app prints *N.*
- **The third nocturn's blessing.** DO gives *Cuius festum cólimus* only to an office in
  `Sancti/`. The app gives it to the commons of the saints and of Our Lady too, since they are
  said as a feast. The Dedication keeps the general one.
- **The Triduum.** No votive is said then, and DO's pages keep the commons' alleluias. The
  comparison leaves those three days out.
- **The 1954 rank.** DO gives the commons *Duplex majus*. A patron's or titular feast is a
  double of the I class, as DO already has the Dedication.
- **The 1954 suffrage.** In 2026 DO says it at Lauds of `C2` on 75 days, because it looks
  for a saint's feast in `Sancti/` and the winner is in `Commune/` (`specials.pl:697-745`).
  A double has none.

DO's data also has errors in the Dominican commons:

- **Our Lady, Matins in Eastertide.** DO reads the psalms of the Cistercian Matins (84, 86,
  95) and doesn't change them into the Order's (95, 96, 97), as it does in the rest of the
  year. The app says the Order's all year, and the comparison leaves those pages out.
- **Holy women, first Vespers in Eastertide** (`C6`). The Paschal text DO looks for has no
  such line, so DO prints no antiphon but *allelúia*. The app keeps *Veniénte sponso*.
- **A martyr's Matins on Christmas Eve.** DO takes the invitatory meant for three lessons,
  *Regem Mártyrum*, on a page that has nine. The app keeps *Regem sempitérnum*.
- **Two full stops** after three first Vespers antiphons (`C6`, `C7`, `C7a`). The app prints one.

## 5. What it means for the engine

`Officium` has three cases, and `HourAssembler` takes the votive's path as the winner after
occurrence. The commons use the same path, with these differences:

- a votive that carries its code, with `CommuneOP/` where it exists and the Paschal file in
  Eastertide;
- **the season counts.** For `C9` and `C12` the engine makes the week neutral (`weekName =
  "Votiva"`), because `alleluia_required` leaves those two out (`horas.pl:731-735`). It
  doesn't leave out the commons, so Eastertide adds its alleluias;
- `votiveRank` for a common, by edition;
- the day as a commemoration, which the Little Office and the Office of the Dead never show;
- nine lessons; and section 4's points as the rubrics have them.

Section 4's choices are in `Calendar/VotiveCommemorations.swift` and beside the rules they
change in `HourAssembler` and `Matins`. `HourAssembler.votivesAsDO`, for the tests only,
turns them back to DO's.

## 6. How it's checked

`scripts/votives/generate-all.sh` renders, for each rite, every office on the dates in
`scripts/votives/dates.txt`, and `C2` on every day of 2026. The dates were chosen so that
every row DO prints for `C2` at Matins (as DO stands, 1962 only), Lauds and Vespers over
2026, commemorations apart, is met at least once. Sizes are in `data/SOURCE.md`.

`votiveCommonsAudit` and `votiveCommonsBeaAudit` compare every one of those pages with the
engine, all but the commemorations and the suffrage, with `votivesAsDO` on.
`VotiveCommemorationTests` checks section 4's rules against the rubrics on named days.
