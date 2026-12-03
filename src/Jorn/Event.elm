module Jorn.Event exposing
    ( on, custom, Options
    , advanced, Handler
    , onClick, onDoubleClick, onInput, onCheck, onSubmit, onSubmitFields
    , onMouseDown, onMouseUp, onMouseEnter, onMouseLeave, onMouseOver, onMouseOut
    , onKeydown, onKeyup, onKeypress
    , onChange, onFocus, onBlur
    , preventDefault, stopPropagation, include
    , debounce, throttle
    , targetValue, targetChecked, key, formFields
    )

{-| Event handlers.

Options are static: the client must decide whether to call `preventDefault`
the moment the event fires, without waiting on a server. `include` lists the
event fields a server component needs serialized and sent back, as dotted
paths like `"target.value"`. In client mode the whole event is available and
`include` is ignored, unless the page asks for strict events (see `include`).
To decide `preventDefault` and `stopPropagation` for each event instead, in
client mode, see `advanced`.

An option is an attribute of the handler it applies to:

    form [ Event.onSubmit Submit ] [...]

    form [ Event.preventDefault (Event.onSubmit Submit) ] [...]

Options on one handler merge, so an option set twice asks for both things. An
option only reaches the handler it wraps.


# Handlers

@docs on, custom, Options


# Deciding per event

@docs advanced, Handler


# Common events

@docs onClick, onDoubleClick, onInput, onCheck, onSubmit, onSubmitFields


# Mouse

@docs onMouseDown, onMouseUp, onMouseEnter, onMouseLeave, onMouseOver, onMouseOut


# Keyboard

Keyboard handlers get the event's `key`, like `"Enter"`, `"a"` or
`"ArrowUp"`, and include it, so a server component receives it too.

@docs onKeydown, onKeyup, onKeypress


# Forms and focus

@docs onChange, onFocus, onBlur


# Options

@docs preventDefault, stopPropagation, include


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

@docs targetValue, targetChecked, key, formFields

-}

import Jorn.Attribute exposing (Attribute)
import Jorn.Internal.Vdom as Vdom
import Json.Decode as Decode exposing (Decoder)


{-| How the client should treat an event before handing it to Elm.
-}
type alias Options msg =
    Attribute msg -> Attribute msg


{-| Handle an event with no options beyond the ones on the element.
-}
on : String -> Decoder msg -> Attribute msg
on name decoder =
    Vdom.On name (Decode.map Vdom.handler decoder)


{-| Handle an event with explicit options.
-}
custom : String -> Options msg -> Decoder msg -> Attribute msg
custom name options decoder =
    options (on name decoder)


{-| Handle an event whose decoder decides, for each event, whether to call
`preventDefault` and `stopPropagation`. For example, keep Enter from
submitting a form but let every other key type as usual:

    Event.advanced "keydown"
        (Decode.map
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
and the message still arrives. As with `on`, a server component only gets
the event fields its handler asks for with `include`.

-}
advanced : String -> Decoder (Handler msg) -> Attribute msg
advanced name decoder =
    Vdom.Options { defaultOptions | advanced = True } (Vdom.On name decoder)


{-| What a handler made with `advanced` makes of one event: the message, and
whether to call `preventDefault` and `stopPropagation` on it.
-}
type alias Handler msg =
    { message : msg
    , preventDefault : Bool
    , stopPropagation : Bool
    }


{-| -}
onClick : msg -> Attribute msg
onClick msg =
    on "click" (Decode.succeed msg)


{-| Fires on `dblclick`.
-}
onDoubleClick : msg -> Attribute msg
onDoubleClick msg =
    on "dblclick" (Decode.succeed msg)


{-| Includes `target.value`.
-}
onInput : (String -> msg) -> Attribute msg
onInput tagger =
    custom "input" (include [ "target.value" ]) (Decode.map tagger targetValue)


{-| Fires on `change`. Includes `target.checked`.
-}
onCheck : (Bool -> msg) -> Attribute msg
onCheck tagger =
    custom "change" (include [ "target.checked" ]) (Decode.map tagger targetChecked)


{-| Prevents the browser's default form submission.
-}
onSubmit : msg -> Attribute msg
onSubmit msg =
    custom "submit" preventDefault (Decode.succeed msg)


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
onSubmitFields : (List ( String, String ) -> msg) -> Attribute msg
onSubmitFields tagger =
    custom "submit" (preventDefault << include [ "formFields" ]) (Decode.map tagger formFields)


{-| -}
onMouseDown : msg -> Attribute msg
onMouseDown msg =
    on "mousedown" (Decode.succeed msg)


{-| -}
onMouseUp : msg -> Attribute msg
onMouseUp msg =
    on "mouseup" (Decode.succeed msg)


{-| Fires when the pointer moves onto the element. Unlike `onMouseOver`, it
doesn't fire again for the element's children.
-}
onMouseEnter : msg -> Attribute msg
onMouseEnter msg =
    on "mouseenter" (Decode.succeed msg)


{-| Fires when the pointer leaves the element. Unlike `onMouseOut`, it doesn't
fire for the element's children.
-}
onMouseLeave : msg -> Attribute msg
onMouseLeave msg =
    on "mouseleave" (Decode.succeed msg)


{-| -}
onMouseOver : msg -> Attribute msg
onMouseOver msg =
    on "mouseover" (Decode.succeed msg)


{-| -}
onMouseOut : msg -> Attribute msg
onMouseOut msg =
    on "mouseout" (Decode.succeed msg)


{-| Includes `key`.

    Html.input [ Event.onKeydown KeyPressed ]

-}
onKeydown : (String -> msg) -> Attribute msg
onKeydown =
    keyHandler "keydown"


{-| Includes `key`.
-}
onKeyup : (String -> msg) -> Attribute msg
onKeyup =
    keyHandler "keyup"


{-| Includes `key`. Browsers have deprecated `keypress`; prefer `onKeydown`.
-}
onKeypress : (String -> msg) -> Attribute msg
onKeypress =
    keyHandler "keypress"


keyHandler : String -> (String -> msg) -> Attribute msg
keyHandler name tagger =
    custom name (include [ "key" ]) (Decode.map tagger key)


{-| Fires when a control's value is committed, for example when a text field
loses focus or a `select` changes. Includes `target.value`.
-}
onChange : (String -> msg) -> Attribute msg
onChange tagger =
    custom "change" (include [ "target.value" ]) (Decode.map tagger targetValue)


{-| -}
onFocus : msg -> Attribute msg
onFocus msg =
    on "focus" (Decode.succeed msg)


{-| -}
onBlur : msg -> Attribute msg
onBlur msg =
    on "blur" (Decode.succeed msg)


{-| Call `preventDefault` on the event before it reaches Elm.
-}
preventDefault : Options msg
preventDefault handler =
    Vdom.Options { defaultOptions | preventDefault = True } handler


{-| Stop the event from bubbling past the element.
-}
stopPropagation : Options msg
stopPropagation handler =
    Vdom.Options { defaultOptions | stopPropagation = True } handler


{-| Send these event fields back to Elm, as dotted paths like `"target.value"`.

The field is copied off the event into plain JSON, keeping its nesting. On a
server, that's all a handler gets:

    Event.custom "click"
        (Event.include [ "offsetX", "offsetY" ])
        (Decode.map2 Clicked (Decode.field "offsetX" Decode.int) (Decode.field "offsetY" Decode.int))

In the page, a handler gets the whole event, so a decoder that reads a field
its handler doesn't include works there and fails only on a server. For an
app that runs on a server, catch that early: `start` it in the page with
`strict: true`, and test it with `Jorn.Dev.Simulate.strict`. Handlers get
only the fields they include there too.

-}
include : List String -> Options msg
include paths handler =
    Vdom.Options { defaultOptions | include = paths } handler


{-| Wait until the events stop for this many milliseconds, then send only the
last one. For search fields and anything else where only the final value
matters.
-}
debounce : Int -> Options msg
debounce milliseconds handler =
    Vdom.Options { defaultOptions | debounce = milliseconds } handler


{-| Send at most one event per this many milliseconds. The first goes
straight away, and the latest of the ones that arrive in between goes at the
end of the interval, so the last one is never lost. For scrolling, dragging
and other streams of events.
-}
throttle : Int -> Options msg
throttle milliseconds handler =
    Vdom.Options { defaultOptions | throttle = milliseconds } handler


defaultOptions : Vdom.EventOptions
defaultOptions =
    Vdom.defaultOptions


{-| -}
targetValue : Decoder String
targetValue =
    Decode.at [ "target", "value" ] Decode.string


{-| -}
targetChecked : Decoder Bool
targetChecked =
    Decode.at [ "target", "checked" ] Decode.bool


{-| The `key` of a keyboard event, like `"Enter"`, `"a"` or `"ArrowUp"`.
-}
key : Decoder String
key =
    Decode.field "key" Decode.string


{-| The fields of the form an event came from, as `( name, value )` pairs,
the way `onSubmitFields` gets them. The page only collects them for a handler
that includes `"formFields"`:

    Event.custom "change"
        (Event.include [ "formFields" ])
        (Decode.map FormChanged Event.formFields)

The form is the event's target, or the form the target belongs to.

-}
formFields : Decoder (List ( String, String ))
formFields =
    Decode.field "formFields"
        (Decode.list (Decode.map2 Tuple.pair (Decode.index 0 Decode.string) (Decode.index 1 Decode.string)))
