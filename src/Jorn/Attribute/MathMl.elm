module Jorn.Attribute.MathMl exposing
    ( displaystyle, scriptlevel, mathsize, mathcolor, mathbackground
    , mathvariant, intent, arg
    , display, alttext
    , form, stretchy, symmetric, largeop, movablelimits, fence, separator
    , lspace, rspace, minsize, maxsize
    , width, height, depth, voffset
    , linethickness, accent, accentunder, columnspan
    , encoding, actiontype, selection
    )

{-| Attributes for MathML elements, the ones `Jorn.Element.MathMl` makes:

    import Jorn.Attribute.MathMl as MathAttr
    import Jorn.Element.MathMl as MathMl

    MathMl.math [ MathAttr.display "block" ]
        [ MathMl.mfrac [ MathAttr.linethickness "0" ]
            [ MathMl.mi [] [ Element.text "n" ], MathMl.mi [] [ Element.text "k" ] ]
        ]

These are all of MathML Core's attributes, apart from the ones that other
elements have too, like `class`, `dir`, `href` and `rowspan`, which are in
`Jorn.Attribute`. CSS often does the same as one of these, and works on MathML
as it does on HTML.


# Any element

@docs displaystyle, scriptlevel, mathsize, mathcolor, mathbackground
@docs mathvariant, intent, arg


# The expression

@docs display, alttext


# Operators

For `mo`. The browser knows how each operator is usually set, so these are for
when it should be different.

@docs form, stretchy, symmetric, largeop, movablelimits, fence, separator
@docs lspace, rspace, minsize, maxsize


# Space and size

For `mspace` and `mpadded`. The functions in `Jorn.Attribute` with the same
names take pixels, and these any CSS length.

@docs width, height, depth, voffset


# Fractions, limits and tables

A cell that spans rows takes `Attribute.rowspan`.

@docs linethickness, accent, accentunder, columnspan


# Annotations and actions

@docs encoding, actiontype, selection

-}

import Jorn.Attribute exposing (Attribute)
import Jorn.Internal.Vdom as Vdom


{-| Whether to lay the element out with the room of a formula on its own line,
like putting the limits of a sum above and below it, or tightly, as in a line
of text.
-}
displaystyle : Bool -> Attribute msg
displaystyle =
    trueFalse "displaystyle"


{-| How deep in scripts the element counts as being, which makes it smaller:
`"1"`, or `"+1"` and `"-1"` to change it from what it would be.
-}
scriptlevel : String -> Attribute msg
scriptlevel =
    Vdom.Attr "scriptlevel"


{-| The size of the element's text, like `"120%"` or `"2em"`.
-}
mathsize : String -> Attribute msg
mathsize =
    Vdom.Attr "mathsize"


{-| The color of the element. The `color` of its CSS does the same.
-}
mathcolor : String -> Attribute msg
mathcolor =
    Vdom.Attr "mathcolor"


{-| The color behind the element.
-}
mathbackground : String -> Attribute msg
mathbackground =
    Vdom.Attr "mathbackground"


{-| `"normal"` on an `mi` of one letter keeps it upright, where it would be
italic. Browsers ignore the other values: use the letters Unicode has for
those, like `ℝ`.
-}
mathvariant : String -> Attribute msg
mathvariant =
    Vdom.Attr "mathvariant"


{-| How a screen reader should say the element, like `"power($base,$exponent)"`,
with the names that `arg` gives its parts, for the ones that support it.
-}
intent : String -> Attribute msg
intent =
    Vdom.Attr "intent"


{-| A name for the element, for the `intent` of one around it.
-}
arg : String -> Attribute msg
arg =
    Vdom.Attr "arg"


{-| For `math`: `"block"` puts the expression on a line of its own, and `"inline"`,
the default, in the text around it.
-}
display : String -> Attribute msg
display =
    Vdom.Attr "display"


{-| For `math`: the expression in words. MathML Core gives it no effect, so for
screen readers use `Attribute.ariaLabel`.
-}
alttext : String -> Attribute msg
alttext =
    Vdom.Attr "alttext"


{-| Where the operator is: `"prefix"`, `"infix"` or `"postfix"`. The browser works
it out from where the `mo` is in its row.
-}
form : String -> Attribute msg
form =
    Vdom.Attr "form"


{-| Whether the operator grows to the height of what's next to it, as parentheses
do.
-}
stretchy : Bool -> Attribute msg
stretchy =
    trueFalse "stretchy"


{-| Whether an operator that grows does so evenly above and below the middle of the
line.
-}
symmetric : Bool -> Attribute msg
symmetric =
    trueFalse "symmetric"


{-| Whether the operator is drawn larger when there's room for it (see
`displaystyle`), as a sum is.
-}
largeop : Bool -> Attribute msg
largeop =
    trueFalse "largeop"


{-| Whether the operator's limits go beside it, as scripts, when there isn't room
above and below it (see `displaystyle`).
-}
movablelimits : Bool -> Attribute msg
movablelimits =
    trueFalse "movablelimits"


{-| Whether the operator is a fence, like a parenthesis. It doesn't change how
it's drawn.
-}
fence : Bool -> Attribute msg
fence =
    trueFalse "fence"


{-| Whether the operator is a separator, like a comma. It doesn't change how it's
drawn.
-}
separator : Bool -> Attribute msg
separator =
    trueFalse "separator"


{-| The space before an `mo`, or before what's in an `mpadded`, like `"0.2em"`.
-}
lspace : String -> Attribute msg
lspace =
    Vdom.Attr "lspace"


{-| The space after the operator, like `"0.2em"`.
-}
rspace : String -> Attribute msg
rspace =
    Vdom.Attr "rspace"


{-| The smallest an operator that grows can be, like `"2em"`.
-}
minsize : String -> Attribute msg
minsize =
    Vdom.Attr "minsize"


{-| The largest an operator that grows can be, like `"3em"`.
-}
maxsize : String -> Attribute msg
maxsize =
    Vdom.Attr "maxsize"


{-| How wide the space is, like `"1em"`.
-}
width : String -> Attribute msg
width =
    Vdom.Attr "width"


{-| How far it goes above the line the expression sits on, like `"1em"`.
-}
height : String -> Attribute msg
height =
    Vdom.Attr "height"


{-| How far it goes below the line the expression sits on, like `"0.5em"`.
-}
depth : String -> Attribute msg
depth =
    Vdom.Attr "depth"


{-| How far up to move what's in an `mpadded`, like `"0.5em"`.
-}
voffset : String -> Attribute msg
voffset =
    Vdom.Attr "voffset"


{-| How thick the line in an `mfrac` is, like `"2px"`. `"0"` leaves it out, as in
a binomial coefficient.
-}
linethickness : String -> Attribute msg
linethickness =
    Vdom.Attr "linethickness"


{-| Whether what's over a `mover` or `munderover` is an accent, like a hat, which
sits closer and isn't made smaller.
-}
accent : Bool -> Attribute msg
accent =
    trueFalse "accent"


{-| The same as `accent`, for what's under a `munder` or `munderover`.
-}
accentunder : Bool -> Attribute msg
accentunder =
    trueFalse "accentunder"


{-| How many columns an `mtd` spans. HTML's table cells call it `colspan`.
-}
columnspan : Int -> Attribute msg
columnspan n =
    Vdom.Attr "columnspan" (String.fromInt n)


{-| What an `annotation` or `annotationXml` is written in, like
`"application/x-tex"`.
-}
encoding : String -> Attribute msg
encoding =
    Vdom.Attr "encoding"


{-| What an `maction` does, like `"toggle"`. MathML Core gives it no
effect.
-}
actiontype : String -> Attribute msg
actiontype =
    Vdom.Attr "actiontype"


{-| Which of its expressions an `maction` shows, counting from 1. MathML Core
gives it no effect: browsers show the first.
-}
selection : Int -> Attribute msg
selection n =
    Vdom.Attr "selection" (String.fromInt n)


{-| MathML's yes and no. They're written out both ways, since `"false"` turns
off what the browser would do without the attribute.
-}
trueFalse : String -> Bool -> Attribute msg
trueFalse name on =
    Vdom.Attr name
        (if on then
            "true"

         else
            "false"
        )
