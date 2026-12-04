module Jorn.Element exposing
    ( Element
    , element, namespaced, text, map
    , none, fragment
    , memo
    , advanced, Closing(..)
    , unsafeRawHtml
    , toString, toDocumentString, toReadableString
    )

{-| A pure Elm virtual DOM. Unlike `elm/html`, these values are ordinary data,
so they can be diffed anywhere: in the browser, or on a server streaming
patches to one.

    import Jorn.Attribute as Attribute
    import Jorn.Element as Element exposing (Element)
    import Jorn.Element.Html as Html
    import Jorn.Event as Event

    view : Model -> Element Msg
    view model =
        Html.main_ [ Attribute.class "inbox" ]
            [ Html.h1 [] [ Element.text "Inbox" ]
            , if List.isEmpty model.messages then
                Html.p [] [ Element.text "Nothing new." ]

              else
                Html.ul [] (List.map viewMessage model.messages)
            , Html.button [ Event.onClick Refresh ] [ Element.text "Refresh" ]
            ]

`Jorn.Element.Html`, `Jorn.Element.Svg` and `Jorn.Element.MathMl` have a
function for each element, `Jorn.Attribute` has the attributes, and
`Jorn.Event` the handlers.


# Types

@docs Element


# Primitives

@docs element, namespaced, text, map


# Nothing and groups

@docs none, fragment


# Skipping work

@docs memo


# Full control

@docs advanced, Closing


# Raw HTML

@docs unsafeRawHtml


# HTML strings

@docs toString, toDocumentString, toReadableString

-}

import Jorn.Attribute exposing (Attribute)
import Jorn.Internal.Html as Html
import Jorn.Internal.Vdom as Vdom
import Json.Encode as Encode exposing (Value)


{-| A node in the tree, producing messages of type `msg`.
-}
type alias Element msg =
    Vdom.Element msg


{-| An element with any tag name, for custom elements and anything else
`Jorn.Element.Html` doesn't have:

    Element.element "star-rating" [ Attribute.property "value" (Encode.int 4) ] []

A tag has to be a name every browser takes: an ASCII letter, then letters,
digits, `-`, `.`, `_` or non-ASCII characters. With any other tag, such as
one with a space, a quote or a `:` in it, the element and its children are
left out, as if it were `none`, in the page and in HTML alike.

-}
element : String -> List (Attribute msg) -> List (Element msg) -> Element msg
element tag attributes children =
    if Vdom.validTag "" tag then
        Vdom.Element "" tag Vdom.Normal attributes children

    else
        none


{-| An element in an XML namespace, such as SVG:

    Element.namespaced "http://www.w3.org/2000/svg" "circle" [ Attribute.attribute "r" "4" ] []

`Jorn.Element.Svg` and `Jorn.Element.MathMl` have a function for each of
their elements. The tag follows the same rule as `element`'s, and an element
can't be in the namespace for XML namespaces.

-}
namespaced : String -> String -> List (Attribute msg) -> List (Element msg) -> Element msg
namespaced namespace tag attributes children =
    if Vdom.validTag namespace tag then
        Vdom.Element namespace tag Vdom.Normal attributes children

    else
        none


{-| A text node. Its text is never read as HTML, so it's safe to show
anything, including what a user typed:

    Html.p [] [ Element.text ("Hello, " ++ model.name) ]

-}
text : String -> Element msg
text =
    Vdom.Text


{-| Transform the messages produced by a subtree, to put a view with
messages of its own inside another:

    Html.div [] [ Element.map GotPickerMsg (Picker.view model.picker) ]

This walks the subtree eagerly, so prefer mapping near the leaves. It stops
at a `memo`, which maps what it builds when it builds it.

-}
map : (a -> b) -> Element a -> Element b
map =
    Vdom.map


{-| Renders nothing, for when a view only sometimes shows something:

    if model.saving then
        spinner

    else
        Element.none

It leaves no node in the DOM and costs nothing in the diff. As the whole of a
view, it renders as an empty text node, since a view always has one root.

-}
none : Element msg
none =
    Vdom.Fragment []


{-| Group siblings without a wrapper element. The children take the
fragment's place in its parent, as if they had been written there directly:

    Html.ul []
        [ Html.li [] [ Element.text "First" ]
        , Element.fragment (List.map viewItem items)
        , Html.li [] [ Element.text "Last" ]
        ]

Fragments can nest, and can grow or shrink between renders.

A view always has one root, so a fragment as the whole of a view needs a
stand-in. With no children it renders as an empty text node, and otherwise its
children are wrapped in a `jorn-fragment` element styled `display: contents`,
which leaves layout as if it weren't there. A `Navigation.application`'s body
is a fragment like that. It's wrapped even with one child, so a second one
coming and going doesn't replace the first, with what the user typed in it.

-}
fragment : List (Element msg) -> Element msg
fragment =
    Vdom.Fragment


{-| Part of a view that's only built again when what it depends on changes:

    viewTodo : Todo -> Element Msg
    viewTodo todo =
        Element.memo
            [ Encode.int todo.id, Encode.string todo.title, Encode.bool todo.done ]
            (\() -> Html.li [] [ ... ])

While the dependencies are the same as last time, Jorn doesn't call the
function and doesn't diff what it built, so the subtree costs nothing however
big it is. When they change, Jorn builds it once and diffs it like any other
subtree. On a list where one item changes, only that item is built.

The dependencies are JSON values, compared by their encoding, since Elm can't
compare values of different types in one list. Encoders you already have
work: `Element.memo [ encodeTodos model.todos ] ...`. They're encoded each
time the view runs, so a memo pays off when its subtree costs more to build
than its dependencies cost to encode.

The function should only use what's in the dependencies. Anything else it
uses, like another part of the model, stays as it was the last time it was
built, and so do its handlers and any `map` around the memo. Only the
dependencies are compared, so two memos in the same place with the same
dependencies count as the same one.

A memo changes nothing on the wire. It stands for one node: if the function
gives a fragment, the fragment is wrapped the way it would be as a whole view
(see `fragment`). `map` over a memo doesn't walk it: the mapping happens when
it's built.

-}
memo : List Value -> (() -> Element msg) -> Element msg
memo dependencies view =
    Vdom.Memo (Encode.encode 0 (Encode.list identity dependencies)) view


{-| An element with full control over how it's built: its namespace (`""`
for HTML), its tag, and how its tags are written when rendered as HTML.

    Element.advanced { namespace = "", tag = "br", closing = Element.Void } [] []

The tag and namespace follow the same rules as `namespaced`'s.

-}
advanced : { namespace : String, tag : String, closing : Closing } -> List (Attribute msg) -> List (Element msg) -> Element msg
advanced options attributes children =
    if Vdom.validTag options.namespace options.tag then
        Vdom.Element options.namespace options.tag (toClosing options.closing) attributes children

    else
        none


{-| An element whose content is a string of HTML, set as its `innerHTML`.
For content that arrives as HTML, like rendered Markdown:

    Element.unsafeRawHtml "" "article" [ Attribute.class "post" ] post.html

The arguments are the namespace (`""` for HTML), the tag, the element's own
attributes, and the HTML inside it. The tag and namespace follow the same
rules as `namespaced`'s.

**The HTML is not escaped or checked.** Whatever it contains goes into the
page, including attributes like `onerror` that run JavaScript. Only pass HTML
you trust or have sanitized, never text a user typed.

The element's own attributes and handlers work as usual, and events from
inside the content bubble up to them. The content itself is opaque to Jorn: it
has no handlers of its own, and when the HTML changes, it's replaced as a whole.

-}
unsafeRawHtml : String -> String -> List (Attribute msg) -> String -> Element msg
unsafeRawHtml namespace tag attributes html =
    if Vdom.validTag namespace tag then
        Vdom.Raw namespace tag attributes html

    else
        none


{-| A view as HTML, written the way the browser's `innerHTML` writes the
mounted view, so a page can show it before any script runs.

    Element.toString (Html.p [ Attribute.class "note" ] [ Element.text "1 < 2" ])
    --> "<p class=\"note\">1 &lt; 2</p>"

Text and attribute values are escaped, and void elements like `br` have no
closing tag. A fragment as the whole of a view renders the way it mounts (see
`fragment`).

Handlers don't appear, and neither do properties, which HTML can't express,
except `defaultValue`, `defaultChecked` and `defaultSelected`, which the
browser reflects into the `value`, `checked` and `selected` attributes.
Attributes that would run JavaScript are left out or emptied, as on the page
(see `Jorn.Attribute`). A
`textarea`'s `value` is written as its content, where HTML keeps it, rather
than as an attribute.

Text inside an HTML `script` or `style` isn't escaped, since the browser
reads it as it is; any `</` in it is written `<\/` so it can't close the
element early, and any `<!--` in a script is written `\u003C!--` so it can't
hide the rest of the page. Both mean the same in a JavaScript string or JSON.
A newline at the start of a `pre` or `textarea` gets another in front of it,
since the browser drops the first. Raw HTML from `unsafeRawHtml` is written
as it is. A tag or attribute name the browser would refuse, such as one with a
space or a quote in it, is left out.

-}
toString : Element msg -> String
toString =
    Html.toString


{-| `toString` with `<!doctype html>` in front, for a whole page:

    Element.toDocumentString
        (Html.html []
            [ Html.head [] [ Html.title [] [ Element.text "Jorn" ] ]
            , Html.body [] [ Element.text "Hello" ]
            ]
        )
    --> "<!doctype html><html><head><title>Jorn</title></head><body>Hello</body></html>"

-}
toDocumentString : Element msg -> String
toDocumentString =
    Html.toDocumentString


{-| `toString`, with one node per line and children indented under their
parent, for tests and debugging. An element that's empty, or holds only a
line of text, stays on one line:

    Html.ul []
        [ Html.li [] [ Element.text "One" ]
        , Html.li [] [ Element.text "Two" ]
        ]
        |> Element.toReadableString

    --> "<ul>\n  <li>One</li>\n  <li>Two</li>\n</ul>"

The indentation adds whitespace between nodes, so the result isn't the same
HTML. Use `toString` for pages.

-}
toReadableString : Element msg -> String
toReadableString =
    Html.toReadableString


{-| How an element's tags are written as HTML. Only rendering to a string is
affected: the DOM and the patches are the same for all three.

  - `Normal`: an opening and a closing tag, `<div></div>`.
  - `Void`: an opening tag only, `<br>`, for elements that never have
    children.
  - `SelfClosing`: XML style, `<path />`, for SVG and MathML elements with no
    children.

-}
type Closing
    = Normal
    | Void
    | SelfClosing


toClosing : Closing -> Vdom.Closing
toClosing closing =
    case closing of
        Normal ->
            Vdom.Normal

        Void ->
            Vdom.Void

        SelfClosing ->
            Vdom.SelfClosing
