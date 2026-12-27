module Jorn.Element.MathMl exposing
    ( namespace
    , math
    , mi, mn, mo, ms, mspace, mtext
    , mrow, mfrac, msqrt, mroot, mstyle, merror, mpadded, mphantom
    , msub, msup, msubsup, munder, mover, munderover, mmultiscripts, mprescripts
    , mtable, mtr, mtd
    , semantics, annotation, annotationXml
    , a, maction
    )

{-| One function per MathML element, each in the MathML namespace. MathML's own
attributes are in `Jorn.Attribute.MathMl`:

    import Jorn.Attribute.MathMl as MathAttr
    import Jorn.Element.MathMl as MathMl

    MathMl.math [ MathAttr.display "block" ]
        [ MathMl.msup []
            [ MathMl.mi [] [ Element.text "x" ]
            , MathMl.mn [] [ Element.text "2" ]
            ]
        ]

These are the elements of MathML Core, the part of MathML that browsers
render. Anything else works through `Jorn.Element.namespaced` with `namespace`.


# Namespace

@docs namespace


# Root

@docs math


# Tokens

`mi` is an identifier, `mn` a number, `mo` an operator, `ms` a string literal
and `mtext` plain text. `mspace` is blank space, sized with attributes.

@docs mi, mn, mo, ms, mspace, mtext


# Layout

@docs mrow, mfrac, msqrt, mroot, mstyle, merror, mpadded, mphantom


# Scripts and limits

`mprescripts` goes inside `mmultiscripts`, between the scripts after the base
and the ones before it.

@docs msub, msup, msubsup, munder, mover, munderover, mmultiscripts, mprescripts


# Tables

@docs mtable, mtr, mtd


# Semantics

`semantics` pairs an expression with other ways to describe it, each in an
`annotation` or `annotationXml`.

@docs semantics, annotation, annotationXml


# Links and actions

@docs a, maction

-}

import Jorn.Attribute exposing (Attribute)
import Jorn.Element exposing (Element)
import Jorn.Internal.Vdom as Vdom


{-| The MathML namespace, `http://www.w3.org/1998/Math/MathML`.
-}
namespace : String
namespace =
    "http://www.w3.org/1998/Math/MathML"


namespaced : String -> String -> List (Attribute msg) -> List (Element msg) -> Element msg
namespaced ns tag =
    Vdom.Element ns tag Vdom.Normal


{-| The `<math>` element that starts an expression. Same as `Jorn.Element.Html.math`.
-}
math : List (Attribute msg) -> List (Element msg) -> Element msg
math =
    namespaced namespace "math"


{-| `<mi>`, an identifier, like a variable or a function's name.
-}
mi : List (Attribute msg) -> List (Element msg) -> Element msg
mi =
    namespaced namespace "mi"


{-| `<mn>`, a number.
-}
mn : List (Attribute msg) -> List (Element msg) -> Element msg
mn =
    namespaced namespace "mn"


{-| `<mo>`, an operator, like `+`, or a fence, like a parenthesis.
-}
mo : List (Attribute msg) -> List (Element msg) -> Element msg
mo =
    namespaced namespace "mo"


{-| `<ms>`, a string literal.
-}
ms : List (Attribute msg) -> List (Element msg) -> Element msg
ms =
    namespaced namespace "ms"


{-| `<mspace>`, a blank space of a given size.
-}
mspace : List (Attribute msg) -> List (Element msg) -> Element msg
mspace =
    namespaced namespace "mspace"


{-| `<mtext>`, text with no mathematical meaning, like a word in a formula.
-}
mtext : List (Attribute msg) -> List (Element msg) -> Element msg
mtext =
    namespaced namespace "mtext"


{-| `<mrow>`, parts of an expression in a row.
-}
mrow : List (Attribute msg) -> List (Element msg) -> Element msg
mrow =
    namespaced namespace "mrow"


{-| `<mfrac>`, a fraction: its first child over its second.
-}
mfrac : List (Attribute msg) -> List (Element msg) -> Element msg
mfrac =
    namespaced namespace "mfrac"


{-| `<msqrt>`, the square root of its children.
-}
msqrt : List (Attribute msg) -> List (Element msg) -> Element msg
msqrt =
    namespaced namespace "msqrt"


{-| `<mroot>`, a root: its first child under the radical sign, with its second
as the index.
-}
mroot : List (Attribute msg) -> List (Element msg) -> Element msg
mroot =
    namespaced namespace "mroot"


{-| `<mstyle>`, style for everything in it.
-}
mstyle : List (Attribute msg) -> List (Element msg) -> Element msg
mstyle =
    namespaced namespace "mstyle"


{-| `<merror>`, an error message, shown in place of the expression.
-}
merror : List (Attribute msg) -> List (Element msg) -> Element msg
merror =
    namespaced namespace "merror"


{-| `<mpadded>`, its content, with more or less space around it.
-}
mpadded : List (Attribute msg) -> List (Element msg) -> Element msg
mpadded =
    namespaced namespace "mpadded"


{-| `<mphantom>`, content that takes up its space without being shown.
-}
mphantom : List (Attribute msg) -> List (Element msg) -> Element msg
mphantom =
    namespaced namespace "mphantom"


{-| `<msub>`, its first child with its second as a subscript.
-}
msub : List (Attribute msg) -> List (Element msg) -> Element msg
msub =
    namespaced namespace "msub"


{-| `<msup>`, its first child with its second as a superscript.
-}
msup : List (Attribute msg) -> List (Element msg) -> Element msg
msup =
    namespaced namespace "msup"


{-| `<msubsup>`, its first child with a subscript and a superscript.
-}
msubsup : List (Attribute msg) -> List (Element msg) -> Element msg
msubsup =
    namespaced namespace "msubsup"


{-| `<munder>`, its first child with its second under it, like the limit under
"lim".
-}
munder : List (Attribute msg) -> List (Element msg) -> Element msg
munder =
    namespaced namespace "munder"


{-| `<mover>`, its first child with its second over it, like an accent.
-}
mover : List (Attribute msg) -> List (Element msg) -> Element msg
mover =
    namespaced namespace "mover"


{-| `<munderover>`, its first child with things under and over it, like the
bounds of a sum.
-}
munderover : List (Attribute msg) -> List (Element msg) -> Element msg
munderover =
    namespaced namespace "munderover"


{-| `<mmultiscripts>`, a base with scripts before and after it, like a
tensor's indices.
-}
mmultiscripts : List (Attribute msg) -> List (Element msg) -> Element msg
mmultiscripts =
    namespaced namespace "mmultiscripts"


{-| `<mprescripts>`, the point in an `mmultiscripts` where the scripts before
the base start.
-}
mprescripts : List (Attribute msg) -> List (Element msg) -> Element msg
mprescripts =
    namespaced namespace "mprescripts"


{-| `<mtable>`, a table or matrix, of `mtr` rows.
-}
mtable : List (Attribute msg) -> List (Element msg) -> Element msg
mtable =
    namespaced namespace "mtable"


{-| `<mtr>`, a row of an `mtable`.
-}
mtr : List (Attribute msg) -> List (Element msg) -> Element msg
mtr =
    namespaced namespace "mtr"


{-| `<mtd>`, a cell in an `mtr`.
-}
mtd : List (Attribute msg) -> List (Element msg) -> Element msg
mtd =
    namespaced namespace "mtd"


{-| `<semantics>`, an expression together with annotations of it.
-}
semantics : List (Attribute msg) -> List (Element msg) -> Element msg
semantics =
    namespaced namespace "semantics"


{-| `<annotation>`, a text annotation of an expression, like its LaTeX source,
in `semantics`.
-}
annotation : List (Attribute msg) -> List (Element msg) -> Element msg
annotation =
    namespaced namespace "annotation"


{-| `<annotation-xml>`.
-}
annotationXml : List (Attribute msg) -> List (Element msg) -> Element msg
annotationXml =
    namespaced namespace "annotation-xml"


{-| `<a>`, a link around part of an expression. It takes `Attribute.href` and
the other attributes of a link. It's new, and a browser that doesn't have it yet
shows the expression without the link.
-}
a : List (Attribute msg) -> List (Element msg) -> Element msg
a =
    namespaced namespace "a"


{-| `<maction>`, an expression with others to switch to. MathML Core has browsers
show only the first, so to switch between them, choose in your `view` instead.
-}
maction : List (Attribute msg) -> List (Element msg) -> Element msg
maction =
    namespaced namespace "maction"
