# Z98 Manual — Presentation & Structure Specification

**Scope:** the screen and print stylesheets, the page skeleton, and the content apparatus for all six volumes.
**Stance:** the current strategy is correct — table frame, CSS1 typography, HTML 4.01 Transitional. This document does not replace it. It pins the widths, corrects the palette, and adds the structures a manual needs so that any page in any volume can be authored without inventing markup.

**Operator corrections (2026-12-14, supersede conflicting details below):** Keep the old binding HTML 4.0 Transitional / ISO-8859-1 / no-`<div>` / CSS1 restrictions plus the generator/includes exception. Target IE 4.01/NN4 compatibility with only safe IE5/Win98SE progressive enhancement; do not follow CSS standard labels blindly at the cost of era-browser compatibility. Forbid `page-break*`, `@page`, `overflow`, `max-width`, and `display` other than `none` (including `display:block`; use table cells/`<br>`); use `<center>`/table alignment instead of `<div align="center">`; keep fixed 760/170/590 layout and let 640x480 scroll the window. Report to the operator if any exception is truly needed.

---

## 0. What is already right

Keep these without change:

- **Table frame + CSS1 typography.** This is the MSDN Library / Borland pattern. It is the correct choice for IE4/IE5 on Win98.
- **A separate print stylesheet.** Most 1998 sites had none.
- **The content skeleton** — Prerequisites / The idea / Steps / Verify it worked / Where to go next. That is a genuinely good manual shape and it should become the template for every HOWTO page.
- **The five-field bug-report structure** and the verbatim-diagnostic rule. That is documentation craft, not presentation, and it is already correct.
- **The search fallback promise** (A–Z index when JavaScript is unavailable).

Everything below is additive or corrective.

---

## 1. The frame

### 1.1 Root cause of the per-page inconsistency

No width is declared anywhere. The sidebar cell sizes to its content, so `index.html` (a full nav list) gets a wide sidebar and `vol5-23-report-bug.html` (an empty sidebar cell) gets a narrow one. The body column therefore has a different width on every page, prose reflows differently, and the manual reads as a set of unrelated layouts.

### 1.2 The pinned skeleton

Every page uses this identical frame. Only the body cell's contents change.

```html
<!DOCTYPE HTML PUBLIC "-//W3C//DTD HTML 4.01 Transitional//EN">
<html>
<head>
<meta http-equiv="Content-Type" content="text/html; charset=utf-8">
<title>Z98 Manual: Report a Bug</title>
<link rel="stylesheet" href="z98.css" type="text/css" media="screen">
<link rel="stylesheet" href="z98-print.css" type="text/css" media="print">
<script src="doc.js" type="text/javascript"></script>
</head>
<body onload="preload()">

<div align="center">
<table width="760" border="0" cellpadding="0" cellspacing="0">

  <tr><td colspan="2" class="langbar"><!-- INC:lang --></td></tr>

  <tr>
    <td width="170" valign="top" class="sidebar">
      <img src="gfx/spacer.gif" width="170" height="1" alt=""><br>
      <!-- INC:nav -->
      <!-- INC:nav-v5 -->
    </td>
    <td width="590" valign="top" class="body">
      <img src="gfx/spacer.gif" width="590" height="1" alt=""><br>

      <!-- PAGE CONTENT ONLY -->

    </td>
  </tr>

  <tr><td colspan="2" class="navbtns"><!-- INC:foot --></td></tr>
</table>
</div>
</body>
</html>
```

| Element | Why it is required |
| :--- | :--- |
| `width="760"` | The universal 1998 page width. Fits 800×600 with scrollbar room; centres instead of stretching at 1024. |
| `width="170"` / `width="590"` | **This is the fix.** Both cells pinned, so the body column is identical on every page. |
| `gfx/spacer.gif` | NN4 ignores CSS width on a table cell. A 1px-tall GIF at the declared width forces the column. Ship it. |
| `valign="top"` | Otherwise a short page centres its sidebar vertically. |
| `cellpadding="0"` | Spacing comes from CSS padding, so it is identical everywhere. |
| `div align="center"` | HTML 4.01 Transitional centring. `margin: 0 auto` is CSS2 and unreliable in IE4/NN4. |

**Do not use `table-layout: fixed`.** It is CSS2 and absent in IE4/NN4. The width attributes plus the spacer do the job in every engine.

### 1.3 Shared chrome — build time, not runtime

The Dynamic Drive navbar scripts solved this with `document.write()`. That works, but it costs you the no-JavaScript reader, adds `document.layers`/`document.all` branching, and makes NN4 reflow the table after the write lands.

You are shipping a compiler. You have a build step. Use it.

```
inc/lang.html        language bar
inc/nav.html         Title page / Contents / Read me / Search + Volumes I–VI
inc/nav-v1.html      per-volume chapter list
inc/nav-v5.html      per-volume HOWTO list
inc/foot.html        Previous | Contents | Next
```

A builder walks `pages/*.html`, splices the includes into the skeleton, and emits the final HTML. Every emitted page carries byte-identical chrome, works with JavaScript off, and needs no runtime branching.

**The current-page highlight is the only per-page difference.** The builder sets `<li class="cur">` by matching the output filename. One rule, one place.

If the manual is served from a web server with SSI enabled, `<!--#include virtual="inc/nav.html" -->` works as-is. From CD, run the builder and ship the spliced HTML.

---

## 2. Palette

### 2.1 The corrected surfaces

| Role | Was | Now | VGA at 16 colours |
| :--- | :--- | :--- | :--- |
| Page | `#fffff0` | `#ffffff` | white |
| Code fill | `#f8f0d8` | `#f0f0f0` | white **(collapses)** |
| Code border | `#a09878` | `#404040` | dark gray |
| Chrome / sidebar | `#c8c0a0` | `#c0c0c0` | light gray |
| Rules | `#a09878` | `#404040` | dark gray |
| Headings | `#003366` | `#003366` *(keep)* | blue |
| Accent | — | `#008080` | cyan |
| Caution | — | `#806000` | brown |
| Stop | — | `#800000` | red |
| Link / visited | `#000080` / `#800080` | *(keep)* | blue / magenta |

The old palette failed its own stated 16-colour constraint: page and code fill both quantised to white, and sidebar and border both quantised to light gray. Two structures disappeared.

### 2.2 The governing rule

> **Never let fill alone carry meaning.** Every surface must also have a border, a rule, or a label that maps to a *different* VGA entry — or that does not depend on colour at all.

`#f0f0f0` still collapses to white at 16 colours. That is acceptable **because** the `#404040` border lands on dark gray and the label bar lands on light gray. The block keeps its shape when its surface does not.

---

## 3. Typography

### 3.1 Scale

| Level | Was | Now | Rationale |
| :--- | :--- | :--- | :--- |
| body | 12pt | 12pt | keep |
| `h1` | 26pt | **22pt** | 26pt wraps a long page title to two lines at 590px |
| `h2` | 20pt | **16pt** | still clearly a section break |
| `h3` | 15pt | **13pt** | |
| `h4` | 12pt | **12pt bold, `#003366`** | was identical to body, so level 4 carried no weight; colour now differentiates it |
| code | 10pt | **10pt** | keep |
| labels | — | **7.5pt sans uppercase** | |
| sidebar | 10pt | **8.5pt sans** | one authority — delete `.sidebar font` |

### 3.2 Rhythm

Every vertical margin is a multiple of **6pt**. The current set (0/4/6/8/10/12/16) has no shared unit, which is why pages feel loosely assembled.

```
h1  margin: 0 0 18pt
h2  margin: 30pt 0 12pt
h3  margin: 24pt 0 6pt
h4  margin: 18pt 0 6pt
p   margin: 0 0 12pt
```

### 3.3 Measure

The body cell is 590px; with 16pt side padding the text column is ~562px, which is ~72 characters at 12pt serif. **That is the measure, and it is fixed by the frame — not by CSS.** Do not add `max-width`; it is CSS2 and absent in IE4.

---

## 4. Code presentation

This is the core of the document. Today, prose and code differ only by font family and a background that collapses at 16 colours. Command, output, and source listing are visually identical. Inline `tt` shares the block surface.

### 4.1 Four distinct kinds

The manual contains four things that must not look alike:

| Kind | Example from the current pages |
| :--- | :--- |
| **Command** | `$ md5sum /tmp/manual_seed/zig1_5_clean` |
| **Output** | `21c957730d268f1e7883176fa5413b65  /tmp/...` |
| **Source listing** | `const E = error{Bad}; fn h() E!i32 { ... }` |
| **Inline** | `tt` — paths, identifiers, `error[3058]`, `rc=2` |

### 4.2 The label-bar pattern

Every block is a two-row table: a caption bar and a body. This is the era-correct MSDN/Borland pattern, and it is the single change that makes code unmistakable.

```html
<table class="code" width="100%" border="0" cellpadding="0" cellspacing="0">
  <tr><td class="code-hd" bgcolor="#c0c0c0">COMMAND</td></tr>
  <tr><td class="code-bd cmd" bgcolor="#f0f0f0"><pre>$ md5sum /tmp/manual_seed/zig1_5_clean</pre></td></tr>
</table>
```

Three independent signals, **none of which collapses**:

1. **The label bar** — structural text. Survives CSS off, 16 colours, and Lynx.
2. **The border** — `#404040` → dark gray, distinct from white and light gray.
3. **The left rule** on commands — `#008080` → cyan, distinct from everything else.

The `bgcolor` attributes are deliberate redundancy: they hold the surface when the stylesheet is unavailable.

### 4.3 Per-kind treatment

| Kind | Label | Body `bgcolor` | Left rule | Border |
| :--- | :--- | :--- | :--- | :--- |
| Command | `COMMAND` | `#f0f0f0` | 3pt `#008080` | 1px solid `#404040` |
| Output | `OUTPUT` | `#ffffff` | none | 1px solid `#404040` |
| Source | the file path | `#f0f0f0` | none | 1px solid `#404040` |
| Verify / assembled fields | `RESULT` | `#f0f0f0` | 3pt `#003366` | 1px solid `#404040` |

The label for a source listing is the **path**, not the word "CODE" — `repro/mi_matrix/error_union_capture_reject_xmod/main.zig`. That is more useful and it is already how the page reads.

### 4.4 The prompt convention

Keep the `$ ` in the text of every command line. It is the copy-paste boundary marker: the reader copies everything after `$ `. Output blocks never carry a prompt.

When a single session mixes both, split them into two blocks rather than interleaving. The current page does this correctly in most places; make it a rule.

### 4.5 Long lines — two different policies

**Commands may be continued.** A shell continuation is valid, copyable, and honest:

```
$ timeout 120 /tmp/manual_seed/zig1_5_clean \
    -o /tmp/manual_bug \
    repro/mi_matrix/error_union_capture_reject_xmod/main.zig
```

Author commands to fit ~70 characters per line at 10pt Courier in the 590px cell.

**Output must never be re-wrapped.** The verbatim-diagnostic rule is a content rule and it outranks the measure. A 145-character error line stays 145 characters. Give output blocks `overflow: auto` as progressive enhancement (IE5+); older engines scroll the window, which is acceptable.

> Reformatting a diagnostic to make it fit is a documentation defect, not a styling choice.

### 4.6 Inline code

Inline `tt` keeps monospace plus the tinted background. **Font family is the load-bearing signal** — it is non-colour and survives every degradation. Do not add a border to inline elements: NN4 breaks borders on inline boxes.

---

## 5. Manual apparatus

These are the structures that make it a manual rather than a set of pages.

### 5.1 Breadcrumb

First element in the body cell, above `h1`:

```html
<div class="crumb"><a href="index.html">Manual</a> &rsaquo;
  <a href="vol5-00-index.html">Volume V — HOWTO</a> &rsaquo; Report a Bug</div>
```

### 5.2 Seed identity banner

**This is project-specific and non-optional.** The compiler is identified by its fixed point, not a version label. A reader must never have to guess which build a page describes.

```html
<div class="seed">
  <b>THIS PAGE DOCUMENTS</b>
  zig1_5_clean &middot; md5 21c957730d268f1e7883176fa5413b65<br>
  seed release/seed/zig1-seed.tgz &middot; corpus repro/mi_matrix
</div>
```

The builder emits it from one data file, so a seed rotation updates every page at once. It appears in print too — provenance does not stop at the screen.

### 5.3 Heading anchors

Every `h2` and `h3` carries an `id`. Cross-references and the in-page nav depend on them.

```html
<h3 id="s1">1 &middot; Pin the compiler</h3>
```

### 5.4 In-page step navigation

A seven-step procedure needs a jump list before the steps. Put it after "The idea":

```html
<div class="steps">
  <b>SEVEN STEPS</b>
  <ol>
    <li><a href="#s1">Pin the compiler</a></li>
    ...
  </ol>
</div>
```

### 5.5 Current-page marker

The sidebar's `<li class="cur">` is set by the builder. Bold, no underline, body colour. Without it the reader cannot tell where they are in a 100-page manual.

### 5.6 Top-and-bottom navigation

The `navbtns` row exists at the bottom only. Long pages need the same row directly under the breadcrumb, or a compact text equivalent. Repeat the identical include; do not author a second variant.

---

## 6. Callouts

The current page writes "**stop**: report the minimal reproduction and do not patch `sf/src`" as inline bold. That is the most important sentence on the page and it has no visual weight.

Five classes, all sharing one box:

| Class | Left rule | Use |
| :--- | :--- | :--- |
| `.note` | `#008080` cyan | clarifying detail — "the `mkdir -p` is part of the command" |
| `.warn` | `#806000` brown | operational caution — "run every binary under `timeout 120`" |
| `.stop` | `#800000` red | prohibition — "do not patch `sf/src` around it" |
| `.divergence` | `#800080` magenta | **bounded divergence from Zig 0.15.2**, with the operator ruling |
| `.planned` | `#808080` gray | not yet implemented — "VI. Internals" |

```html
<div class="stop">
  <b>Stop</b>
  If the reduction exposes a real compiler defect, report the minimal reproduction
  and do not patch <tt>sf/src</tt> around it or document around it.
</div>
```

`.divergence` is the one a Z98 reference manual specifically needs: the language documents its differences from upstream with fixtures and rulings, and the manual must be able to present those as first-class objects rather than footnotes.

---

## 7. Reference-page structures

Volume IV is Reference. It needs structures the HOWTO pages do not.

### 7.1 Definition lists

```html
<dl class="ref">
  <dt><tt>@sizeOf(T) i32</tt></dt>
  <dd>Compile-time size in bytes under the frozen 32-bit layout model.</dd>
</dl>
```

`dt` is monospace on the code surface; `dd` is indented prose. This is the API-entry shape.

### 7.2 Data tables

Exit statuses, error codes, value tags, layout sizes — all tables.

```html
<table class="data" width="100%" border="0" cellpadding="4" cellspacing="0">
  <tr class="hd"><th align="left">Status</th><th align="left">Meaning</th></tr>
  <tr><td><tt>0</tt></td><td>Success</td></tr>
  <tr class="alt"><td><tt>1</tt></td><td>Usage error</td></tr>
  <tr><td><tt>2</tt></td><td>Compilation rejected</td></tr>
</table>
```

Header row on chrome, alternating rows on `#f0f0f0`, 1px rules. **Alternate rows by class, not by colour alone** — at 16 colours the alternation collapses, so the rules must carry the row separation.

### 7.3 Signature blocks

A function or builtin signature is a code block with the label `SIGNATURE`, using the same label-bar pattern. No new structure.

---

## 8. Figures

`.placeholder` exists but there is no caption convention. Establish one now, before Volume I needs screenshots.

```html
<div class="fig">
  <img src="gfx/fig-5-23-01.gif" width="480" height="300"
       alt="Terminal showing two error[3058] blocks and exit status 2">
  <div class="cap"><b>Figure 5.23.1</b> — The rejected capture, verbatim.</div>
</div>
```

Rules:

- **Every figure has a numbered caption**, `Figure <volume>.<page>.<n>`.
- **Every image has real alt text.** A terminal screenshot's alt is the transcript, or a summary plus a link to the text version.
- Decorative images — `gfx/bullet.gif` — take `alt=""`, correctly.
- Width and height attributes on every `img`, so the table does not reflow while loading.

---

## 9. Links and cross-references

### 9.1 The empty-link defect

Both pages currently emit navigation anchors whose entire content is an image with no alt:

```html
<a href="vol5-22-contribute.html"><img src="gfx/btn-prev.gif" border="0"></a>
```

With images off, these are invisible, zero-width links. Fix:

```html
<a href="vol5-22-contribute.html"><img src="gfx/btn-prev.gif" border="0"
   width="24" height="24" alt="Previous: Contribute" name="btn-prev" id="btn-prev"></a>
```

Both `name` and `id` are required: NN4 resolves `document.images[...]` by `name`, IE by `id`. `swap()` needs both to work across engines.

### 9.2 Cross-reference convention

One form, everywhere: **Volume N — Title**, linked.

> The code catalogue is <a href="vol4-21-diagnostics.html">Volume IV — Diagnostics</a>.

Not "Volume IV [— Diagnostics]", not a bare title. The current pages vary; the builder can normalise this.

### 9.3 External links

Mark them. A reader on a CD-ROM needs to know a link leaves the disc:

```html
<a href="http://..." class="ext">…</a> <span class="extmark">[off-disc]</span>
```

---

## 10. Print

The existing sheet is a good start. Add:

```css
@page { margin: 2cm; }
body { font-size: 11pt; }
h2 { page-break-after: avoid; }
h3, h4 { page-break-after: avoid; }
pre, .code, .note, .warn, .stop { page-break-inside: avoid; }
.fig { page-break-inside: avoid; }
a:link, a:visited { color: #000000; text-decoration: none; }
.crumb, .seed { display: block; }   /* provenance survives printing */
```

Keep hidden: sidebar, langbar, navbtns. **Keep visible: breadcrumb and seed banner.** A printed page without provenance is not citable.

`page-break-*` is CSS2 but honoured by IE4+; NN4 does not apply print stylesheets at all, so there is no regression.

---

## 11. Robustness matrix

The manual must survive every one of these. Test them explicitly.

| Condition | What must still work | Mechanism |
| :--- | :--- | :--- |
| **CSS off** | Frame, code surfaces, reading order | `width`/`bgcolor` attributes, semantic HTML |
| **JavaScript off** | All navigation, the TOC tree, search | Static includes; TOC visible by default; A–Z fallback page |
| **Images off** | All navigation, all figures | Real `alt` on every functional image |
| **16 colours** | Code blocks, sidebar, callouts | Borders and labels on distinct VGA entries |
| **NN4** | Frame and content | Spacer GIFs; no inline borders; no `max-width` |
| **640×480** | Readable, no horizontal scroll of the page | 760px table scrolls the window, not the layout — accept, or ship a 640 variant |

**On the TOC toggle:** `tocToggle()` must *collapse* an already-visible tree, never reveal a hidden one. If the tree starts hidden, the no-JS reader gets nothing.

---

## 12. Shipping

| Item | Rule |
| :--- | :--- |
| **Charset** | `<meta http-equiv="Content-Type" content="text/html; charset=utf-8">` on every page, and the files actually saved as UTF-8 without BOM. |
| **Spanish** | No font dependency. Windows-1252 covers it; UTF-8 also fine. |
| **Chinese** | A Western Win98SE install has **no CJK font**. Text renders as boxes until the IE language pack or SimSun/MS Gothic is present. Test on a clean install, and state the requirement on the CD sleeve. |
| **Filenames** | `vol5-23-report-bug.html` is 23 characters — fine on FAT32 LFN and on a **Joliet** CD, but truncated under ISO 9660 Level 1. Master with Joliet, or ship an 8.3 alias set. |
| **Code examples in translation** | Translate prose only. Commands, output, paths, and diagnostics stay byte-identical across all three languages. |

---

## 13. `doc.js` — verification items

Four things to check in the current file:

1. **Identifier strings.** Verify `getElementById("toc")`, `all["q"]`, `all["results"]` contain no trailing whitespace. A trailing space silently returns null and the feature dies without an error.
2. **`preload()` is called.** It needs `onload="preload()"` on `<body>`, or the first hover flickers.
3. **`swap()` needs both `name` and `id`** on every button image (§9.1).
4. **`doSearch()` concatenates unescaped strings** into `innerHTML`. Keep `z98SearchData` titles free of `<`, `>`, `&`, or escape them at build time.

Keep `swap()`, `preload()`, `tocToggle()`, `doSearch()`. Do not add floating layers, drag menus, or IE-only filters — NN4 cannot render them and a manual does not need them.

---

## 14. The complete screen stylesheet

```css
/* Z98 Manual — screen stylesheet. CSS1 only.
   Widths live in the HTML attributes. CSS paints; it never measures.
   Rule: never let fill alone carry meaning. */

body {
  font-family: serif;
  font-size: 12pt;
  line-height: 1.55;
  color: #000000;
  background-color: #ffffff;
}

/* ---- frame ---- */
.sidebar {
  background-color: #c0c0c0;
  border-right: 1px solid #404040;
  font-family: Verdana, Tahoma, sans-serif;
  font-size: 8.5pt;
  line-height: 1.4;
  padding: 10pt 9pt;
}
/* DELETED: .sidebar font { font-size: 10pt; }  — second authority for one size */

.body    { padding: 14pt 16pt 20pt; vertical-align: top; }
.langbar { background-color: #c0c0c0; border-bottom: 1px solid #404040;
           font-family: Verdana, sans-serif; font-size: 8pt; padding: 3pt 8pt; }
.navbtns { background-color: #c0c0c0; border-top: 1px solid #404040;
           font-family: Verdana, sans-serif; font-size: 8.5pt;
           color: #505050; padding: 6pt 8pt; }

/* ---- sidebar navigation ---- */
.sidebar h5 { font-family: Verdana, sans-serif; font-size: 8pt; font-weight: bold;
              text-transform: uppercase; color: #003366; margin: 0 0 4pt;
              border-bottom: 1px solid #404040; padding-bottom: 2pt; }
.sidebar ul { list-style: none; margin: 0 0 11pt; padding: 0; }
.sidebar li { margin-bottom: 3pt; line-height: 1.3; }
.sidebar .cur { font-weight: bold; }
.sidebar .cur a { color: #000000; text-decoration: none; }
.sidebar .dim { color: #505050; }

/* ---- headings: 6pt rhythm ---- */
h1 { font-size: 22pt; font-weight: bold; color: #003366; margin: 0 0 18pt; line-height: 1.15; }
h2 { font-size: 16pt; font-weight: bold; color: #003366; margin: 30pt 0 12pt;
     border-bottom: 1px solid #404040; padding-bottom: 2pt; }
h3 { font-size: 13pt; font-weight: bold; color: #003366; margin: 24pt 0 6pt; }
h4 { font-size: 12pt; font-weight: bold; color: #003366; margin: 18pt 0 6pt; }

p        { margin: 0 0 12pt; }
ul, ol   { margin: 0 0 12pt 16pt; }
li       { margin-bottom: 3pt; }

a:link    { color: #000080; text-decoration: underline; }
a:visited { color: #800080; text-decoration: underline; }

/* ---- apparatus ---- */
.crumb { font-family: Verdana, sans-serif; font-size: 8pt; color: #505050; margin-bottom: 12pt; }
.seed  { background-color: #f0f0f0; border: 1px solid #404040; padding: 5pt 8pt;
         margin: 0 0 18pt; font-family: monospace; font-size: 9pt; }
.seed b { font-family: Verdana, sans-serif; font-size: 8pt; color: #008080;
          display: block; margin-bottom: 2pt; }
.steps { background-color: #f0f0f0; border: 1px solid #404040; padding: 7pt 10pt; margin: 0 0 24pt; }
.steps b { font-family: Verdana, sans-serif; font-size: 8.5pt; color: #008080;
           display: block; margin-bottom: 4pt; }
.steps ol { margin: 0 0 0 16pt; font-size: 11pt; }

/* ---- code: the label-bar pattern ---- */
.code    { margin: 0 0 18pt; }
.code-hd { background-color: #c0c0c0; border: 1px solid #404040; border-bottom: none;
           font-family: Verdana, sans-serif; font-size: 7.5pt;
           text-transform: uppercase; color: #000000; padding: 3pt 8pt; }
.code-bd { background-color: #f0f0f0; border: 1px solid #404040; padding: 6pt 8pt; }
.code-bd.cmd { border-left: 3pt solid #008080; }
.code-bd.out { background-color: #ffffff; }
.code-bd.res { border-left: 3pt solid #003366; }

pre { font-family: monospace; font-size: 10pt; line-height: 1.4;
      margin: 0; background-color: transparent; border: none; padding: 0; }
tt  { font-family: monospace; font-size: 11pt; background-color: #f0f0f0; }

/* ---- callouts ---- */
.note, .warn, .stop, .divergence, .planned {
  border: 1px solid #404040; background-color: #f0f0f0;
  padding: 7pt 9pt; margin: 0 0 18pt;
}
.note      { border-left: 4pt solid #008080; }
.warn      { border-left: 4pt solid #806000; }
.stop      { border-left: 4pt solid #800000; }
.divergence{ border-left: 4pt solid #800080; }
.planned   { border-left: 4pt solid #808080; }
.note b, .warn b, .stop b, .divergence b, .planned b {
  font-family: Verdana, sans-serif; font-size: 8.5pt;
  text-transform: uppercase; display: block; margin-bottom: 3pt;
}
.note b { color: #008080; } .warn b { color: #806000; } .stop b { color: #800000; }
.divergence b { color: #800080; } .planned b { color: #505050; }

/* ---- reference structures ---- */
dl.ref dt { font-family: monospace; font-size: 11pt; background-color: #f0f0f0;
            border: 1px solid #404040; padding: 3pt 6pt; margin-top: 12pt; }
dl.ref dd { margin: 6pt 0 0 16pt; }

table.data      { border: 1px solid #404040; margin: 0 0 18pt; }
table.data th   { background-color: #c0c0c0; font-family: Verdana, sans-serif;
                  font-size: 8.5pt; text-align: left; border-bottom: 1px solid #404040; }
table.data td   { border-bottom: 1px solid #404040; font-size: 11pt; }
table.data .alt { background-color: #f0f0f0; }

/* ---- figures ---- */
.fig      { margin: 0 0 18pt; }
.fig .cap { font-family: Verdana, sans-serif; font-size: 8.5pt; color: #505050;
           margin-top: 4pt; }
.placeholder { border: 1px dashed #404040; background-color: #f0f0f0; padding: 12pt; }

.extmark { font-family: Verdana, sans-serif; font-size: 7.5pt; color: #505050; }
```

---

## 15. Verification checklist

Run every item before the manual ships.

- [ ] Both pages render with **identical** sidebar and body widths at 640, 800, 1024, 1440.
- [ ] `.sidebar font` rule deleted; one font-size authority.
- [ ] Every code block has a label bar, a border, and the correct kind class.
- [ ] No output block has been re-wrapped.
- [ ] Every command fits ~70 characters or uses a shell continuation.
- [ ] Every `h2`/`h3` has an `id`; every in-page link resolves.
- [ ] Seed banner present on every page, including print.
- [ ] Breadcrumb present on every page.
- [ ] Sidebar current-page marker set correctly on every page.
- [ ] Every functional image has real alt text; decorative images have `alt=""`.
- [ ] Button images carry both `name` and `id`.
- [ ] CSS off: frame and code surfaces still legible.
- [ ] JavaScript off: nav, TOC tree, and A–Z search all reachable.
- [ ] Images off: all navigation still usable.
- [ ] 16 colours: code blocks, sidebar, and callouts still delimited.
- [ ] NN4: no horizontal layout break; spacer GIFs present.
- [ ] Print: chrome hidden, breadcrumb and seed retained, no block split across pages.
- [ ] `charset=utf-8` declared and files saved to match.
- [ ] Chinese page tested on a Win98 install **without** CJK fonts, and the requirement documented.
- [ ] CD mastered with Joliet, or an 8.3 alias set shipped.

---

## 16. Summary of the change

Three sentences describe the whole revision:

1. **Pin the widths in HTML.** The frame stops being content-derived and becomes identical on every page.
2. **Give every code block a label bar.** Structure, not colour, is what distinguishes code from prose — and it survives every degradation the platform can throw at it.
3. **Add the manual apparatus** — breadcrumb, anchors, step nav, seed identity, callouts, reference structures — so any page in any volume can be authored from the template without inventing markup.

The palette you liked stays. The strategy you chose stays. What changes is that the frame is now declared, the code is unmistakable, and the manual has the parts a manual is supposed to have.
