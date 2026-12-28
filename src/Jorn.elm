module Jorn exposing
    ( Program, Ports
    , simple, application
    , resumable
    , component
    , State, Message
    )

{-| Run a Jorn app. Jorn provides the loop every app needs: mount the view,
route each event to its handler, call `update`, diff, and send the patches
to `jorn.js`, Jorn's script for the page.

An Elm package can't declare ports, so your app declares two and hands them
over. That's the only glue:

    port module Main exposing (main)

    import Jorn
    import Json.Encode exposing (Value)

    port toJorn : Value -> Cmd msg

    port fromJorn : (Value -> msg) -> Sub msg

    main : Jorn.Program () Model Msg
    main =
        Jorn.simple
            { init = init
            , update = update
            , view = view
            , ports = { toJorn = toJorn, fromJorn = fromJorn }
            }

On the page, `start` from `jorn.js` connects the compiled program to
an element:

    import { start } from "./jorn.js";

    start(Elm.Main, document.getElementById("app"));

The same program can run on a server instead, with `attach` from
`jorn/server` on Node, Deno or Bun, and `stream` from `jorn.js` in the page.
Nothing in your Elm code changes: `update`, `view` and commands run on the
server, and focus, scrolling and `Effect.client` run in the page.

Any other ports your app declares are its own, for the JavaScript around it.
`start` returns them, as `Elm.Main.init` would, and on a server `attach`
hands each session's ports to your server code, so a message can reach a
running app from outside it.

For an app that owns the page's address, with links and the back button
handled in Elm, see `Jorn.Navigation`. To build one as a static site, with a
page of HTML for each of its routes, see `Jorn.Static`. To package one as a
custom element that any page or framework can use, see `component`.


# Programs

@docs Program, Ports


# Starting

@docs simple, application


# Surviving a deploy

@docs resumable


# Components

@docs component


# Internals

@docs State, Message

-}

import Jorn.Component as Component
import Jorn.Effect exposing (Effect)
import Jorn.Element exposing (Element)
import Jorn.Internal.Component
import Jorn.Internal.Runtime as Runtime
import Json.Decode exposing (Decoder)
import Json.Encode exposing (Value)


{-| A Jorn app, ready to be your `main`.
-}
type alias Program flags model msg =
    Platform.Program flags (State model msg) (Message msg)


{-| The two ports your app declares, named `toJorn` and `fromJorn`:

    port toJorn : Value -> Cmd msg

    port fromJorn : (Value -> msg) -> Sub msg

`start` looks for those names. If yours differ, tell it with the `ports`
option.

-}
type alias Ports msg =
    { toJorn : Value -> Cmd (Message msg)
    , fromJorn : (Value -> Message msg) -> Sub (Message msg)
    }


{-| The runtime's own model, which wraps yours. You never build one.
-}
type alias State model msg =
    Runtime.State model msg


{-| The runtime's own message type, which wraps yours. You never build one.
-}
type alias Message msg =
    Runtime.Message msg


{-| An app with no effects: `init` is the first model and `update` returns
the next one.

    type Msg
        = Increment
        | Decrement

    main : Jorn.Program () Int Msg
    main =
        Jorn.simple
            { init = 0
            , update = update
            , view = view
            , ports = { toJorn = toJorn, fromJorn = fromJorn }
            }

    update : Msg -> Int -> Int
    update msg count =
        case msg of
            Increment ->
                count + 1

            Decrement ->
                count - 1

    view : Int -> Element Msg
    view count =
        Html.div []
            [ Html.button [ Event.onClick Decrement ] [ Element.text "-" ]
            , Element.text (String.fromInt count)
            , Html.button [ Event.onClick Increment ] [ Element.text "+" ]
            ]

-}
simple :
    { init : model
    , update : msg -> model -> model
    , view : model -> Element msg
    , ports : Ports msg
    }
    -> Program () model msg
simple config =
    application
        { init = \_ -> ( config.init, Jorn.Effect.none )
        , update = \msg model -> ( config.update msg model, Jorn.Effect.none )
        , view = config.view
        , subscriptions = \_ -> Sub.none
        , ports = config.ports
        }


{-| An app whose `init` and `update` return effects, and which can subscribe
to anything Elm offers, such as time or its own ports:

    main : Jorn.Program () Model Msg
    main =
        Jorn.application
            { init = \() -> ( { posts = [] }, fetchPosts )
            , update = update
            , view = view
            , subscriptions = \_ -> Time.every 60000 (\_ -> Refresh)
            , ports = { toJorn = toJorn, fromJorn = fromJorn }
            }

    update : Msg -> Model -> ( Model, Effect Msg )
    update msg model =
        case msg of
            Refresh ->
                ( model, fetchPosts )

            GotPosts (Ok posts) ->
                ( { model | posts = posts }, Effect.none )

            GotPosts (Err _) ->
                ( model, Effect.none )

    fetchPosts : Effect Msg
    fetchPosts =
        Effect.fromCmd
            (Http.get
                { url = "/api/posts"
                , expect = Http.expectJson GotPosts (Decode.list postDecoder)
                }
            )

`init` gets the flags the page passes to `start`, as `start(Elm.Main,
element, { flags })`, decoded as an Elm program's flags are.

Messages are batched: however many arrive before the next animation frame,
the view is diffed once and the patches go out together.

-}
application :
    { init : flags -> ( model, Effect msg )
    , update : msg -> model -> ( model, Effect msg )
    , view : model -> Element msg
    , subscriptions : model -> Sub msg
    , ports : Ports msg
    }
    -> Program flags model msg
application config =
    Runtime.program
        { init = \flags -> Runtime.Now (config.init flags)
        , update = config.update
        , view = \model -> { title = Nothing, body = config.view model }
        , subscriptions = config.subscriptions
        , ports = config.ports
        , routing = Nothing
        , component = Nothing
        , resumable = Nothing
        }


{-| An `application` whose sessions on a server survive a restart, like a
deploy: a page that was open carries on where it was, on the new version of
your code, instead of starting over from `init`.

    main : Jorn.Program Flags Model Msg
    main =
        Jorn.resumable
            { init = init
            , update = update
            , view = view
            , subscriptions = subscriptions
            , ports = { toJorn = toJorn, fromJorn = fromJorn }
            , encode = Codecs.Types.encodeModel
            , decoder = Codecs.Types.modelDecoder
            , restore = \_ model -> ( model, Effect.none )
            }

When `attach` from `jorn/server` has somewhere to keep them, its `snapshots`,
closing it saves each session's model with `encode`. A page that comes back
to the next server gets its session again: `decoder` from the new version of
your code reads the model, and `restore` gets it, with the flags the new
session starts with, in place of `init`. What `restore` gives is the model
to carry on with, and effects to run, as `init` does for a fresh session.

`jorn codecs` writes `encode` and `decoder` from your `Model` type, and stops
with the path to anything in it that can't be saved, like a function or a
command, so a model that compiles with them can always be saved. Keep the
model in a module that exposes it, like `Types`, since `Main` usually
exposes only `main`.

Only the model is saved. Work that was in flight when the server stopped,
like an HTTP request or a call, is lost, and so are the contexts the program
provided and subscribed to. `restore` is where to start again what the model
says was going on, like a request it was waiting for, to provide and
subscribe again, and to refresh what came from the flags:

    restore : Flags -> Model -> ( Model, Effect Msg )
    restore flags model =
        ( { model | user = flags.user }
        , if model.loading then
            fetchPosts

          else
            Effect.none
        )

If `decoder` can't read a saved model, because the model changed in a way it
doesn't handle, that page starts over from `init`, and the server logs where
the decoder failed, without the model. To carry a model across a change to
its type, have `jorn codecs --migrations Types.Model` keep the versions of
`Model`, and give `Codecs.Migrations.encode` and `Codecs.Migrations.decoder`
as `encode` and `decoder`. A model saved by an older version is then read
by that version's decoder and goes through a typed migration from each
version to the next, which you finish and the compiler checks.

In the page, and on a server without `snapshots`, it runs like any
`application`, and `restore` never runs.

-}
resumable :
    { init : flags -> ( model, Effect msg )
    , update : msg -> model -> ( model, Effect msg )
    , view : model -> Element msg
    , subscriptions : model -> Sub msg
    , ports : Ports msg
    , encode : model -> Value
    , decoder : Decoder model
    , restore : flags -> model -> ( model, Effect msg )
    }
    -> Program flags model msg
resumable config =
    Runtime.program
        { init = \flags -> Runtime.Now (config.init flags)
        , update = config.update
        , view = \model -> { title = Nothing, body = config.view model }
        , subscriptions = config.subscriptions
        , ports = config.ports
        , routing = Nothing
        , component = Nothing
        , resumable = Just { encode = config.encode, decoder = config.decoder, restore = config.restore }
        }


{-| An app packaged as a custom element, which any page or framework can use
like a built-in one:

    main : Jorn.Program () Model Msg
    main =
        Jorn.component
            { init = ( { count = 0 }, Effect.none )
            , update = update
            , view = view
            , subscriptions = \_ -> Sub.none
            , options =
                [ Component.onAttributeChange "count"
                    (Decode.string |> Decode.andThen countFrom)
                ]
            , ports = { toJorn = toJorn, fromJorn = fromJorn }
            }

`register` from `jorn.js` defines the element under a name of your choice,
and every element with that name runs its own copy of the program, with its
view in the element's shadow root:

    import { register } from "./jorn.js";

    register(Elm.Counter, "my-counter");

    // <my-counter count="5"></my-counter>

The page talks to a component through its attributes and properties, which
`options` turn into messages (see `Jorn.Component`), and the component talks
back with DOM events from `Effect.event`. Each element starts its program
when it's first added to the page, and keeps it while it's moved or taken
out, so a component that's taken out for good should stop its own
subscriptions, for example on `Component.onDisconnect`.

A component also runs on a server with `attach` from `jorn/server`, and shows
in a `<jorn-server-component>` (see `Jorn.ServerComponent`), which passes on
the attributes and properties it's given. There it renders without a shadow
root, and has no part in forms.

-}
component :
    { init : ( model, Effect msg )
    , update : msg -> model -> ( model, Effect msg )
    , view : model -> Element msg
    , subscriptions : model -> Sub msg
    , options : List (Component.Option msg)
    , ports : Ports msg
    }
    -> Program () model msg
component config =
    Runtime.program
        { init = \() -> Runtime.AtUrl (\_ -> Just config.init)
        , update = config.update
        , view = \model -> { title = Nothing, body = config.view model }
        , subscriptions = config.subscriptions
        , ports = config.ports
        , routing = Nothing
        , component = Just (Jorn.Internal.Component.configure config.options)
        , resumable = Nothing
        }
