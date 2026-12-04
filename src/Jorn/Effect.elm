module Jorn.Effect exposing
    ( Effect
    , none, batch, map
    , fromCmd
    , focus, blur, scrollIntoView
    , beforePaint, afterPaint
    , event, client, call, CallError(..)
    , provide, subscribe, unsubscribe
    )

{-| Effects as values. `update` returns a description of what should happen,
and the runtime makes it happen, so `update` stays pure and testable.

    update : Msg -> Model -> ( Model, Effect Msg )
    update msg model =
        case msg of
            StartEditing ->
                ( { model | editing = True }, Effect.focus "title-input" )

            Save ->
                ( model, Effect.fromCmd (Http.post { ... }) )


## What runs where

An Elm package can't run arbitrary JavaScript, so there are three kinds of
effect:

  - **Elm commands**, through `fromCmd`. HTTP, time, random and the rest of
    the platform run in the Elm program, wherever it runs.
  - **Patcher instructions**: `focus`, `blur`, `scrollIntoView`, `event`,
    `client` and `call`. They go to `jorn.js` with the next batch of patches
    and run right after the patches are applied, so they can refer to elements
    the same update created.
  - **Paint timing**: `beforePaint` and `afterPaint` send your `update` a
    message around the next render.

In client mode all three run in the browser. In server mode, commands and
paint timing run on the server, and patcher instructions go to the page over
the socket. Commands then use the server's clock, time zone and network, so
HTTP requests need absolute URLs and carry no cookies. A `client` or `call`
that names one of the server's own effects runs on the server instead, so
`update` can reach a database or anything else only the server can.


# Effects

@docs Effect


# Combining

@docs none, batch, map


# Elm commands

@docs fromCmd


# Focus and scrolling

Each takes an element's `id`.

@docs focus, blur, scrollIntoView


# Paint timing

@docs beforePaint, afterPaint


# Talking to the page

@docs event, client, call, CallError


# Contexts

A context is a value an app or component provides to the elements inside
it, which any of them can subscribe to without it being passed down through
every attribute. A theme, the signed-in user, or a form's state shared by
the fields in it are typical. It works with any element that speaks the
[context protocol](https://github.com/webcomponents-cg/community-protocols/blob/main/proposals/context.md),
not only Jorn's.

@docs provide, subscribe, unsubscribe

-}

import Jorn.Internal.Effect as Internal exposing (Item(..))
import Json.Decode as Decode exposing (Decoder)
import Json.Encode as Encode exposing (Value)


{-| Something for the runtime to do, which may send a `msg` back to
`update`.
-}
type alias Effect msg =
    Internal.Effect msg


{-| Do nothing:

    ( { model | name = name }, Effect.none )

-}
none : Effect msg
none =
    Internal.Effect []


{-| Do several things:

    Effect.batch [ Effect.focus "search", Effect.fromCmd (search model.query) ]

They start in order, and commands may finish in any order.

-}
batch : List (Effect msg) -> Effect msg
batch effects =
    Internal.Effect (List.concatMap (\(Internal.Effect items) -> items) effects)


{-| Transform the messages an effect sends back, for nested components:

    GotPickerMsg pickerMsg ->
        let
            ( picker, effect ) =
                Picker.update pickerMsg model.picker
        in
        ( { model | picker = picker }, Effect.map GotPickerMsg effect )

-}
map : (a -> b) -> Effect a -> Effect b
map =
    Internal.map


{-| Run an ordinary Elm command, such as an HTTP request:

    Effect.fromCmd
        (Http.get
            { url = "/api/todos"
            , expect = Http.expectJson GotTodos (Decode.list todoDecoder)
            }
        )

-}
fromCmd : Cmd msg -> Effect msg
fromCmd cmd =
    Internal.Effect [ Command cmd ]


{-| Focus the element with this `id`, once the DOM has caught up with the
update that asked for it, so it can be an element the same update shows for
the first time:

    StartEditing ->
        ( { model | editing = True }, Effect.focus "title-input" )

-}
focus : String -> Effect msg
focus id =
    instruction "focus" [ ( "id", Encode.string id ) ]


{-| Take focus away from the element with this `id`:

    Effect.blur "search"

-}
blur : String -> Effect msg
blur id =
    instruction "blur" [ ( "id", Encode.string id ) ]


{-| Scroll the element with this `id` into view:

    Effect.scrollIntoView ("message-" ++ String.fromInt message.id)

-}
scrollIntoView : String -> Effect msg
scrollIntoView id =
    instruction "scroll-into-view" [ ( "id", Encode.string id ) ]


{-| Send `update` this message just before the next render: after the
current batch of messages, and before the view is diffed. Good for settling
state the view depends on once, however many messages changed it:

    Received item ->
        ( { model | pending = item :: model.pending }
        , if List.isEmpty model.pending then
            Effect.beforePaint Sort

          else
            Effect.none
        )

    Sort ->
        ( { model | items = sortItems (model.pending ++ model.items), pending = [] }, Effect.none )

-}
beforePaint : msg -> Effect msg
beforePaint msg =
    Internal.Effect [ BeforePaint msg ]


{-| Send `update` this message once the next render's patches and patcher
instructions have been applied to the DOM. Good for measuring what the view
just put on the page:

    OpenMenu ->
        ( { model | menuOpen = True }, Effect.afterPaint MenuShown )

    MenuShown ->
        ( model, Effect.fromCmd (Task.attempt GotMenuSize (Browser.Dom.getElement "menu")) )

-}
afterPaint : msg -> Effect msg
afterPaint msg =
    Internal.Effect [ AfterPaint msg ]


{-| Dispatch a DOM `CustomEvent` with this name and `detail` from the element
the app is mounted in. It bubbles, and crosses shadow DOM boundaries, so the
page around your app can listen for it:

    Effect.event "saved" (Encode.object [ ( "id", Encode.string id ) ])

-}
event : String -> Value -> Effect msg
event name detail =
    instruction "event" [ ( "name", Encode.string name ), ( "detail", detail ) ]


{-| Run a JavaScript function the page registered with `start` in
`jorn.js`, passing it this payload:

    -- Elm
    Effect.client "copy" (Encode.string model.link)

    // JavaScript
    start(Elm.Main, container, {
      effects: { copy: (text) => navigator.clipboard.writeText(text) },
    });

This is how to reach browser APIs that Elm doesn't cover. Nothing comes
back: to get a result, use `call`.

In server mode, the page runs it, unless `attach` has a server effect by
that name, which runs on the server instead.

-}
client : String -> Value -> Effect msg
client name payload =
    instruction "client" [ ( "name", Encode.string name ), ( "payload", payload ) ]


{-| Run a function the page registered, like `client`, and send `update` what
it gives back, decoded: what it returns, or what its promise resolves to.

    -- Elm
    Effect.call "readClipboard" Encode.null Decode.string GotClipboard

    // JavaScript
    start(Elm.Main, container, {
      effects: { readClipboard: () => navigator.clipboard.readText() },
    });

It runs right after the patches it comes with, like `client`, so it can
measure an element the same update made. What it gives back reaches `update`
as JSON, the way `JSON.stringify` writes it: `undefined` is `null`, and a
`Date` is its ISO string. Anything that goes wrong is an `Err` you can
handle: no function by that name, an error it throws or a promise that
rejects, or a value your decoder doesn't accept.

It works the same in server mode: the page runs the function and sends the
answer back. An answer that's ready while the connection is down waits for
the page to reconnect to its session, and a call in patches the page never
applied is sent again with the whole view, so every call is answered once,
unless the session ends first.

Server code is called the same way. When `attach` has an effect by the
call's name, the server runs it instead of the page, with the payload and the
session's flags, so `update` can query a database:

    -- Elm
    Effect.call "posts" (Encode.int page) (Decode.list post) GotPosts

    // JavaScript, on the server
    attach(server, {
      path: "/app",
      program: Elm.Main,
      effects: { posts: (page, { flags }) => db.posts(flags.user, page) },
    });

It runs once, and isn't sent to the page. An app that runs in the page has
no server, so its page's `effects` answer the same call, for example with a
`fetch` to an API.

-}
call : String -> Value -> Decoder a -> (Result CallError a -> msg) -> Effect msg
call name payload decoder toMsg =
    Internal.Effect [ Call name payload (\answer -> toMsg (outcome decoder answer)) ]


{-| Why a `call` gave no value.

  - `NotRegistered`: there's no function by that name, in the page or, in
    server mode, on the server.
  - `Failed`: the function threw, or its promise rejected. This is the
    error's message.
  - `BadValue`: what it gave back didn't decode.

-}
type CallError
    = NotRegistered
    | Failed String
    | BadValue Decode.Error


{-| The page's answer to a call: `{ "missing": true }`, `{ "error": "..." }`,
or `{ "value": ... }`, where a missing `value` means `null`.
-}
outcome : Decoder a -> Value -> Result CallError a
outcome decoder answer =
    let
        decodeWith value =
            Decode.decodeValue decoder value |> Result.mapError BadValue
    in
    Decode.decodeValue
        (Decode.oneOf
            [ Decode.field "missing" (Decode.succeed (Err NotRegistered))
            , Decode.field "error" (Decode.map (Err << Failed) Decode.string)
            , Decode.field "value" (Decode.map decodeWith Decode.value)
            , Decode.succeed (decodeWith Encode.null)
            ]
        )
        answer
        |> Result.withDefault (decodeWith Encode.null)


{-| Provide a value under a key to every element inside this app or
component that asks for it, including components in its slots:

    Effect.provide "theme" (Encode.string "dark")

Providing the same key again sends the new value to everyone who
subscribed. The first app or component above an element that provides a key
is the one that answers it.

In server mode the value goes to the page, and is what a page's elements get.

-}
provide : String -> Value -> Effect msg
provide key value =
    Internal.Effect [ Provide key value ]


{-| Ask the app or component above this one for the value of a key, and get a
message now and every time it changes:

    Effect.subscribe "theme" (Decode.map ThemeChanged Decode.string)

Only an element above that already provides the key answers, so subscribe
once it's there, as a component usually is by the time it starts. A
component that's moved to another place in the page asks again there.
Subscribing to a key again replaces the decoder.

In server mode the page asks, and sends what it gets to the server as JSON.

-}
subscribe : String -> Decoder msg -> Effect msg
subscribe key decoder =
    Internal.Effect [ Subscribe key decoder ]


{-| Stop hearing about a key:

    Effect.unsubscribe "theme"

-}
unsubscribe : String -> Effect msg
unsubscribe key =
    Internal.Effect [ Unsubscribe key ]


instruction : String -> List ( String, Value ) -> Effect msg
instruction kind fields =
    Internal.Effect [ Client (Encode.object (( "effect", Encode.string kind ) :: fields)) ]
