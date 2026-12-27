module Jorn.Event exposing
    ( on, custom, Options, Listener
    , advanced, Handler
    , onClick, onDoubleClick, onInput, onCheck, onSubmit, onSubmitFields
    , onMouseDown, onMouseUp, onMouseEnter, onMouseLeave, onMouseOver, onMouseOut
    , onKeydown, onKeyup, onKeypress
    , onChange, onFocus, onBlur
    , preventDefault, stopPropagation
    , debounce, throttle
    , Decoder, field, succeed, map, map2, map3, map4, map5, andMap, filterMap, oneOf
    , targetValue, targetChecked, key, formFields
    )

{-| Event handlers.

Options are static: the client must decide whether to call `preventDefault`
the moment the event fires, without waiting on a server. To decide
`preventDefault` and `stopPropagation` for each event instead, in client mode,
see `advanced`.

An option wraps the handler it applies to:

    Html.button [ Event.onClick Save ] [...]

    Html.button [ Event.stopPropagation (Event.onClick Save) ] [...]

Options on one handler merge, so an option set twice asks for both things. An
option only takes a handler (see `Listener`), so one put around anything else
doesn't compile.


# Handlers

@docs on, custom, Options, Listener


# Deciding per event

@docs advanced, Handler


# Common events

@docs onClick, onDoubleClick, onInput, onCheck, onSubmit, onSubmitFields


# Mouse

@docs onMouseDown, onMouseUp, onMouseEnter, onMouseLeave, onMouseOver, onMouseOut


# Keyboard

Keyboard handlers get the event's `key`, like `"Enter"`, `"a"` or
`"ArrowUp"`.

@docs onKeydown, onKeyup, onKeypress


# Forms and focus

@docs onChange, onFocus, onBlur


# Options

@docs preventDefault, stopPropagation


# Rate limits

These run in the page, before anything is sent, so a fast typist doesn't send
every keystroke to a server. `preventDefault` and `stopPropagation` still apply
to every event, including the ones that are dropped. Both take milliseconds.

    Html.input [ Event.debounce 300 (Event.onInput Search) ]

On one handler together, `throttle` caps how long `debounce` can hold events
back: the last event is sent once the user pauses, and at least once per
`throttle` while they don't.

@docs debounce, throttle


# Decoders

A handler of your own reads the event with a `Decoder`, which knows the names of
the fields it reads. A program on a server gets those fields and no others, so
the same handler works in the page and on a server.

@docs Decoder, field, succeed, map, map2, map3, map4, map5, andMap, filterMap, oneOf


# Common fields

@docs targetValue, targetChecked, key, formFields

-}

import Jorn.Attribute exposing (Attr)
import Jorn.Internal.Vdom as Vdom
import Json.Decode as Decode


{-| How the client should treat an event before handing it to Elm: options
from below, one or several joined with `<<`, as `custom` takes them.
-}
type alias Options msg =
    Listener msg -> Listener msg


{-| A handler, as an option takes it. Every handler this module makes is an
`Attr` of any kind, so it's a `Listener` where an option wants one, and an
`Attribute` in an element's list. Nothing else is a `Listener`, so an option
can't be put around something else by mistake:

    Html.input [ Event.debounce 300 (Event.onInput Search) ]

    Html.input [ Event.debounce 300 (Attribute.class "search") ] -- doesn't compile

A function of your own that makes a handler can keep its kind open in its
type, so options can wrap what it makes too:

    onEnter : msg -> Attr listener msg
    onEnter msg =
        Event.on "keydown"
            (Event.filterMap
                (\key ->
                    if key == "Enter" then
                        Just msg

                    else
                        Nothing
                )
                Event.key
            )

If its type says `Attribute msg` instead, what it makes still goes in an
element's list, but an option can't wrap it.

To use an option only sometimes, choose between the handler with it and the
handler without it. Choosing between the option and `identity` would make
the handler a `Listener`, which an element's list doesn't take:

    if model.live then
        Event.onInput Search

    else
        Event.debounce 300 (Event.onInput Search)

-}
type alias Listener msg =
    Attr Never msg


{-| Handle any event, with a decoder for the fields you want of it:

    Event.on "dragstart" (Event.succeed DragStarted)

    Event.on "pointermove"
        (Event.map2 Moved
            (Event.field "clientX" Decode.float)
            (Event.field "clientY" Decode.float)
        )

When the decoder can't read an event, no message is sent, and the console, or a
server's log, says why. To leave some events alone on purpose, use `filterMap`.

-}
on : String -> Decoder msg -> Attr listener msg
on name (Decoder paths decoder) =
    including paths (Vdom.On name (Decode.map Vdom.handler decoder))


{-| Have the page send a server these fields of the event.
-}
including : List String -> Vdom.Attribute listener msg -> Attr listener msg
including paths handler =
    if List.isEmpty paths then
        handler

    else
        Vdom.Options { defaultOptions | include = paths } handler


{-| Handle an event with options, one or several joined with `<<`. This
opens a menu of your own where the browser would open its own:

    Event.custom "contextmenu"
        (Event.preventDefault << Event.stopPropagation)
        (Event.map2 OpenMenu
            (Event.field "clientX" Decode.float)
            (Event.field "clientY" Decode.float)
        )

It's the same as putting the options around `on`.

-}
custom : String -> Options msg -> Decoder msg -> Attr listener msg
custom name options decoder =
    Vdom.retag (options (on name decoder))


{-| Handle an event whose decoder decides, for each event, whether to call
`preventDefault` and `stopPropagation`. For example, keep Enter from
submitting a form but let every other key type as usual:

    Event.advanced "keydown"
        (Event.map
            (\key ->
                { message = KeyPressed key
                , preventDefault = key == "Enter"
                , stopPropagation = False
                }
            )
            Event.key
        )

If the decoder fails, nothing is prevented or stopped. Options still apply
on top, so `Event.preventDefault (Event.advanced ...)` prevents every event
whatever the decoder says. With `debounce` or `throttle`, the decoder still
decides for every event, including the ones that are held back or dropped.

This needs the program in the same page as the event, so it's for client
mode. In server mode the program's answer would arrive after the browser has
already acted on the event, so the page doesn't ask: only the options apply,
and the message still arrives.

-}
advanced : String -> Decoder (Handler msg) -> Attr listener msg
advanced name (Decoder paths decoder) =
    Vdom.Options { defaultOptions | advanced = True, include = paths } (Vdom.On name decoder)


{-| What a handler made with `advanced` makes of one event: the message, and
whether to call `preventDefault` and `stopPropagation` on it.
-}
type alias Handler msg =
    { message : msg
    , preventDefault : Bool
    , stopPropagation : Bool
    }


{-| Fires on `click`:

    Html.button [ Event.onClick Save ] [ Element.text "Save" ]

-}
onClick : msg -> Attr listener msg
onClick msg =
    on "click" (succeed msg)


{-| Fires on `dblclick`.
-}
onDoubleClick : msg -> Attr listener msg
onDoubleClick msg =
    on "dblclick" (succeed msg)


{-| Fires on `input`, each time a control's value changes, with the new
value.

    Html.input [ Attribute.value model.name, Event.onInput Rename ]

-}
onInput : (String -> msg) -> Attr listener msg
onInput tagger =
    on "input" (map tagger targetValue)


{-| Fires on `change`, with whether a checkbox or radio button is now
checked.

    Html.input [ Attribute.type_ "checkbox", Attribute.checked todo.done, Event.onCheck (SetDone todo.id) ]

-}
onCheck : (Bool -> msg) -> Attr listener msg
onCheck tagger =
    on "change" (map tagger targetChecked)


{-| Fires when a form is submitted, by its button or by Enter in one of its
fields. Prevents the browser's default form submission.

    Html.form [ Event.onSubmit Save ]
        [ Html.input [ Attribute.value model.title, Event.onInput Retitle ]
        , Html.button [] [ Element.text "Save" ]
        ]

To get the form's fields with the submission instead, see `onSubmitFields`.

-}
onSubmit : msg -> Attr listener msg
onSubmit msg =
    custom "submit" preventDefault (succeed msg)


{-| Handle a form's submission with its fields, so you don't need an
`onInput` on every field:

    Html.form [ Event.onSubmitFields SignUp ]
        [ Html.input [ Attribute.name "email" ]
        , Html.button [ Attribute.name "plan", Attribute.value "pro" ] [ Element.text "Go pro" ]
        ]

`SignUp` gets the fields as `( name, value )` pairs, in the order the
browser would submit them: `[ ( "email", "..." ), ( "plan", "pro" ) ]`. Like
a real submission, it leaves out fields without a name, disabled fields and
unchecked boxes, and includes the button that submitted the form. File inputs
are left out, since their contents can't be sent as text.

Prevents the browser's default form submission. The page collects the fields,
so this works the same for a server component, which can't read the form
itself.

-}
onSubmitFields : (List ( String, String ) -> msg) -> Attr listener msg
onSubmitFields tagger =
    custom "submit" preventDefault (map tagger formFields)


{-| Fires on `mousedown`, when a mouse button is pressed over the element.
-}
onMouseDown : msg -> Attr listener msg
onMouseDown msg =
    on "mousedown" (succeed msg)


{-| Fires on `mouseup`, when a mouse button is released over the element.
-}
onMouseUp : msg -> Attr listener msg
onMouseUp msg =
    on "mouseup" (succeed msg)


{-| Fires when the pointer moves onto the element. Unlike `onMouseOver`, it
doesn't fire again for the element's children.
-}
onMouseEnter : msg -> Attr listener msg
onMouseEnter msg =
    on "mouseenter" (succeed msg)


{-| Fires when the pointer leaves the element. Unlike `onMouseOut`, it doesn't
fire for the element's children.
-}
onMouseLeave : msg -> Attr listener msg
onMouseLeave msg =
    on "mouseleave" (succeed msg)


{-| Fires on `mouseover`, when the pointer moves onto the element or one of
its children.
-}
onMouseOver : msg -> Attr listener msg
onMouseOver msg =
    on "mouseover" (succeed msg)


{-| Fires on `mouseout`, when the pointer leaves the element or one of its
children.
-}
onMouseOut : msg -> Attr listener msg
onMouseOut msg =
    on "mouseout" (succeed msg)


{-| Fires on `keydown`, with the key that was pressed.

    Html.input [ Event.onKeydown KeyPressed ]

-}
onKeydown : (String -> msg) -> Attr listener msg
onKeydown =
    keyHandler "keydown"


{-| Fires on `keyup`, with the key that was released.
-}
onKeyup : (String -> msg) -> Attr listener msg
onKeyup =
    keyHandler "keyup"


{-| Fires on `keypress`, which browsers have deprecated: prefer `onKeydown`.
-}
onKeypress : (String -> msg) -> Attr listener msg
onKeypress =
    keyHandler "keypress"


keyHandler : String -> (String -> msg) -> Attr listener msg
keyHandler name tagger =
    on name (map tagger key)


{-| Fires when a control's value is committed, for example when a text field
loses focus or a `select` changes.

    Html.select [ Event.onChange SortBy ] (List.map viewSortOption sortOptions)

-}
onChange : (String -> msg) -> Attr listener msg
onChange tagger =
    on "change" (map tagger targetValue)


{-| Fires on `focus`, when the element gets focus. It doesn't bubble, so it
only fires for the element itself: for focus anywhere inside it, use
`Event.on "focusin"`.
-}
onFocus : msg -> Attr listener msg
onFocus msg =
    on "focus" (succeed msg)


{-| Fires on `blur`, when the element loses focus. It doesn't bubble, so it
only fires for the element itself: for anything inside it, use
`Event.on "focusout"`.
-}
onBlur : msg -> Attr listener msg
onBlur msg =
    on "blur" (succeed msg)


{-| Call `preventDefault` on the event before it reaches Elm, so the browser
doesn't do what it would have done, like following a link:

    Html.a [ Attribute.href "/more", Event.preventDefault (Event.onClick ShowMore) ]
        [ Element.text "More" ]

-}
preventDefault : Listener msg -> Attr listener msg
preventDefault handler =
    Vdom.Options { defaultOptions | preventDefault = True } (Vdom.retag handler)


{-| Stop the event from bubbling past the element, so handlers on the
elements around it don't hear it:

    Html.li [ Event.onClick (Open item.id) ]
        [ Element.text item.name
        , Html.button [ Event.stopPropagation (Event.onClick (Delete item.id)) ]
            [ Element.text "Delete" ]
        ]

-}
stopPropagation : Listener msg -> Attr listener msg
stopPropagation handler =
    Vdom.Options { defaultOptions | stopPropagation = True } (Vdom.retag handler)


{-| Wait until the events stop for this many milliseconds, then send only the
last one. For search fields and anything else where only the final value
matters:

    Html.input [ Event.debounce 300 (Event.onInput Search) ]

-}
debounce : Int -> Listener msg -> Attr listener msg
debounce milliseconds handler =
    Vdom.Options { defaultOptions | debounce = milliseconds } (Vdom.retag handler)


{-| Send at most one event per this many milliseconds. The first goes
straight away, and the latest of the ones that arrive in between goes at the
end of the interval, so the last one is never lost. For scrolling, dragging
and other streams of events:

    Html.div [ Event.throttle 50 (Event.on "pointermove" pointerMoved) ]
        [ canvas ]

-}
throttle : Int -> Listener msg -> Attr listener msg
throttle milliseconds handler =
    Vdom.Options { defaultOptions | throttle = milliseconds } (Vdom.retag handler)


defaultOptions : Vdom.EventOptions
defaultOptions =
    Vdom.defaultOptions



-- DECODERS


{-| Reads fields of an event, and knows which ones. The page looks the names up
when it draws the handler, and sends a program on a server just those fields.

It's made with `field`, and put together with `map` and the others here, much
like a decoder from `Json.Decode`. There's no `andThen`, because which fields to
read can't depend on the event: the page has to know them before one fires. To
ignore some events, use `filterMap`, and to choose between fields, read both.

-}
type Decoder a
    = Decoder (List String) (Decode.Decoder a)


{-| Read one field of the event, with a JSON decoder for what's in it. A dotted
path goes into objects and lists:

    Event.field "offsetX" Decode.float

    Event.field "target.dataset.id" Decode.string

    Event.field "touches.0.clientX" Decode.float

An event from a component of your own has its value in `detail`, and the JSON
decoder reads all of it:

    Event.on "message-sent"
        (Event.map MessageSent
            (Event.field "detail" (Decode.field "text" Decode.string))
        )

Put the whole path in the name when a field is part of the page, like an
element. `Event.field "target" (Decode.field "value" Decode.string)` works for
an app in the page, but an element has no JSON to send a server. `start` with
`strict: true` gives handlers in the page what a server would get, to find one
like that.

-}
field : String -> Decode.Decoder a -> Decoder a
field path decoder =
    Decoder [ path ] (Decode.at (String.split "." path) decoder)


{-| Read nothing, for a message that doesn't need anything of the event:

    Event.on "dragstart" (Event.succeed DragStarted)

-}
succeed : a -> Decoder a
succeed value =
    Decoder [] (Decode.succeed value)


{-| Change what a decoder gives, like into a message:

    Event.on "keydown" (Event.map KeyPressed Event.key)

-}
map : (a -> b) -> Decoder a -> Decoder b
map function (Decoder paths decoder) =
    Decoder paths (Decode.map function decoder)


{-| Read two things of the event:

    Event.on "click"
        (Event.map2 Clicked
            (Event.field "offsetX" Decode.float)
            (Event.field "offsetY" Decode.float)
        )

-}
map2 : (a -> b -> c) -> Decoder a -> Decoder b -> Decoder c
map2 function (Decoder pathsA a) (Decoder pathsB b) =
    Decoder (pathsA ++ pathsB) (Decode.map2 function a b)


{-| Read three things of the event.
-}
map3 : (a -> b -> c -> d) -> Decoder a -> Decoder b -> Decoder c -> Decoder d
map3 function a b c =
    map2 (<|) (map2 function a b) c


{-| Read four things of the event.
-}
map4 : (a -> b -> c -> d -> e) -> Decoder a -> Decoder b -> Decoder c -> Decoder d -> Decoder e
map4 function a b c d =
    map2 (<|) (map3 function a b c) d


{-| Read five things of the event. For more, use `andMap`.
-}
map5 : (a -> b -> c -> d -> e -> f) -> Decoder a -> Decoder b -> Decoder c -> Decoder d -> Decoder e -> Decoder f
map5 function a b c d e =
    map2 (<|) (map4 function a b c d) e


{-| Read one thing more, for as many as you need:

    Event.succeed Drag
        |> Event.andMap (Event.field "clientX" Decode.float)
        |> Event.andMap (Event.field "clientY" Decode.float)
        |> Event.andMap (Event.field "shiftKey" Decode.bool)

-}
andMap : Decoder a -> Decoder (a -> b) -> Decoder b
andMap value function =
    map2 (<|) function value


{-| Keep some events and ignore the rest, which send no message:

    onEnter : msg -> Attribute msg
    onEnter msg =
        Event.on "keydown"
            (Event.filterMap
                (\key ->
                    if key == "Enter" then
                        Just msg

                    else
                        Nothing
                )
                Event.key
            )

-}
filterMap : (a -> Maybe b) -> Decoder a -> Decoder b
filterMap function (Decoder paths decoder) =
    Decoder paths
        (Decode.andThen
            (\value ->
                case function value of
                    Just kept ->
                        Decode.succeed kept

                    Nothing ->
                        Decode.fail Vdom.ignored
            )
            decoder
        )


{-| The first of these that works, for a field that isn't always there. The page
sends the fields of all of them.

    Event.oneOf
        [ Event.map Just (Event.field "relatedTarget.id" Decode.string)
        , Event.succeed Nothing
        ]

-}
oneOf : List (Decoder a) -> Decoder a
oneOf decoders =
    Decoder (List.concatMap (\(Decoder paths _) -> paths) decoders)
        (Decode.oneOf (List.map (\(Decoder _ decoder) -> decoder) decoders))


{-| The `value` of the element the event came from, as `onInput` and
`onChange` read it:

    Event.on "focusout" (Event.map Committed Event.targetValue)

-}
targetValue : Decoder String
targetValue =
    field "target.value" Decode.string


{-| Whether the element the event came from is checked, as `onCheck` reads it.
-}
targetChecked : Decoder Bool
targetChecked =
    field "target.checked" Decode.bool


{-| The `key` of a keyboard event, like `"Enter"`, `"a"` or `"ArrowUp"`, as
the keyboard handlers read it.
-}
key : Decoder String
key =
    field "key" Decode.string


{-| The fields of the form an event came from, as `( name, value )` pairs,
the way `onSubmitFields` gets them:

    Event.on "change" (Event.map FormChanged Event.formFields)

The form is the event's target, or the form the target belongs to. The page
collects them only for a handler that reads them.

-}
formFields : Decoder (List ( String, String ))
formFields =
    field "formFields"
        (Decode.list (Decode.map2 Tuple.pair (Decode.index 0 Decode.string) (Decode.index 1 Decode.string)))
