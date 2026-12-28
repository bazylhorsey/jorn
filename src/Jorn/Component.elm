module Jorn.Component exposing
    ( Option
    , onAttributeChange, onPropertyChange
    , onConnect, onDisconnect, onAdopt
    , openShadowRoot, adoptStyles, delegatesFocus
    , formAssociated, onFormAutofill, onFormReset, onFormRestore, onFormDisabled
    , setFormValue, clearFormValue, setPseudoState, removePseudoState
    , defaultSlot, namedSlot, slot
    , part, parts, exportparts
    , prerender
    )

{-| Options, view helpers and effects for components made with
`Jorn.component`: apps packaged as custom elements.

A component is a whole app with its own model, so the page talks to it the
way it talks to any element. Attributes and properties go in, and become
messages through `onAttributeChange` and `onPropertyChange`. Events come out,
from `Effect.event`. Values shared by everything inside an element, like a
theme, go down as contexts (see `Effect.provide` and `Effect.subscribe`).

    options : List (Component.Option Msg)
    options =
        [ Component.onAttributeChange "label" (Decode.map LabelChanged Decode.string)
        , Component.onPropertyChange "items" (Decode.map ItemsChanged (Decode.list itemDecoder))
        , Component.onConnect Connected
        ]


# Options

@docs Option


# Attributes and properties

@docs onAttributeChange, onPropertyChange


# Lifecycle

@docs onConnect, onDisconnect, onAdopt


# Shadow DOM

A component's view goes in its element's shadow root, so its own styles don't
leak out. The page's styles would stop there too, so the shadow root gets a
copy of the page's stylesheets, unless `adoptStyles` says not to. These change
how the shadow root is made.

@docs openShadowRoot, adoptStyles, delegatesFocus


# Forms

A component can take part in a form like an `<input>`: its value goes with
the form under its `name` attribute, it resets with the form, and the browser
can restore and autofill it.

@docs formAssociated, onFormAutofill, onFormReset, onFormRestore, onFormDisabled
@docs setFormValue, clearFormValue, setPseudoState, removePseudoState


# Slots

What the page puts inside a component's element shows where its view has a
slot.

@docs defaultSlot, namedSlot, slot


# Parts

Parts are elements in a component's view that the page's CSS can style from
outside, with `::part`:

    /* the page */
    my-counter::part(button) { color: red; }

@docs part, parts, exportparts


# Rendering ahead

@docs prerender

-}

import Jorn.Attribute as Attribute exposing (Attribute)
import Jorn.Effect exposing (Effect)
import Jorn.Element as Element exposing (Element)
import Jorn.Element.Html as Html
import Jorn.Internal.Component as Internal exposing (Option(..))
import Jorn.Internal.Effect
import Jorn.Internal.Vdom as Vdom
import Json.Decode as Decode exposing (Decoder)
import Json.Encode as Encode


{-| Something a component listens for, or how its element is made. Give
them to `Jorn.component` as its `options`. Where two say different things,
the later one wins.
-}
type alias Option msg =
    Internal.Option msg


{-| Turn changes to an attribute of the component's element into messages.
The decoder gets the attribute's value, a string, or `null` when the
attribute is removed. It also gets the value the element starts with, before
any other message. A value the decoder fails on is ignored.

    Component.onAttributeChange "count"
        (Decode.string
            |> Decode.andThen
                (\value ->
                    case String.toInt value of
                        Just count ->
                            Decode.succeed (CountChanged count)

                        Nothing ->
                            Decode.fail "not a number"
                )
        )

A boolean attribute is there or not, so read it with `Decode.nullable`:

    Component.onAttributeChange "disabled"
        (Decode.map (\value -> DisabledChanged (value /= Nothing)) (Decode.nullable Decode.string))

Attribute names are case-insensitive, as in HTML.

-}
onAttributeChange : String -> Decoder msg -> Option msg
onAttributeChange name decoder =
    OnAttributeChange (String.toLower name) decoder


{-| Turn values set on a property of the component's element into messages,
like `element.items = [...]` in JavaScript, or `Attribute.property` in a
Jorn view. Properties take any value, not only strings, so they're the way
to pass lists and records. `undefined` reaches the decoder as `null`.

    Component.onPropertyChange "items" (Decode.map ItemsChanged (Decode.list itemDecoder))

Reading the property gives back what was last set. In server mode the value
goes to the server as JSON.

-}
onPropertyChange : String -> Decoder msg -> Option msg
onPropertyChange name decoder =
    OnPropertyChange name decoder


{-| A message for when the component's element is added to the page, and
again each time it's added back after being taken out. On a server, when a
page connects or reconnects to the component's session.

    Component.onConnect Connected

-}
onConnect : msg -> Option msg
onConnect =
    OnConnect


{-| A message for when the component's element is taken out of the page.
It keeps running and can be added back, so this is the time to stop
subscriptions it doesn't need while it's out. On a server, when the page's
connection drops.

    options =
        [ Component.onConnect Connected, Component.onDisconnect Disconnected ]

    subscriptions model =
        if model.connected then
            Time.every 1000 Tick

        else
            Sub.none

-}
onDisconnect : msg -> Option msg
onDisconnect =
    OnDisconnect


{-| A message for when the component's element moves to another document,
like the document of an `<iframe>`.
-}
onAdopt : msg -> Option msg
onAdopt =
    OnAdopt


{-| Whether the page's JavaScript can reach into the component's shadow root,
through `element.shadowRoot`. It can by default.
-}
openShadowRoot : Bool -> Option msg
openShadowRoot =
    OpenShadowRoot


{-| Whether the component's shadow root gets the page's stylesheets, so the
page's CSS styles the component's view too. It does by default, and keeps
them when the element moves to another document. A stylesheet from another
site can only be read, and so adopted, when its `<link>` has a `crossorigin`
attribute and the site allows it. Fonts the page loads work either way.
-}
adoptStyles : Bool -> Option msg
adoptStyles =
    AdoptStyles


{-| Whether focusing the component's element focuses the first thing in its
view that can take focus, and clicking anything in the view that can't
focuses that. It doesn't by default.
-}
delegatesFocus : Bool -> Option msg
delegatesFocus =
    DelegatesFocus


{-| Make the component's element take part in forms. Its value, set with
`setFormValue`, goes with the form under the element's `name` attribute,
and it's disabled when a `<fieldset>` around it is.

    options : List (Component.Option Msg)
    options =
        [ Component.formAssociated
        , Component.onFormReset Reset
        , Component.onFormRestore Restore
        ]

-}
formAssociated : Option msg
formAssociated =
    FormAssociated


{-| A message for when the browser fills the component in for the user, with
the value it fills in. Only for a component that's `formAssociated`.
-}
onFormAutofill : (String -> msg) -> Option msg
onFormAutofill =
    OnFormAutofill


{-| A message for when the component's form is reset. Only for a component
that's `formAssociated`.
-}
onFormReset : msg -> Option msg
onFormReset =
    OnFormReset


{-| A message for when the browser gives the component back the value it had,
like when the user goes back to the page. Only for a component that's
`formAssociated`.
-}
onFormRestore : (String -> msg) -> Option msg
onFormRestore =
    OnFormRestore


{-| A message for when the component is disabled or enabled, by its own
`disabled` attribute or by a `<fieldset>` around it. Only for a component
that's `formAssociated`: any other can listen for the attribute with
`onAttributeChange`.
-}
onFormDisabled : (Bool -> msg) -> Option msg
onFormDisabled =
    OnFormDisabled


{-| Set the value the component's element sends with its form. Only for a
component that's `formAssociated`.

    Picked color ->
        ( { model | color = Just color }, Component.setFormValue color )

-}
setFormValue : String -> Effect msg
setFormValue value =
    instruction "form-value" [ ( "value", Encode.string value ) ]


{-| Send nothing with the form, like an empty `<input>` that isn't required:

    Cleared ->
        ( { model | color = Nothing }, Component.clearFormValue )

-}
clearFormValue : Effect msg
clearFormValue =
    instruction "form-value" [ ( "value", Encode.null ) ]


{-| Turn on a custom state of the component's element, which the page's CSS
can match with `:state()`, like a built-in element's `:checked`:

    -- Elm
    Component.setPseudoState "on"

    /* CSS */
    my-switch:state(on) { background: green; }

In server mode the state is the `<jorn-server-component>`'s.

-}
setPseudoState : String -> Effect msg
setPseudoState name =
    instruction "state" [ ( "name", Encode.string name ), ( "on", Encode.bool True ) ]


{-| Turn off a custom state:

    Component.removePseudoState "loading"

-}
removePseudoState : String -> Effect msg
removePseudoState name =
    instruction "state" [ ( "name", Encode.string name ), ( "on", Encode.bool False ) ]


instruction : String -> List ( String, Encode.Value ) -> Effect msg
instruction kind fields =
    Jorn.Internal.Effect.Effect [ Jorn.Internal.Effect.Client (Encode.object (( "effect", Encode.string kind ) :: fields)) ]


{-| Where the children of the component's element go that aren't assigned to
a named slot. What's in the list shows when there are none.

    view model =
        Html.article []
            [ Component.namedSlot "title" [] [ Element.text "Untitled" ]
            , Component.defaultSlot [] []
            ]

-}
defaultSlot : List (Attribute msg) -> List (Element msg) -> Element msg
defaultSlot =
    Html.slot


{-| Where the children of the component's element go that have this name in
their `slot` attribute. What's in the list shows when there are none.

    Html.header [] [ Component.namedSlot "title" [] [ Element.text "Untitled" ] ]

The page fills it like this:

    <my-card><h2 slot="title">Hello</h2></my-card>

-}
namedSlot : String -> List (Attribute msg) -> List (Element msg) -> Element msg
namedSlot name attributes =
    Html.slot (Attribute.name name :: attributes)


{-| Put a child of a component's element in the component's slot of this
name:

    Element.element "my-card"
        []
        [ Html.h2 [ Component.slot "title" ] [ Element.text "Hello" ] ]

-}
slot : String -> Attribute msg
slot =
    Attribute.attribute "slot"


{-| Name an element of the component's view as a part the page can style:

    Html.button [ Component.part "button" ] [ Element.text model.label ]

The page's CSS then reaches it as `my-counter::part(button)`.

-}
part : String -> Attribute msg
part =
    Attribute.attribute "part"


{-| Several parts at once, each only when its `Bool` is `True`, like
`Attribute.classes`:

    Component.parts [ ( "tab", True ), ( "selected", model.selected == index ) ]

-}
parts : List ( String, Bool ) -> Attribute msg
parts names =
    Attribute.attribute "part"
        (String.join " "
            (List.filterMap
                (\( name, on ) ->
                    if on then
                        Just name

                    else
                        Nothing
                )
                names
            )
        )


{-| Pass the parts of a component inside this one on to the page, so its CSS
can style those too. Each is a part's name, or a name and the name to pass it
on as, like `"label: inner-label"`.

    Element.element "my-button" [ Component.exportparts [ "label: button-label" ] ] []

-}
exportparts : List String -> Attribute msg
exportparts names =
    Attribute.attribute "exportparts" (String.join ", " names)


{-| The component's element with its first view already in its shadow root,
for HTML from `Element.toString`, `Jorn.Static` or `render` on a server. The
browser shows it before any JavaScript runs, with a declarative shadow root,
and when the element starts, the component takes over that view instead of
building it again.

    Component.prerender Counter.component "my-counter" [ Attribute.attribute "count" "5" ] []

It takes the record you give `Jorn.component`, or any record with the same
`init`, `update`, `view` and `options`. The view is `init`'s, after `update`
has the messages the attributes and properties you give it turn into, as the
element would send them. Effects don't run.

-}
prerender :
    { a
        | init : ( model, Effect msg )
        , update : msg -> model -> ( model, Effect msg )
        , view : model -> Element msg
        , options : List (Option msg)
    }
    -> String
    -> List (Attribute parent)
    -> List (Element parent)
    -> Element parent
prerender config tag attributes children =
    let
        component =
            Internal.configure config.options

        given attribute =
            case attribute of
                Vdom.Attr name value ->
                    Maybe.map (\decoder -> ( Encode.string value, decoder )) (Internal.attributeDecoder name component)

                Vdom.Prop name value ->
                    Maybe.map (\decoder -> ( value, decoder )) (Internal.propertyDecoder name component)

                _ ->
                    Nothing

        apply ( value, decoder ) before =
            case Decode.decodeValue decoder value of
                Ok msg ->
                    Tuple.first (config.update msg before)

                Err _ ->
                    before

        model =
            List.foldl apply (Tuple.first config.init) (List.filterMap given attributes)

        mode =
            if component.openShadowRoot then
                "open"

            else
                "closed"

        shadowRoot =
            Element.unsafeRawHtml ""
                "template"
                (Attribute.shadowrootmode mode
                    :: (if component.delegatesFocus then
                            [ Attribute.shadowrootdelegatesfocus True ]

                        else
                            []
                       )
                )
                (Element.toString (config.view model))
    in
    Element.element tag attributes (shadowRoot :: children)
