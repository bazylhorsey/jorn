module Jorn.Attribute exposing
    ( Attribute, Attr
    , attribute, property, none
    , class, classes, id, style, styles, title, lang, dir, data, tabindex, hidden, inert
    , accesskey, autocapitalize, autocorrect, autofocus, contenteditable, draggable
    , enterkeyhint, inputmode, spellcheck, translate, writingsuggestions
    , headingoffset, headingreset
    , popover, closedby, command, commandfor
    , itemid, itemprop, itemref, itemscope, itemtype
    , is, nonce, customelementregistry
    , href, type_, name, placeholder, for
    , value, checked, disabled
    , open, target, download, ping, rel, hreflang, referrerpolicy, shape, coords
    , as_, blocking, integrity, imagesrcset, imagesizes, color
    , async, defer, nomodule
    , alt, src, srcset, sizes, crossorigin, usemap, ismap, width, height
    , decoding, loading, fetchpriority, autoplay, controls, loop, muted
    , playsinline, poster, preload, kind, srclang, default
    , allow, allowfullscreen, sandbox, srcdoc, objectData
    , action, method, enctype, acceptCharset, novalidate, autocomplete, accept
    , required, readonly, multiple, min, max, step, minlength, maxlength
    , pattern, size, cols, rows, list, dirname, form, formaction, formenctype
    , formmethod, formnovalidate, formtarget, popovertarget, popovertargetaction
    , alpha, colorspace, switch, wrap, low, high, optimum
    , selected, label
    , defaultValue, defaultChecked, defaultSelected
    , httpEquiv, content, charset, media
    , shadowrootmode, shadowrootdelegatesfocus, shadowrootclonable
    , shadowrootserializable, shadowrootslotassignment
    , shadowrootcustomelementregistry
    , colspan, rowspan, span, headers, scope, abbr
    , start, reversed
    , cite, datetime
    , role, aria
    , ariaActivedescendant, ariaAtomic, ariaAutocomplete, ariaBraillelabel
    , ariaBrailleroledescription, ariaBusy, ariaChecked, ariaColcount
    , ariaColindex, ariaColindextext, ariaColspan, ariaControls, ariaCurrent
    , ariaDescribedby, ariaDescription, ariaDetails, ariaDisabled
    , ariaErrormessage, ariaExpanded, ariaFlowto, ariaHaspopup, ariaHidden
    , ariaInvalid, ariaKeyshortcuts, ariaLabel, ariaLabelledby, ariaLevel
    , ariaLive, ariaModal, ariaMultiline, ariaMultiselectable, ariaOrientation
    , ariaOwns, ariaPlaceholder, ariaPosinset, ariaPressed, ariaReadonly
    , ariaRelevant, ariaRequired, ariaRoledescription, ariaRowcount
    , ariaRowindex, ariaRowindextext, ariaRowspan, ariaSelected, ariaSetsize
    , ariaSort, ariaValuemax, ariaValuemin, ariaValuenow, ariaValuetext
    )

{-| Attributes and properties. Every attribute in the HTML standard has a
function here, apart from `slot`, which is `Component.slot`.

Attributes are strings and show up in server-rendered HTML. Properties are
JSON values set directly on the DOM object, which is what you want for live
state like an input's `value`.

None of them runs JavaScript, as with elm/html, so a URL or a name that comes
from outside, like a link a user posted, is safe to use. Attributes named
`on...` are left out, since they hold script: handlers come from
`Jorn.Event`. A `javascript:` URL, or a `data:text/html` one, becomes `""`
wherever the browser would follow or load it. To put HTML in an element, use
`Element.unsafeRawHtml`.

The exception, as in elm/html, is an `iframe`'s `srcdoc`, which holds a whole
document: its scripts run, with this page's origin unless the frame has a
`sandbox` attribute. Treat HTML for `srcdoc` as you would HTML for
`Element.unsafeRawHtml`, and add `sandbox` when it comes from outside.


# Types

@docs Attribute, Attr


# Primitives

@docs attribute, property, none


# Global attributes

These work on any element.

@docs class, classes, id, style, styles, title, lang, dir, data, tabindex, hidden, inert


# Editing and input

@docs accesskey, autocapitalize, autocorrect, autofocus, contenteditable, draggable
@docs enterkeyhint, inputmode, spellcheck, translate, writingsuggestions


# Headings

@docs headingoffset, headingreset


# Popovers and commands

@docs popover, closedby, command, commandfor


# Microdata

@docs itemid, itemprop, itemref, itemscope, itemtype


# Other global attributes

`slot`, `part` and `exportparts` are in `Jorn.Component`.

@docs is, nonce, customelementregistry


# Element attributes

@docs href, type_, name, placeholder, for


# Form controls

These are encoded so that server-rendered HTML and the live DOM agree. See
each function for details.

@docs value, checked, disabled


# Links

@docs open, target, download, ping, rel, hreflang, referrerpolicy, shape, coords


# Resources

@docs as_, blocking, integrity, imagesrcset, imagesizes, color
@docs async, defer, nomodule


# Images and media

@docs alt, src, srcset, sizes, crossorigin, usemap, ismap, width, height
@docs decoding, loading, fetchpriority, autoplay, controls, loop, muted
@docs playsinline, poster, preload, kind, srclang, default


# Frames and objects

@docs allow, allowfullscreen, sandbox, srcdoc, objectData


# Forms

@docs action, method, enctype, acceptCharset, novalidate, autocomplete, accept
@docs required, readonly, multiple, min, max, step, minlength, maxlength
@docs pattern, size, cols, rows, list, dirname, form, formaction, formenctype
@docs formmethod, formnovalidate, formtarget, popovertarget, popovertargetaction
@docs alpha, colorspace, switch, wrap, low, high, optimum


# Selection

@docs selected, label


# Initial values

For controls you don't want to keep in step with your model.

@docs defaultValue, defaultChecked, defaultSelected


# Meta

@docs httpEquiv, content, charset, media


# Templates

@docs shadowrootmode, shadowrootdelegatesfocus, shadowrootclonable
@docs shadowrootserializable, shadowrootslotassignment
@docs shadowrootcustomelementregistry


# Tables

@docs colspan, rowspan, span, headers, scope, abbr


# Lists

@docs start, reversed


# Quotes and dates

@docs cite, datetime


# Accessibility

`role` and the ARIA attributes. Every ARIA attribute takes a `String`, since
ARIA values are tokens like `"true"`, `"mixed"` or `"page"`, not plain
booleans:

    Html.button [ Attribute.ariaPressed "mixed", Attribute.ariaControls "menu" ] []

`aria "label" "Close"` sets any `aria-*` attribute, including ones added after
this package was written.

@docs role, aria
@docs ariaActivedescendant, ariaAtomic, ariaAutocomplete, ariaBraillelabel
@docs ariaBrailleroledescription, ariaBusy, ariaChecked, ariaColcount
@docs ariaColindex, ariaColindextext, ariaColspan, ariaControls, ariaCurrent
@docs ariaDescribedby, ariaDescription, ariaDetails, ariaDisabled
@docs ariaErrormessage, ariaExpanded, ariaFlowto, ariaHaspopup, ariaHidden
@docs ariaInvalid, ariaKeyshortcuts, ariaLabel, ariaLabelledby, ariaLevel
@docs ariaLive, ariaModal, ariaMultiline, ariaMultiselectable, ariaOrientation
@docs ariaOwns, ariaPlaceholder, ariaPosinset, ariaPressed, ariaReadonly
@docs ariaRelevant, ariaRequired, ariaRoledescription, ariaRowcount
@docs ariaRowindex, ariaRowindextext, ariaRowspan, ariaSelected, ariaSetsize
@docs ariaSort, ariaValuemax, ariaValuemin, ariaValuenow, ariaValuetext

-}

import Jorn.Internal.Vdom as Vdom
import Json.Encode as Encode exposing (Value)


{-| An attribute, property, or event handler on an element.
-}
type alias Attribute msg =
    Attr () msg


{-| What every attribute is underneath. Its first type is only there so the
options in `Jorn.Event` take nothing but event handlers: a handler is an
`Attr` of any kind, so it fits both an option and an element's list, and
everything in this module is an `Attribute`, which an option won't take. See
`Jorn.Event.Listener`.
-}
type alias Attr kind msg =
    Vdom.Attribute kind msg


{-| Any HTML attribute, for the ones this module doesn't have, or values its
functions don't take:

    Attribute.attribute "hidden" "until-found"

Within one element the last attribute with a name wins, except `class` and `style`, which accumulate: several `class` attributes
are joined with spaces and several `style` attributes with semicolons.

A name has to be one every browser takes: it starts with a letter, `_` or
`:`, and goes on with letters, digits, `-`, `.`, `_`, `:` or non-ASCII
characters. An attribute with any other name, like `@click`, is left out, in
the page and in HTML alike.

An attribute whose name starts with `on`, in any case, is left out too, since
the browser would run its value as JavaScript. So is any value that would run
script: a `javascript:` or `data:text/html` URL becomes `""` in an attribute
that takes a URL, like `href`, `src`, `action` or `formaction`, and in an SVG
animation's `from`, `to`, `by` and `values`, and so does an SVG animation's
`attributeName` when it names an `on...` attribute.

-}
attribute : String -> String -> Attribute msg
attribute name_ value_ =
    if Vdom.validAttributeName name_ then
        Vdom.Attr name_ value_

    else
        Vdom.NoAttribute


{-| Any DOM property, as JSON. Useful for custom elements that take objects:

    Attribute.property "items" (Encode.list Encode.string [ "red", "green" ])

`innerHTML` and `outerHTML` are left out, since they put HTML on the page
unchecked; `Element.unsafeRawHtml` is the way to do that. A property that
takes a URL, like an `a`'s `href`, follows the same rule as the attribute: a
`javascript:` or `data:text/html` URL becomes `""`. A property named `on...`
is set, since JSON can't be a function, so it never runs.

-}
property : String -> Value -> Attribute msg
property =
    Vdom.Prop


{-| An attribute that does nothing, for attributes you only sometimes want:

    Html.button
        [ Event.onClick Save
        , if model.saving then
            Attribute.disabled True

          else
            Attribute.none
        ]
        [ Element.text "Save" ]

-}
none : Attribute msg
none =
    Vdom.NoAttribute


{-| The element's classes, separated by spaces. Several on one element are
joined, so a view can add classes to ones it was given.
-}
class : String -> Attribute msg
class =
    Vdom.Attr "class"


{-| Include each class whose flag is `True`:

    Attribute.classes [ ( "todo", True ), ( "done", todo.done ) ]

-}
classes : List ( String, Bool ) -> Attribute msg
classes classList =
    classList
        |> List.filter Tuple.second
        |> List.map Tuple.first
        |> String.join " "
        |> class


{-| The element's id, which is unique in the page. `Effect.focus` and the
other effects that take an id find elements by it.
-}
id : String -> Attribute msg
id =
    Vdom.Attr "id"


{-| One CSS declaration. Several on one element are joined into a single
`style` attribute, the way several `class` attributes are:

    Html.div [ Attribute.style "color" "red", Attribute.style "padding" "1rem" ] []

Each declaration sets only its own property, as with elm/html, so a value
that comes from outside is safe to use. One whose property isn't a CSS name,
or whose value would end it and start another, with a `;` or a brace, or
leaves a string, a comment or brackets open, is left out.

-}
style : String -> String -> Attribute msg
style property_ value_ =
    case declaration ( property_, value_ ) of
        Just text_ ->
            Vdom.Attr "style" text_

        Nothing ->
            Vdom.NoAttribute


{-| Several CSS declarations at once. They join any other `style` on the
element, and each is checked as `style` checks one.

    Attribute.styles [ ( "color", "teal" ), ( "font-weight", "bold" ) ]

-}
styles : List ( String, String ) -> Attribute msg
styles declarations =
    case List.filterMap declaration declarations of
        [] ->
            Vdom.NoAttribute

        kept ->
            Vdom.Attr "style" (String.join "; " kept)


{-| A declaration, if it stays one: a property name, and a value that can't
end it early, so whatever comes after it in the attribute stays as it was.
-}
declaration : ( String, String ) -> Maybe String
declaration ( property_, value_ ) =
    if cssName property_ && withinDeclaration value_ then
        Just (property_ ++ ": " ++ value_)

    else
        Nothing


{-| A property's name: letters, digits, `-` and `_`, not starting with a
digit, which covers `-webkit-` names and custom properties like `--accent`.
-}
cssName : String -> Bool
cssName property_ =
    case String.uncons property_ of
        Just ( first, rest ) ->
            not (Char.isDigit first) && String.all nameCharacter (String.cons first rest)

        Nothing ->
            False


nameCharacter : Char -> Bool
nameCharacter c =
    Char.isAlphaNum c || c == '-' || c == '_' || Char.toCode c > 0x7F


{-| Whether a value leaves the declaration it's in open for nothing else: no
`;` outside a string or brackets, no braces, and every string, comment and
bracket it opens closed. A `;` inside brackets, like in
`url(data:image/png;base64,...)`, doesn't end the declaration.
-}
withinDeclaration : String -> Bool
withinDeclaration value_ =
    case String.foldl scan (Just { closers = [], quote = Nothing, escaped = False, slash = False }) value_ of
        Just end ->
            List.isEmpty end.closers && end.quote == Nothing && not end.escaped

        Nothing ->
            False


type alias Scan =
    { closers : List Char
    , quote : Maybe Char
    , escaped : Bool
    , slash : Bool
    }


scan : Char -> Maybe Scan -> Maybe Scan
scan c state =
    case state of
        Nothing ->
            Nothing

        Just at ->
            if at.escaped then
                Just { at | escaped = False, slash = False }

            else if c == '\\' then
                Just { at | escaped = True, slash = False }

            else
                case at.quote of
                    Just quote ->
                        if c == quote then
                            Just { at | quote = Nothing }

                        else if c == '\n' || c == '\u{000D}' || c == '\u{000C}' then
                            -- A string ends at a new line, and what follows is read as more declarations.
                            Nothing

                        else
                            Just at

                    Nothing ->
                        unquoted c at


unquoted : Char -> Scan -> Maybe Scan
unquoted c at =
    let
        plain =
            { at | slash = False }
    in
    if c == '"' || c == '\'' then
        Just { plain | quote = Just c }

    else if c == '(' then
        Just { plain | closers = ')' :: at.closers }

    else if c == '[' then
        Just { plain | closers = ']' :: at.closers }

    else if c == ')' || c == ']' then
        case at.closers of
            closer :: outer ->
                if closer == c then
                    Just { plain | closers = outer }

                else
                    Nothing

            [] ->
                Nothing

    else if c == '{' || c == '}' || (c == ';' && List.isEmpty at.closers) || (c == '*' && at.slash) then
        Nothing

    else
        Just { plain | slash = c == '/' }


{-| Advice about the element, which browsers show as a tooltip.
-}
title : String -> Attribute msg
title =
    Vdom.Attr "title"


{-| The language of an element's content, like `"en"` or `"pt-BR"`.
-}
lang : String -> Attribute msg
lang =
    Vdom.Attr "lang"


{-| Text direction: `"ltr"`, `"rtl"` or `"auto"`.
-}
dir : String -> Attribute msg
dir =
    Vdom.Attr "dir"


{-| A `data-*` attribute. `data "user-id" "42"` sets `data-user-id="42"`.
-}
data : String -> String -> Attribute msg
data key =
    attribute ("data-" ++ key)


{-| Whether the element can be focused, and where it comes as the Tab key
moves through the page: `0` puts it in the usual order, and `-1` lets only
code focus it.
-}
tabindex : Int -> Attribute msg
tabindex index =
    Vdom.Attr "tabindex" (String.fromInt index)


{-| Encoded the same way as `checked`.
-}
hidden : Bool -> Attribute msg
hidden =
    booleanAttribute "hidden"


{-| Encoded the same way as `checked`.
-}
inert : Bool -> Attribute msg
inert =
    booleanAttribute "inert"


{-| A key that focuses or activates the element, pressed with a modifier that
depends on the browser.
-}
accesskey : String -> Attribute msg
accesskey =
    Vdom.Attr "accesskey"


{-| How text typed on a virtual keyboard is capitalized: `"off"`, `"on"`,
`"words"` or `"characters"`.
-}
autocapitalize : String -> Attribute msg
autocapitalize =
    Vdom.Attr "autocapitalize"


{-| Whether the browser may correct spelling as the user types. Sent as `"on"`
or `"off"`.
-}
autocorrect : Bool -> Attribute msg
autocorrect on =
    Vdom.Attr "autocorrect" (onOff on)


{-| Encoded the same way as `checked`.
-}
autofocus : Bool -> Attribute msg
autofocus =
    booleanAttribute "autofocus"


{-| `"true"`, `"false"` or `"plaintext-only"`.
-}
contenteditable : String -> Attribute msg
contenteditable =
    Vdom.Attr "contenteditable"


{-| Whether the user can drag the element. Sent as `"true"` or `"false"`.
-}
draggable : Bool -> Attribute msg
draggable on =
    Vdom.Attr "draggable" (trueFalse on)


{-| The label on a virtual keyboard's enter key: `"enter"`, `"done"`, `"go"`,
`"next"`, `"previous"`, `"search"` or `"send"`.
-}
enterkeyhint : String -> Attribute msg
enterkeyhint =
    Vdom.Attr "enterkeyhint"


{-| Which virtual keyboard to show: `"text"`, `"decimal"`, `"numeric"`,
`"tel"`, `"search"`, `"email"`, `"url"` or `"none"`.
-}
inputmode : String -> Attribute msg
inputmode =
    Vdom.Attr "inputmode"


{-| Whether the browser checks the spelling in an editable element. Sent as
`"true"` or `"false"`.
-}
spellcheck : Bool -> Attribute msg
spellcheck on =
    Vdom.Attr "spellcheck" (trueFalse on)


{-| Whether the element's text should be translated. Sent as `"yes"` or
`"no"`.
-}
translate : Bool -> Attribute msg
translate on =
    Vdom.Attr "translate"
        (if on then
            "yes"

         else
            "no"
        )


{-| Whether the browser may suggest how to finish what the user is typing.
Sent as `"true"` or `"false"`.
-}
writingsuggestions : Bool -> Attribute msg
writingsuggestions on =
    Vdom.Attr "writingsuggestions" (trueFalse on)


{-| How many levels to add to the headings inside the element, from 0 to 8, so an
`h1` in it counts as an `h2` with `1`. It's new, so check that the browsers you
need have it.
-}
headingoffset : Int -> Attribute msg
headingoffset n =
    Vdom.Attr "headingoffset" (String.fromInt n)


{-| Start the headings inside the element again from their own levels, whatever
`headingoffset` the elements around it have. It's as new as `headingoffset`.
-}
headingreset : Bool -> Attribute msg
headingreset =
    booleanAttributeWith "headingreset" "headingReset"


{-| Make the element a popover: `"auto"`, `"manual"` or `"hint"`.
-}
popover : String -> Attribute msg
popover =
    Vdom.Attr "popover"


{-| Which user actions close a dialog: `"any"`, `"closerequest"` or `"none"`.
-}
closedby : String -> Attribute msg
closedby =
    Vdom.Attr "closedby"


{-| The command a button sends to the element named by `commandfor`, like
`"show-modal"`, `"close"` or `"toggle-popover"`.
-}
command : String -> Attribute msg
command =
    Vdom.Attr "command"


{-| The id of the element a button's `command` acts on.
-}
commandfor : String -> Attribute msg
commandfor =
    Vdom.Attr "commandfor"


{-| The global identifier of a microdata item, like a URL.
-}
itemid : String -> Attribute msg
itemid =
    Vdom.Attr "itemid"


{-| The name of a microdata property, whose value is the element's content.
-}
itemprop : String -> Attribute msg
itemprop =
    Vdom.Attr "itemprop"


{-| Ids of elements outside a microdata item that hold more of its properties,
separated by spaces.
-}
itemref : String -> Attribute msg
itemref =
    Vdom.Attr "itemref"


{-| Encoded the same way as `checked`.
-}
itemscope : Bool -> Attribute msg
itemscope =
    booleanAttribute "itemscope"


{-| The vocabulary of a microdata item, like `"https://schema.org/Person"`.
-}
itemtype : String -> Attribute msg
itemtype =
    Vdom.Attr "itemtype"


{-| The customized built-in element to use, for elements that extend a
native one.
-}
is : String -> Attribute msg
is =
    Vdom.Attr "is"


{-| A number used once, which a Content Security Policy can ask of scripts and
stylesheets.
-}
nonce : String -> Attribute msg
nonce =
    Vdom.Attr "nonce"


{-| Leave the custom elements in the element for a script to define, with a
registry of its own. The browser reads it from HTML, so it's for a page's
pre-rendered HTML, and does nothing on an element the page adds.
-}
customelementregistry : Bool -> Attribute msg
customelementregistry on =
    if on then
        Vdom.Attr "customelementregistry" ""

    else
        Vdom.NoAttribute


{-| Where a link goes, or where a `link` or `base` points. A `javascript:` URL
becomes `""` (see `attribute`).
-}
href : String -> Attribute msg
href =
    Vdom.Attr "href"


{-| The kind of `input`, `button`, `script` or `source`, and some other
elements, like `"checkbox"` or `"submit"`. The underscore keeps it apart from
Elm's `type` keyword.
-}
type_ : String -> Attribute msg
type_ =
    Vdom.Attr "type"


{-| The name a form control sends its value under. Also names an `iframe`, a
`form`, or what a `meta` is about.
-}
name : String -> Attribute msg
name =
    Vdom.Attr "name"


{-| A hint shown in an empty text field.
-}
placeholder : String -> Attribute msg
placeholder =
    Vdom.Attr "placeholder"


{-| The id of the control a `label` is for, or of the elements an `output` is
worked out from.
-}
for : String -> Attribute msg
for =
    Vdom.Attr "for"


{-| The value of a form control. Sent as the `value` attribute, so it shows up
in server-rendered HTML. The page keeps what the field shows in step with it:
when `update` turns down what someone typed, the field goes back to the
model's value, as with elm/html. To start a field off without controlling it,
use `defaultValue`.

    Html.input [ Attribute.value model.name, Event.onInput Rename ]

-}
value : String -> Attribute msg
value v =
    Vdom.Attr "value" v


{-| Present as an attribute when `True`. When `False`, sets the `checked`
property to `false`, so a box the user ticked is reset too. When `update` turns
down a tick, or the choice of a radio button, the box or the whole group goes
back to what the view says.

    Html.input [ Attribute.type_ "checkbox", Attribute.checked todo.done, Event.onCheck (SetDone todo.id) ]

-}
checked : Bool -> Attribute msg
checked =
    booleanAttribute "checked"


{-| Encoded the same way as `checked`.
-}
disabled : Bool -> Attribute msg
disabled =
    booleanAttribute "disabled"


{-| Whether a `details` or `dialog` is open. Encoded the same way as
`checked`, since people open and close them.
-}
open : Bool -> Attribute msg
open =
    booleanAttribute "open"


{-| Where to open a link or submit a form: `"_blank"`, `"_self"`, `"_parent"`,
`"_top"`, or a name.
-}
target : String -> Attribute msg
target =
    Vdom.Attr "target"


{-| Download the link instead of opening it, as this filename. `""` keeps the
server's name.
-}
download : String -> Attribute msg
download =
    Vdom.Attr "download"


{-| Space-separated URLs to notify when the link is followed.
-}
ping : String -> Attribute msg
ping =
    Vdom.Attr "ping"


{-| How what a link points to relates to the page, like `"stylesheet"`,
`"noopener"` or `"canonical"`.
-}
rel : String -> Attribute msg
rel =
    Vdom.Attr "rel"


{-| The language of the page a link goes to.
-}
hreflang : String -> Attribute msg
hreflang =
    Vdom.Attr "hreflang"


{-| How much of the page's address goes with the request, like `"no-referrer"`
or `"origin"`.
-}
referrerpolicy : String -> Attribute msg
referrerpolicy =
    Vdom.Attr "referrerpolicy"


{-| The shape of an `area` in an image map: `"rect"`, `"circle"`, `"poly"`, or
`"default"` for the whole image.
-}
shape : String -> Attribute msg
shape =
    Vdom.Attr "shape"


{-| Where an `area` is in its image map, as numbers separated by commas: the left,
top, right and bottom of a `"rect"`, the center and radius of a `"circle"`, or
each corner of a `"poly"`.
-}
coords : String -> Attribute msg
coords =
    Vdom.Attr "coords"


{-| `as`, on a preload `link`: what kind of resource it is.
-}
as_ : String -> Attribute msg
as_ =
    Vdom.Attr "as"


{-| What a script or stylesheet holds up until it has loaded, like `"render"`.
-}
blocking : String -> Attribute msg
blocking =
    Vdom.Attr "blocking"


{-| A hash that a script or stylesheet must match to be used, like
`"sha384-..."`.
-}
integrity : String -> Attribute msg
integrity =
    Vdom.Attr "integrity"


{-| For a `link` that preloads an image, the files to choose from, as in
`srcset`.
-}
imagesrcset : String -> Attribute msg
imagesrcset =
    Vdom.Attr "imagesrcset"


{-| For a `link` that preloads an image, how wide it's shown, as in `sizes`.
-}
imagesizes : String -> Attribute msg
imagesizes =
    Vdom.Attr "imagesizes"


{-| The color of a `link`'s `"mask-icon"`, which Safari shows for a pinned page.
For the color of text, use `style`. SVG's `color` is in
`Jorn.Attribute.Svg`, and sets the same attribute.
-}
color : String -> Attribute msg
color =
    Vdom.Attr "color"


{-| Run a `script` as soon as it has loaded, without holding up the page. It's for
a page's pre-rendered HTML, since a script that a view adds to the page never
runs.
-}
async : Bool -> Attribute msg
async =
    booleanAttribute "async"


{-| Run a `script` once the page's HTML has been read. A module does that without
it. Like `async`, it's for pre-rendered HTML.
-}
defer : Bool -> Attribute msg
defer =
    booleanAttribute "defer"


{-| Run a `script` only in browsers too old for modules. Like `async`, it's for
pre-rendered HTML.
-}
nomodule : Bool -> Attribute msg
nomodule =
    booleanAttributeWith "nomodule" "noModule"


{-| Text that stands in for an image for people who can't see it. `""` for an
image that's only decoration.
-}
alt : String -> Attribute msg
alt =
    Vdom.Attr "alt"


{-| The address of an image, script, media file or frame. A `javascript:` URL
becomes `""` (see `attribute`).
-}
src : String -> Attribute msg
src =
    Vdom.Attr "src"


{-| Image files for different screen densities or widths, like `"photo.jpg 1x,
photo-2x.jpg 2x"`.
-}
srcset : String -> Attribute msg
srcset =
    Vdom.Attr "srcset"


{-| How wide an image is shown at different screen sizes, for choosing a file
from its `srcset`, like `"(max-width: 600px) 100vw, 50vw"`.
-}
sizes : String -> Attribute msg
sizes =
    Vdom.Attr "sizes"


{-| `"anonymous"` or `"use-credentials"`.
-}
crossorigin : String -> Attribute msg
crossorigin =
    Vdom.Attr "crossorigin"


{-| The image `map` an `img` uses, as `"#name"`.
-}
usemap : String -> Attribute msg
usemap =
    Vdom.Attr "usemap"


{-| Encoded the same way as `checked`.
-}
ismap : Bool -> Attribute msg
ismap =
    booleanAttributeWith "ismap" "isMap"


{-| The width of an image, video, canvas or frame, in pixels.
-}
width : Int -> Attribute msg
width n =
    Vdom.Attr "width" (String.fromInt n)


{-| The height of an image, video, canvas or frame, in pixels.
-}
height : Int -> Attribute msg
height n =
    Vdom.Attr "height" (String.fromInt n)


{-| `"sync"`, `"async"` or `"auto"`.
-}
decoding : String -> Attribute msg
decoding =
    Vdom.Attr "decoding"


{-| `"eager"` or `"lazy"`.
-}
loading : String -> Attribute msg
loading =
    Vdom.Attr "loading"


{-| `"high"`, `"low"` or `"auto"`.
-}
fetchpriority : String -> Attribute msg
fetchpriority =
    Vdom.Attr "fetchpriority"


{-| Encoded the same way as `checked`.
-}
autoplay : Bool -> Attribute msg
autoplay =
    booleanAttribute "autoplay"


{-| Encoded the same way as `checked`.
-}
controls : Bool -> Attribute msg
controls =
    booleanAttribute "controls"


{-| Encoded the same way as `checked`.
-}
loop : Bool -> Attribute msg
loop =
    booleanAttribute "loop"


{-| Encoded the same way as `checked`.
-}
muted : Bool -> Attribute msg
muted =
    booleanAttribute "muted"


{-| Encoded the same way as `checked`.
-}
playsinline : Bool -> Attribute msg
playsinline =
    booleanAttributeWith "playsinline" "playsInline"


{-| An image that a `video` shows until it plays.
-}
poster : String -> Attribute msg
poster =
    Vdom.Attr "poster"


{-| `"none"`, `"metadata"` or `"auto"`.
-}
preload : String -> Attribute msg
preload =
    Vdom.Attr "preload"


{-| What a `track` holds: `"subtitles"`, `"captions"`, `"descriptions"`,
`"chapters"` or `"metadata"`.
-}
kind : String -> Attribute msg
kind =
    Vdom.Attr "kind"


{-| The language of a `track`, like `"en"`. Subtitles need one.
-}
srclang : String -> Attribute msg
srclang =
    Vdom.Attr "srclang"


{-| Show this `track` unless the user's settings choose another.
-}
default : Bool -> Attribute msg
default =
    booleanAttribute "default"


{-| What the page in an `iframe` may use, like `"camera; fullscreen"`.
-}
allow : String -> Attribute msg
allow =
    Vdom.Attr "allow"


{-| Whether the page in an `iframe` can fill the screen.
-}
allowfullscreen : Bool -> Attribute msg
allowfullscreen =
    booleanAttributeWith "allowfullscreen" "allowFullscreen"


{-| Limit what the page in an `iframe` can do. `""` allows nothing, and each word
allows one thing: `"allow-forms allow-scripts"`. With both `allow-scripts` and
`allow-same-origin`, a page from your own origin can take the limits off.
-}
sandbox : String -> Attribute msg
sandbox =
    Vdom.Attr "sandbox"


{-| A whole document to show in an `iframe`, as HTML. Its scripts run, with this
page's origin unless there's a `sandbox`, so for HTML that comes from outside,
add one:

    Html.iframe [ Attribute.sandbox "", Attribute.srcdoc message.html ] []

-}
srcdoc : String -> Attribute msg
srcdoc =
    Vdom.Attr "srcdoc"


{-| The file an `object` shows, which HTML calls `data`. A `javascript:` URL
becomes `""` (see `attribute`). For `data-*` attributes, see `data`.
-}
objectData : String -> Attribute msg
objectData =
    Vdom.Attr "data"


{-| The address a form is submitted to.
-}
action : String -> Attribute msg
action =
    Vdom.Attr "action"


{-| `"get"`, `"post"` or `"dialog"`.
-}
method : String -> Attribute msg
method =
    Vdom.Attr "method"


{-| How a form's data is encoded when it's posted, like
`"multipart/form-data"`.
-}
enctype : String -> Attribute msg
enctype =
    Vdom.Attr "enctype"


{-| `accept-charset`.
-}
acceptCharset : String -> Attribute msg
acceptCharset =
    Vdom.Attr "accept-charset"


{-| Encoded the same way as `checked`.
-}
novalidate : Bool -> Attribute msg
novalidate =
    booleanAttributeWith "novalidate" "noValidate"


{-| Like `"off"`, `"email"` or `"current-password"`.
-}
autocomplete : String -> Attribute msg
autocomplete =
    Vdom.Attr "autocomplete"


{-| File types a file input accepts, like `"image/*,.pdf"`.
-}
accept : String -> Attribute msg
accept =
    Vdom.Attr "accept"


{-| Encoded the same way as `checked`.
-}
required : Bool -> Attribute msg
required =
    booleanAttribute "required"


{-| Encoded the same way as `checked`.
-}
readonly : Bool -> Attribute msg
readonly =
    booleanAttributeWith "readonly" "readOnly"


{-| Encoded the same way as `checked`.
-}
multiple : Bool -> Attribute msg
multiple =
    booleanAttribute "multiple"


{-| A string, since it can be a number or a date.
-}
min : String -> Attribute msg
min =
    Vdom.Attr "min"


{-| A string, since it can be a number or a date.
-}
max : String -> Attribute msg
max =
    Vdom.Attr "max"


{-| A number, or `"any"`.
-}
step : String -> Attribute msg
step =
    Vdom.Attr "step"


{-| The fewest characters a text field accepts.
-}
minlength : Int -> Attribute msg
minlength n =
    Vdom.Attr "minlength" (String.fromInt n)


{-| The most characters a text field accepts.
-}
maxlength : Int -> Attribute msg
maxlength n =
    Vdom.Attr "maxlength" (String.fromInt n)


{-| A regular expression that a text field's value must match.
-}
pattern : String -> Attribute msg
pattern =
    Vdom.Attr "pattern"


{-| How many characters wide a text field is, or how many options a `select`
shows at once.
-}
size : Int -> Attribute msg
size n =
    Vdom.Attr "size" (String.fromInt n)


{-| How many characters wide a `textarea` is.
-}
cols : Int -> Attribute msg
cols n =
    Vdom.Attr "cols" (String.fromInt n)


{-| How many lines tall a `textarea` is.
-}
rows : Int -> Attribute msg
rows n =
    Vdom.Attr "rows" (String.fromInt n)


{-| The id of a `datalist` with suggestions.
-}
list : String -> Attribute msg
list =
    Vdom.Attr "list"


{-| The name the form sends the direction of a field's text under, along with
its value.
-}
dirname : String -> Attribute msg
dirname =
    Vdom.Attr "dirname"


{-| The id of the form a control belongs to, when it isn't inside it.
-}
form : String -> Attribute msg
form =
    Vdom.Attr "form"


{-| Where a submit button submits its form to, instead of the form's `action`.
-}
formaction : String -> Attribute msg
formaction =
    Vdom.Attr "formaction"


{-| How a submit button's form data is encoded, instead of the form's
`enctype`.
-}
formenctype : String -> Attribute msg
formenctype =
    Vdom.Attr "formenctype"


{-| How a submit button submits its form, `"get"`, `"post"` or `"dialog"`,
instead of the form's `method`.
-}
formmethod : String -> Attribute msg
formmethod =
    Vdom.Attr "formmethod"


{-| Encoded the same way as `checked`.
-}
formnovalidate : Bool -> Attribute msg
formnovalidate =
    booleanAttributeWith "formnovalidate" "formNoValidate"


{-| Where the response to a submit button's form opens, instead of the form's
`target`.
-}
formtarget : String -> Attribute msg
formtarget =
    Vdom.Attr "formtarget"


{-| The id of the popover a button shows, hides or toggles.
-}
popovertarget : String -> Attribute msg
popovertarget =
    Vdom.Attr "popovertarget"


{-| `"show"`, `"hide"` or `"toggle"`.
-}
popovertargetaction : String -> Attribute msg
popovertargetaction =
    Vdom.Attr "popovertargetaction"


{-| Let a color input pick an alpha value.
-}
alpha : Bool -> Attribute msg
alpha =
    booleanAttribute "alpha"


{-| `"limited-srgb"` or `"display-p3"`.
-}
colorspace : String -> Attribute msg
colorspace =
    Vdom.Attr "colorspace"


{-| Show a checkbox as a switch, in browsers that have them. Safari does, and
others show a checkbox.
-}
switch : Bool -> Attribute msg
switch =
    booleanAttribute "switch"


{-| Whether a form gets a `textarea`'s text with the line breaks it's shown with:
`"hard"` adds them, which needs `cols`, and `"soft"` doesn't.
-}
wrap : String -> Attribute msg
wrap =
    Vdom.Attr "wrap"


{-| Below this, a `meter`'s value counts as low.
-}
low : String -> Attribute msg
low =
    Vdom.Attr "low"


{-| Above this, a `meter`'s value counts as high.
-}
high : String -> Attribute msg
high =
    Vdom.Attr "high"


{-| The best value for a `meter`. The browser colors it by whether its value is in
the same part of the range, below `low`, above `high` or between, as this
is.
-}
optimum : String -> Attribute msg
optimum =
    Vdom.Attr "optimum"


{-| Whether an `option` is selected. Sent as an attribute and kept in step
with the live selection, like `checked`.
-}
selected : Bool -> Attribute msg
selected =
    booleanAttribute "selected"


{-| The text of an `optgroup`, or of an `option` in place of what's in it, or the
name of a `track` in the player's menu.
-}
label : String -> Attribute msg
label =
    Vdom.Attr "label"


{-| The value a control starts with, without controlling it afterwards: what
someone types stays, even when this changes. Use `value` instead to keep the
control in step with your model. Sent as the `defaultValue` property, which
the browser reflects into the `value` attribute.
-}
defaultValue : String -> Attribute msg
defaultValue v =
    property "defaultValue" (Encode.string v)


{-| Whether a checkbox or radio starts out checked, without controlling it
afterwards. Use `checked` instead to keep it in step with your model.
-}
defaultChecked : Bool -> Attribute msg
defaultChecked on =
    property "defaultChecked" (Encode.bool on)


{-| Whether an `option` starts out selected. Unlike `selected`, Jorn doesn't
copy it onto the live selection, so the option someone picks stays picked. Use
`selected` to keep the selection in step with your model.
-}
defaultSelected : Bool -> Attribute msg
defaultSelected on =
    property "defaultSelected" (Encode.bool on)


{-| `http-equiv`.
-}
httpEquiv : String -> Attribute msg
httpEquiv =
    Vdom.Attr "http-equiv"


{-| The value of a `meta` element, like the text of a page's description.
-}
content : String -> Attribute msg
content =
    Vdom.Attr "content"


{-| The document's character encoding, on a `meta`: `"utf-8"`.
-}
charset : String -> Attribute msg
charset =
    Vdom.Attr "charset"


{-| A media query, like `"(prefers-color-scheme: dark)"`.
-}
media : String -> Attribute msg
media =
    Vdom.Attr "media"


{-| Make a `template` a declarative shadow root: `"open"` or `"closed"`.
-}
shadowrootmode : String -> Attribute msg
shadowrootmode =
    Vdom.Attr "shadowrootmode"


{-| Encoded the same way as `checked`.
-}
shadowrootdelegatesfocus : Bool -> Attribute msg
shadowrootdelegatesfocus =
    booleanAttributeWith "shadowrootdelegatesfocus" "shadowRootDelegatesFocus"


{-| Encoded the same way as `checked`.
-}
shadowrootclonable : Bool -> Attribute msg
shadowrootclonable =
    booleanAttributeWith "shadowrootclonable" "shadowRootClonable"


{-| Encoded the same way as `checked`.
-}
shadowrootserializable : Bool -> Attribute msg
shadowrootserializable =
    booleanAttributeWith "shadowrootserializable" "shadowRootSerializable"


{-| How the shadow root's slots get their children: `"named"`, the default, by the
`slot` attribute, or `"manual"`, by a script. It's new, so check that the
browsers you need have it.
-}
shadowrootslotassignment : String -> Attribute msg
shadowrootslotassignment =
    Vdom.Attr "shadowrootslotassignment"


{-| Leave the custom elements in the shadow root for a script to define, with a
registry of its own.
-}
shadowrootcustomelementregistry : Bool -> Attribute msg
shadowrootcustomelementregistry on =
    if on then
        Vdom.Attr "shadowrootcustomelementregistry" ""

    else
        Vdom.NoAttribute


{-| How many columns a table cell spans.
-}
colspan : Int -> Attribute msg
colspan n =
    Vdom.Attr "colspan" (String.fromInt n)


{-| How many rows a table cell spans.
-}
rowspan : Int -> Attribute msg
rowspan n =
    Vdom.Attr "rowspan" (String.fromInt n)


{-| How many columns a `col` or `colgroup` spans.
-}
span : Int -> Attribute msg
span n =
    Vdom.Attr "span" (String.fromInt n)


{-| Space-separated ids of the header cells for this cell.
-}
headers : String -> Attribute msg
headers =
    Vdom.Attr "headers"


{-| `"row"`, `"col"`, `"rowgroup"` or `"colgroup"`.
-}
scope : String -> Attribute msg
scope =
    Vdom.Attr "scope"


{-| A short form of a header cell's text, which screen readers can use.
-}
abbr : String -> Attribute msg
abbr =
    Vdom.Attr "abbr"


{-| The number an `ol` starts from.
-}
start : Int -> Attribute msg
start n =
    Vdom.Attr "start" (String.fromInt n)


{-| Number an `ol` downwards.
-}
reversed : Bool -> Attribute msg
reversed =
    booleanAttribute "reversed"


{-| Where a quotation in a `blockquote` or `q`, or a change in a `del` or
`ins`, comes from, as a URL.
-}
cite : String -> Attribute msg
cite =
    Vdom.Attr "cite"


{-| A machine-readable date or time for a `time`, `del` or `ins`, like
`"2026-12-04"`.
-}
datetime : String -> Attribute msg
datetime =
    Vdom.Attr "datetime"


{-| The element's ARIA role, like `"button"`, `"dialog"` or `"tab"`.
-}
role : String -> Attribute msg
role =
    Vdom.Attr "role"


{-| Any `aria-*` attribute: `aria "label" "Close"` sets `aria-label="Close"`.
-}
aria : String -> String -> Attribute msg
aria name_ =
    attribute ("aria-" ++ name_)


{-| `aria-activedescendant`
-}
ariaActivedescendant : String -> Attribute msg
ariaActivedescendant =
    aria "activedescendant"


{-| `aria-atomic`
-}
ariaAtomic : String -> Attribute msg
ariaAtomic =
    aria "atomic"


{-| `aria-autocomplete`
-}
ariaAutocomplete : String -> Attribute msg
ariaAutocomplete =
    aria "autocomplete"


{-| `aria-braillelabel`
-}
ariaBraillelabel : String -> Attribute msg
ariaBraillelabel =
    aria "braillelabel"


{-| `aria-brailleroledescription`
-}
ariaBrailleroledescription : String -> Attribute msg
ariaBrailleroledescription =
    aria "brailleroledescription"


{-| `aria-busy`
-}
ariaBusy : String -> Attribute msg
ariaBusy =
    aria "busy"


{-| `aria-checked`
-}
ariaChecked : String -> Attribute msg
ariaChecked =
    aria "checked"


{-| `aria-colcount`
-}
ariaColcount : String -> Attribute msg
ariaColcount =
    aria "colcount"


{-| `aria-colindex`
-}
ariaColindex : String -> Attribute msg
ariaColindex =
    aria "colindex"


{-| `aria-colindextext`
-}
ariaColindextext : String -> Attribute msg
ariaColindextext =
    aria "colindextext"


{-| `aria-colspan`
-}
ariaColspan : String -> Attribute msg
ariaColspan =
    aria "colspan"


{-| `aria-controls`
-}
ariaControls : String -> Attribute msg
ariaControls =
    aria "controls"


{-| `aria-current`
-}
ariaCurrent : String -> Attribute msg
ariaCurrent =
    aria "current"


{-| `aria-describedby`
-}
ariaDescribedby : String -> Attribute msg
ariaDescribedby =
    aria "describedby"


{-| `aria-description`
-}
ariaDescription : String -> Attribute msg
ariaDescription =
    aria "description"


{-| `aria-details`
-}
ariaDetails : String -> Attribute msg
ariaDetails =
    aria "details"


{-| `aria-disabled`
-}
ariaDisabled : String -> Attribute msg
ariaDisabled =
    aria "disabled"


{-| `aria-errormessage`
-}
ariaErrormessage : String -> Attribute msg
ariaErrormessage =
    aria "errormessage"


{-| `aria-expanded`
-}
ariaExpanded : String -> Attribute msg
ariaExpanded =
    aria "expanded"


{-| `aria-flowto`
-}
ariaFlowto : String -> Attribute msg
ariaFlowto =
    aria "flowto"


{-| `aria-haspopup`
-}
ariaHaspopup : String -> Attribute msg
ariaHaspopup =
    aria "haspopup"


{-| `aria-hidden`
-}
ariaHidden : String -> Attribute msg
ariaHidden =
    aria "hidden"


{-| `aria-invalid`
-}
ariaInvalid : String -> Attribute msg
ariaInvalid =
    aria "invalid"


{-| `aria-keyshortcuts`
-}
ariaKeyshortcuts : String -> Attribute msg
ariaKeyshortcuts =
    aria "keyshortcuts"


{-| `aria-label`
-}
ariaLabel : String -> Attribute msg
ariaLabel =
    aria "label"


{-| `aria-labelledby`
-}
ariaLabelledby : String -> Attribute msg
ariaLabelledby =
    aria "labelledby"


{-| `aria-level`
-}
ariaLevel : String -> Attribute msg
ariaLevel =
    aria "level"


{-| `aria-live`
-}
ariaLive : String -> Attribute msg
ariaLive =
    aria "live"


{-| `aria-modal`
-}
ariaModal : String -> Attribute msg
ariaModal =
    aria "modal"


{-| `aria-multiline`
-}
ariaMultiline : String -> Attribute msg
ariaMultiline =
    aria "multiline"


{-| `aria-multiselectable`
-}
ariaMultiselectable : String -> Attribute msg
ariaMultiselectable =
    aria "multiselectable"


{-| `aria-orientation`
-}
ariaOrientation : String -> Attribute msg
ariaOrientation =
    aria "orientation"


{-| `aria-owns`
-}
ariaOwns : String -> Attribute msg
ariaOwns =
    aria "owns"


{-| `aria-placeholder`
-}
ariaPlaceholder : String -> Attribute msg
ariaPlaceholder =
    aria "placeholder"


{-| `aria-posinset`
-}
ariaPosinset : String -> Attribute msg
ariaPosinset =
    aria "posinset"


{-| `aria-pressed`
-}
ariaPressed : String -> Attribute msg
ariaPressed =
    aria "pressed"


{-| `aria-readonly`
-}
ariaReadonly : String -> Attribute msg
ariaReadonly =
    aria "readonly"


{-| `aria-relevant`
-}
ariaRelevant : String -> Attribute msg
ariaRelevant =
    aria "relevant"


{-| `aria-required`
-}
ariaRequired : String -> Attribute msg
ariaRequired =
    aria "required"


{-| `aria-roledescription`
-}
ariaRoledescription : String -> Attribute msg
ariaRoledescription =
    aria "roledescription"


{-| `aria-rowcount`
-}
ariaRowcount : String -> Attribute msg
ariaRowcount =
    aria "rowcount"


{-| `aria-rowindex`
-}
ariaRowindex : String -> Attribute msg
ariaRowindex =
    aria "rowindex"


{-| `aria-rowindextext`
-}
ariaRowindextext : String -> Attribute msg
ariaRowindextext =
    aria "rowindextext"


{-| `aria-rowspan`
-}
ariaRowspan : String -> Attribute msg
ariaRowspan =
    aria "rowspan"


{-| `aria-selected`
-}
ariaSelected : String -> Attribute msg
ariaSelected =
    aria "selected"


{-| `aria-setsize`
-}
ariaSetsize : String -> Attribute msg
ariaSetsize =
    aria "setsize"


{-| `aria-sort`
-}
ariaSort : String -> Attribute msg
ariaSort =
    aria "sort"


{-| `aria-valuemax`
-}
ariaValuemax : String -> Attribute msg
ariaValuemax =
    aria "valuemax"


{-| `aria-valuemin`
-}
ariaValuemin : String -> Attribute msg
ariaValuemin =
    aria "valuemin"


{-| `aria-valuenow`
-}
ariaValuenow : String -> Attribute msg
ariaValuenow =
    aria "valuenow"


{-| `aria-valuetext`
-}
ariaValuetext : String -> Attribute msg
ariaValuetext =
    aria "valuetext"


{-| Boolean attributes: present (with an empty value) when true, and a `false`
property when false, so the live DOM state is reset.
-}
booleanAttribute : String -> Bool -> Attribute msg
booleanAttribute attrName =
    booleanAttributeWith attrName attrName


{-| For boolean attributes whose DOM property is spelled differently, like
`readonly` and `readOnly`.
-}
booleanAttributeWith : String -> String -> Bool -> Attribute msg
booleanAttributeWith attrName propName on =
    if on then
        attribute attrName ""

    else
        property propName (Encode.bool False)


trueFalse : Bool -> String
trueFalse on =
    if on then
        "true"

    else
        "false"


onOff : Bool -> String
onOff on =
    if on then
        "on"

    else
        "off"
