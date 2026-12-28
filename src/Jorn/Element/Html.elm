module Jorn.Element.Html exposing
    ( html, head, base, link, meta, style, title, body
    , address, article, aside, footer, header, h1, h2, h3, h4, h5, h6, hgroup
    , main_, nav, section, search
    , blockquote, dd, div, dl, dt, figcaption, figure, hr, li, menu, ol, p, pre
    , ul
    , a, abbr, b, bdi, bdo, br, cite, code, data, dfn, em, i, kbd, mark, q, rp
    , rt, ruby, s, samp, small, span, strong, sub, sup, time, u, var, wbr
    , area, audio, img, map, track, video
    , embed, iframe, object, picture, source
    , svg, math
    , canvas, noscript, script
    , del, ins
    , caption, col, colgroup, table, tbody, td, tfoot, th, thead, tr
    , button, datalist, fieldset, form, input, label, legend, meter, optgroup
    , option, output, progress, select, selectedcontent, textarea
    , details, dialog, summary
    , slot, template
    )

{-| One function per HTML element. Each is a thin wrapper around
`Jorn.Element.element`, so anything missing here still works through `element`
with the tag name.

Void elements, the ones that can never have children (`br`, `hr`, `img`,
`input`, `link`, `meta`, ...), take only attributes:

    Html.input [ Attribute.value model.name, Event.onInput Rename ]


# Document

The document and its metadata.

@docs html, head, base, link, meta, style, title, body


# Sections

@docs address, article, aside, footer, header, h1, h2, h3, h4, h5, h6, hgroup
@docs main_, nav, section, search


# Text content

@docs blockquote, dd, div, dl, dt, figcaption, figure, hr, li, menu, ol, p, pre
@docs ul


# Inline text

@docs a, abbr, b, bdi, bdo, br, cite, code, data, dfn, em, i, kbd, mark, q, rp
@docs rt, ruby, s, samp, small, span, strong, sub, sup, time, u, var, wbr


# Images and media

@docs area, audio, img, map, track, video


# Embedded content

@docs embed, iframe, object, picture, source


# Other namespaces

`svg` and `math` start a subtree in the SVG and MathML namespaces. Build what
goes inside with `Jorn.Element.Svg` and `Jorn.Element.MathMl`.

@docs svg, math


# Scripting

@docs canvas, noscript, script


# Edits

@docs del, ins


# Tables

@docs caption, col, colgroup, table, tbody, td, tfoot, th, thead, tr


# Forms

@docs button, datalist, fieldset, form, input, label, legend, meter, optgroup
@docs option, output, progress, select, selectedcontent, textarea


# Interactive

@docs details, dialog, summary


# Web components

@docs slot, template

-}

import Jorn.Attribute exposing (Attribute)
import Jorn.Element exposing (Element)
import Jorn.Internal.Vdom as Vdom


{-| `<html>`, the root of a whole document, for `Element.toDocumentString` and
`Jorn.Static` pages.
-}
html : List (Attribute msg) -> List (Element msg) -> Element msg
html =
    element "html"


{-| `<head>`, the document's metadata: its `title`, `meta` and `link`
elements, and scripts.
-}
head : List (Attribute msg) -> List (Element msg) -> Element msg
head =
    element "head"


{-| `<base>`, the address that relative URLs in the page resolve against. It
goes in `head`.
-}
base : List (Attribute msg) -> Element msg
base =
    void "base"


{-| `<link>`, a relationship to another resource, like a stylesheet with `rel
"stylesheet"`. It usually goes in `head`.
-}
link : List (Attribute msg) -> Element msg
link =
    void "link"


{-| `<meta>`, metadata about the document, like its description or viewport.
It goes in `head`.
-}
meta : List (Attribute msg) -> Element msg
meta =
    void "meta"


{-| `<style>`, CSS written into the page.
-}
style : List (Attribute msg) -> List (Element msg) -> Element msg
style =
    element "style"


{-| `<title>`, the document's title, shown in the browser's tab. It goes in
`head`. An app with `Jorn.Navigation` sets it from its view instead.
-}
title : List (Attribute msg) -> List (Element msg) -> Element msg
title =
    element "title"


{-| `<body>`, the content of a whole document, such as a `Jorn.Static` page.
-}
body : List (Attribute msg) -> List (Element msg) -> Element msg
body =
    element "body"


{-| `<address>`, contact details for the page or for the nearest `article`.
-}
address : List (Attribute msg) -> List (Element msg) -> Element msg
address =
    element "address"


{-| `<article>`, a self-contained piece, like a post or a comment, that would
make sense on its own.
-}
article : List (Attribute msg) -> List (Element msg) -> Element msg
article =
    element "article"


{-| `<aside>`, content to one side of the main content, like a sidebar or a
call-out.
-}
aside : List (Attribute msg) -> List (Element msg) -> Element msg
aside =
    element "aside"


{-| `<footer>`, the footer of the page, or of the nearest section or
`article`.
-}
footer : List (Attribute msg) -> List (Element msg) -> Element msg
footer =
    element "footer"


{-| `<header>`, introductory content for the page or the nearest section, like
a logo and navigation.
-}
header : List (Attribute msg) -> List (Element msg) -> Element msg
header =
    element "header"


{-| `<h1>`, a heading of the highest level, usually one to a page.
-}
h1 : List (Attribute msg) -> List (Element msg) -> Element msg
h1 =
    element "h1"


{-| `<h2>`, a heading of the second level.
-}
h2 : List (Attribute msg) -> List (Element msg) -> Element msg
h2 =
    element "h2"


{-| `<h3>`, a heading of the third level.
-}
h3 : List (Attribute msg) -> List (Element msg) -> Element msg
h3 =
    element "h3"


{-| `<h4>`, a heading of the fourth level.
-}
h4 : List (Attribute msg) -> List (Element msg) -> Element msg
h4 =
    element "h4"


{-| `<h5>`, a heading of the fifth level.
-}
h5 : List (Attribute msg) -> List (Element msg) -> Element msg
h5 =
    element "h5"


{-| `<h6>`, a heading of the sixth level, the lowest.
-}
h6 : List (Attribute msg) -> List (Element msg) -> Element msg
h6 =
    element "h6"


{-| `<hgroup>`, a heading together with its subtitles, which are `p` elements.
-}
hgroup : List (Attribute msg) -> List (Element msg) -> Element msg
hgroup =
    element "hgroup"


{-| `<main>`. The underscore keeps it apart from a module's `main`.
-}
main_ : List (Attribute msg) -> List (Element msg) -> Element msg
main_ =
    element "main"


{-| `<nav>`, a section of navigation links.
-}
nav : List (Attribute msg) -> List (Element msg) -> Element msg
nav =
    element "nav"


{-| `<section>`, a section of a document, usually with a heading.
-}
section : List (Attribute msg) -> List (Element msg) -> Element msg
section =
    element "section"


{-| `<search>`, the part of the page that searches or filters, like a search
form.
-}
search : List (Attribute msg) -> List (Element msg) -> Element msg
search =
    element "search"


{-| `<blockquote>`, a quotation set as its own block. Where it's from goes in
`cite`.
-}
blockquote : List (Attribute msg) -> List (Element msg) -> Element msg
blockquote =
    element "blockquote"


{-| `<dd>`, the description of a term in a `dl`.
-}
dd : List (Attribute msg) -> List (Element msg) -> Element msg
dd =
    element "dd"


{-| `<div>`, a container with no meaning of its own, for grouping and styling.
-}
div : List (Attribute msg) -> List (Element msg) -> Element msg
div =
    element "div"


{-| `<dl>`, a list of terms, in `dt` elements, each followed by its
descriptions, in `dd` elements.
-}
dl : List (Attribute msg) -> List (Element msg) -> Element msg
dl =
    element "dl"


{-| `<dt>`, a term in a `dl`.
-}
dt : List (Attribute msg) -> List (Element msg) -> Element msg
dt =
    element "dt"


{-| `<figcaption>`, the caption of a `figure`.
-}
figcaption : List (Attribute msg) -> List (Element msg) -> Element msg
figcaption =
    element "figcaption"


{-| `<figure>`, self-contained content, like an image, a diagram or a code
listing, with an optional `figcaption`.
-}
figure : List (Attribute msg) -> List (Element msg) -> Element msg
figure =
    element "figure"


{-| `<hr>`, a change of topic between paragraphs, shown as a horizontal rule.
-}
hr : List (Attribute msg) -> Element msg
hr =
    void "hr"


{-| `<li>`, an item in a `ul`, `ol` or `menu`.
-}
li : List (Attribute msg) -> List (Element msg) -> Element msg
li =
    element "li"


{-| `<menu>`, a list of commands, like a toolbar, with `li` items.
-}
menu : List (Attribute msg) -> List (Element msg) -> Element msg
menu =
    element "menu"


{-| `<ol>`, a list of `li` items in order, numbered by default.
-}
ol : List (Attribute msg) -> List (Element msg) -> Element msg
ol =
    element "ol"


{-| `<p>`, a paragraph.
-}
p : List (Attribute msg) -> List (Element msg) -> Element msg
p =
    element "p"


{-| `<pre>`, text shown as written, spaces and line breaks included, usually
in a monospace font.
-}
pre : List (Attribute msg) -> List (Element msg) -> Element msg
pre =
    element "pre"


{-| `<ul>`, a list of `li` items in no particular order, shown with bullets by
default.
-}
ul : List (Attribute msg) -> List (Element msg) -> Element msg
ul =
    element "ul"


{-| `<a>`, a link to wherever its `href` points.
-}
a : List (Attribute msg) -> List (Element msg) -> Element msg
a =
    element "a"


{-| `<abbr>`, an abbreviation, with its full form in `title`.
-}
abbr : List (Attribute msg) -> List (Element msg) -> Element msg
abbr =
    element "abbr"


{-| `<b>`, text set apart in bold without extra importance. For importance,
use `strong`.
-}
b : List (Attribute msg) -> List (Element msg) -> Element msg
b =
    element "b"


{-| `<bdi>`, text kept apart from the direction of the text around it, like a
name that may be written right to left.
-}
bdi : List (Attribute msg) -> List (Element msg) -> Element msg
bdi =
    element "bdi"


{-| `<bdo>`, text shown in the direction its `dir` gives, whatever its
characters say.
-}
bdo : List (Attribute msg) -> List (Element msg) -> Element msg
bdo =
    element "bdo"


{-| `<br>`, a line break in text.
-}
br : List (Attribute msg) -> Element msg
br =
    void "br"


{-| `<cite>`, the title of a work, like a book or a film.
-}
cite : List (Attribute msg) -> List (Element msg) -> Element msg
cite =
    element "cite"


{-| `<code>`, a fragment of computer code.
-}
code : List (Attribute msg) -> List (Element msg) -> Element msg
code =
    element "code"


{-| `<data>`, text with a machine-readable version of it in `value`.
-}
data : List (Attribute msg) -> List (Element msg) -> Element msg
data =
    element "data"


{-| `<dfn>`, the term a sentence defines.
-}
dfn : List (Attribute msg) -> List (Element msg) -> Element msg
dfn =
    element "dfn"


{-| `<em>`, emphasis, the way a word is stressed when it's spoken.
-}
em : List (Attribute msg) -> List (Element msg) -> Element msg
em =
    element "em"


{-| `<i>`, text in another voice, like a word from another language or a
thought, shown in italics.
-}
i : List (Attribute msg) -> List (Element msg) -> Element msg
i =
    element "i"


{-| `<kbd>`, keyboard input, like a shortcut to press.
-}
kbd : List (Attribute msg) -> List (Element msg) -> Element msg
kbd =
    element "kbd"


{-| `<mark>`, text highlighted for reference, like the matches of a search.
-}
mark : List (Attribute msg) -> List (Element msg) -> Element msg
mark =
    element "mark"


{-| `<q>`, a short quotation in a sentence. The browser adds the quotation
marks.
-}
q : List (Attribute msg) -> List (Element msg) -> Element msg
q =
    element "q"


{-| `<rp>`, parentheses around a `ruby` annotation, for browsers that can't
show ruby.
-}
rp : List (Attribute msg) -> List (Element msg) -> Element msg
rp =
    element "rp"


{-| `<rt>`, the annotation in a `ruby`, like how to read the characters it's
over.
-}
rt : List (Attribute msg) -> List (Element msg) -> Element msg
rt =
    element "rt"


{-| `<ruby>`, text with small annotations over or beside it, in `rt` elements.
-}
ruby : List (Attribute msg) -> List (Element msg) -> Element msg
ruby =
    element "ruby"


{-| `<s>`, text that's no longer accurate or relevant, struck through.
-}
s : List (Attribute msg) -> List (Element msg) -> Element msg
s =
    element "s"


{-| `<samp>`, sample output from a program.
-}
samp : List (Attribute msg) -> List (Element msg) -> Element msg
samp =
    element "samp"


{-| `<small>`, side comments and small print, like a copyright line.
-}
small : List (Attribute msg) -> List (Element msg) -> Element msg
small =
    element "small"


{-| `<span>`, an inline container with no meaning of its own, for styling part
of some text.
-}
span : List (Attribute msg) -> List (Element msg) -> Element msg
span =
    element "span"


{-| `<strong>`, text of strong importance, seriousness or urgency, usually
shown in bold.
-}
strong : List (Attribute msg) -> List (Element msg) -> Element msg
strong =
    element "strong"


{-| `<sub>`, a subscript, like the 2 in H₂O.
-}
sub : List (Attribute msg) -> List (Element msg) -> Element msg
sub =
    element "sub"


{-| `<sup>`, a superscript, like an exponent.
-}
sup : List (Attribute msg) -> List (Element msg) -> Element msg
sup =
    element "sup"


{-| `<time>`, a date or time, with a machine-readable version of it in
`datetime`.
-}
time : List (Attribute msg) -> List (Element msg) -> Element msg
time =
    element "time"


{-| `<u>`, text with an annotation that isn't spelled out, like a misspelling,
shown underlined.
-}
u : List (Attribute msg) -> List (Element msg) -> Element msg
u =
    element "u"


{-| `<var>`, a variable, in mathematics or in code.
-}
var : List (Attribute msg) -> List (Element msg) -> Element msg
var =
    element "var"


{-| `<wbr>`, a place where a long word may break onto the next line.
-}
wbr : List (Attribute msg) -> Element msg
wbr =
    void "wbr"


{-| `<area>`, a clickable region of an image `map`.
-}
area : List (Attribute msg) -> Element msg
area =
    void "area"


{-| `<audio>`, a sound player. Its `src`, or the `source` elements in it, say
what to play.
-}
audio : List (Attribute msg) -> List (Element msg) -> Element msg
audio =
    element "audio"


{-| `<img>`, an image. Its `alt` text stands in for it for people who can't
see it.
-}
img : List (Attribute msg) -> Element msg
img =
    void "img"


{-| `<map>`, an image map: clickable `area` elements over the image that names
it with `usemap`.
-}
map : List (Attribute msg) -> List (Element msg) -> Element msg
map =
    element "map"


{-| `<track>`, timed text for a `video` or `audio`, like subtitles.
-}
track : List (Attribute msg) -> Element msg
track =
    void "track"


{-| `<video>`, a video player. Its `src`, or the `source` elements in it, say
what to play.
-}
video : List (Attribute msg) -> List (Element msg) -> Element msg
video =
    element "video"


{-| `<embed>`, external content that the browser or a plugin shows, like a
PDF.
-}
embed : List (Attribute msg) -> Element msg
embed =
    void "embed"


{-| `<iframe>`, another page embedded in this one.
-}
iframe : List (Attribute msg) -> List (Element msg) -> Element msg
iframe =
    element "iframe"


{-| `<object>`, an external resource, like a PDF or an image, embedded in the
page.
-}
object : List (Attribute msg) -> List (Element msg) -> Element msg
object =
    element "object"


{-| `<picture>`, an image with `source` elements for different screens and
formats, and an `img` for when none fits.
-}
picture : List (Attribute msg) -> List (Element msg) -> Element msg
picture =
    element "picture"


{-| `<source>`, one of the files an `audio`, `video` or `picture` can use, for
the browser to choose from.
-}
source : List (Attribute msg) -> Element msg
source =
    void "source"


{-| An `<svg>` element, in the SVG namespace.
-}
svg : List (Attribute msg) -> List (Element msg) -> Element msg
svg =
    namespaced "http://www.w3.org/2000/svg" "svg"


{-| A `<math>` element, in the MathML namespace.
-}
math : List (Attribute msg) -> List (Element msg) -> Element msg
math =
    namespaced "http://www.w3.org/1998/Math/MathML" "math"


{-| `<canvas>`, a surface to draw on from JavaScript.
-}
canvas : List (Attribute msg) -> List (Element msg) -> Element msg
canvas =
    element "canvas"


{-| `<noscript>`, content for when scripts don't run, like a message in a
static page for visitors with JavaScript turned off.
-}
noscript : List (Attribute msg) -> List (Element msg) -> Element msg
noscript =
    element "noscript"


{-| A script element. One the page adds from a view never runs, whatever it
holds, as with elm/html, so no view can run JavaScript. In HTML, from
`Element.toDocumentString`, `jorn build` or `render`, the browser runs it as it
runs any script in a page, and an app that starts over that HTML keeps it.
That's how a page loads its app.
-}
script : List (Attribute msg) -> List (Element msg) -> Element msg
script =
    element "script"


{-| `<del>`, text that was removed from the document.
-}
del : List (Attribute msg) -> List (Element msg) -> Element msg
del =
    element "del"


{-| `<ins>`, text that was added to the document.
-}
ins : List (Attribute msg) -> List (Element msg) -> Element msg
ins =
    element "ins"


{-| `<caption>`, the title of a `table`, as its first child.
-}
caption : List (Attribute msg) -> List (Element msg) -> Element msg
caption =
    element "caption"


{-| `<col>`, one or more columns of a table, to style together. It goes in a
`colgroup`.
-}
col : List (Attribute msg) -> Element msg
col =
    void "col"


{-| `<colgroup>`, a group of a table's columns.
-}
colgroup : List (Attribute msg) -> List (Element msg) -> Element msg
colgroup =
    element "colgroup"


{-| `<table>`, data in rows and columns.
-}
table : List (Attribute msg) -> List (Element msg) -> Element msg
table =
    element "table"


{-| `<tbody>`, the body rows of a `table`.
-}
tbody : List (Attribute msg) -> List (Element msg) -> Element msg
tbody =
    element "tbody"


{-| `<td>`, a data cell in a table row.
-}
td : List (Attribute msg) -> List (Element msg) -> Element msg
td =
    element "td"


{-| `<tfoot>`, the footer rows of a `table`, like totals.
-}
tfoot : List (Attribute msg) -> List (Element msg) -> Element msg
tfoot =
    element "tfoot"


{-| `<th>`, a header cell, for its column or its row, as its `scope` says.
-}
th : List (Attribute msg) -> List (Element msg) -> Element msg
th =
    element "th"


{-| `<thead>`, the header rows of a `table`.
-}
thead : List (Attribute msg) -> List (Element msg) -> Element msg
thead =
    element "thead"


{-| `<tr>`, a row of cells in a table.
-}
tr : List (Attribute msg) -> List (Element msg) -> Element msg
tr =
    element "tr"


{-| `<button>`. In a form, it submits the form, unless its `type_` is
`"button"` or `"reset"`.
-}
button : List (Attribute msg) -> List (Element msg) -> Element msg
button =
    element "button"


{-| `<datalist>`, the suggestions an `input` offers, as `option` elements. The
input names it with `list`.
-}
datalist : List (Attribute msg) -> List (Element msg) -> Element msg
datalist =
    element "datalist"


{-| `<fieldset>`, a group of a form's controls, named by its `legend`.
Disabling it disables them all.
-}
fieldset : List (Attribute msg) -> List (Element msg) -> Element msg
fieldset =
    element "fieldset"


{-| `<form>`, controls whose values are submitted together. See
`Event.onSubmit` and `Event.onSubmitFields`.
-}
form : List (Attribute msg) -> List (Element msg) -> Element msg
form =
    element "form"


{-| `<input>`, a form control of the kind its `type_` says: text by default,
or `"checkbox"`, `"email"`, `"date"` and others.
-}
input : List (Attribute msg) -> Element msg
input =
    void "input"


{-| `<label>`, the caption of a form control: the one inside it, or the one
whose `id` its `for` names.
-}
label : List (Attribute msg) -> List (Element msg) -> Element msg
label =
    element "label"


{-| `<legend>`, the caption of a `fieldset`.
-}
legend : List (Attribute msg) -> List (Element msg) -> Element msg
legend =
    element "legend"


{-| `<meter>`, a measurement in a known range, like how full a disk is.
-}
meter : List (Attribute msg) -> List (Element msg) -> Element msg
meter =
    element "meter"


{-| `<optgroup>`, a labelled group of `option` elements in a `select`.
-}
optgroup : List (Attribute msg) -> List (Element msg) -> Element msg
optgroup =
    element "optgroup"


{-| `<option>`, a choice in a `select` or a `datalist`.
-}
option : List (Attribute msg) -> List (Element msg) -> Element msg
option =
    element "option"


{-| `<output>`, the result of a calculation, or of something the user did.
-}
output : List (Attribute msg) -> List (Element msg) -> Element msg
output =
    element "output"


{-| `<progress>`, how far a task has got, like a download. Without a `value`,
it shows that something is happening.
-}
progress : List (Attribute msg) -> List (Element msg) -> Element msg
progress =
    element "progress"


{-| `<select>`, a control for picking one of its `option` elements, or several
with `multiple`.
-}
select : List (Attribute msg) -> List (Element msg) -> Element msg
select =
    element "select"


{-| `<selectedcontent>`, a copy of what's in the selected `option`, for the
`button` of a `select` you style yourself. The browser fills it in, so it takes
no children:

    Html.select [ Event.onChange Chose ]
        [ Html.button [] [ Html.selectedcontent [] ]
        , Html.option [ Attribute.value "tea" ] [ teaIcon, Element.text "Tea" ]
        , Html.option [ Attribute.value "coffee" ] [ coffeeIcon, Element.text "Coffee" ]
        ]

The button only shows where the browser supports `appearance: base-select` and
your CSS sets it on the `select`. Other browsers show an ordinary `select`.

-}
selectedcontent : List (Attribute msg) -> Element msg
selectedcontent attributes =
    element "selectedcontent" attributes []


{-| `<textarea>`, a text field of several lines.
-}
textarea : List (Attribute msg) -> List (Element msg) -> Element msg
textarea =
    element "textarea"


{-| `<details>`, more content that the user can show and hide, labelled by the
`summary` that's its first child.
-}
details : List (Attribute msg) -> List (Element msg) -> Element msg
details =
    element "details"


{-| `<dialog>`, a dialog box, shown while it's `open`. A button whose
`commandfor` names it, with `command "show-modal"`, opens it as a modal.
-}
dialog : List (Attribute msg) -> List (Element msg) -> Element msg
dialog =
    element "dialog"


{-| `<summary>`, the label of a `details` element, which opens and closes it.
-}
summary : List (Attribute msg) -> List (Element msg) -> Element msg
summary =
    element "summary"


{-| `<slot>`, where the children of a component's element show in the
component's view.
-}
slot : List (Attribute msg) -> List (Element msg) -> Element msg
slot =
    element "slot"


{-| `<template>`, HTML the browser keeps without showing it. With
`shadowrootmode`, it's a declarative shadow root.
-}
template : List (Attribute msg) -> List (Element msg) -> Element msg
template =
    element "template"


void : String -> List (Attribute msg) -> Element msg
void tag attributes =
    Vdom.Element "" tag Vdom.Void attributes []


element : String -> List (Attribute msg) -> List (Element msg) -> Element msg
element tag =
    Vdom.Element "" tag Vdom.Normal


namespaced : String -> String -> List (Attribute msg) -> List (Element msg) -> Element msg
namespaced namespace tag =
    Vdom.Element namespace tag Vdom.Normal
