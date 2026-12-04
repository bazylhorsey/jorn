module Jorn.Dev.Simulate exposing
    ( App, simple, application
    , Simulation, start, strict
    , message, event, click, input, typing, change, check, submit
    , model, view, history, Event(..), problem
    )

{-| Run an app in a test: start it, send it messages and events, and check
its model and view after each one. No browser and no JavaScript, so it runs
with `elm-test` like any other test:

    import Expect
    import Jorn.Dev.Query as Query
    import Jorn.Dev.Simulate as Simulate
    import Test exposing (test)

    counter : Simulate.App () Int Msg
    counter =
        Simulate.simple { init = 0, update = update, view = view }

    test "clicking + twice counts to 2" <|
        \_ ->
            counter
                |> Simulate.start ()
                |> Simulate.click (Query.element (Query.testId "increment"))
                |> Simulate.click (Query.element (Query.testId "increment"))
                |> Simulate.view
                |> Query.has (Query.text "2")
                |> Expect.equal True

Events go to the first element a `Jorn.Dev.Query` finds, and its handler
decodes them as it would in the page. An event fires on that element only: it
doesn't bubble to the elements around it. For an app that runs on a server,
use `strict`, so handlers get only the fields they include, as they do there.

Effects aren't run. A simulation can't reach a server, the page or the
clock, so to see what an effect's answer does, send the message it would
bring back with `message`.


# Apps

@docs App, simple, application


# Running

@docs Simulation, start, strict


# Sending

@docs message, event, click, input, typing, change, check, submit


# Inspecting

@docs model, view, history, Event, problem

-}

import Jorn.Dev.Query as Query exposing (Query)
import Jorn.Effect exposing (Effect)
import Jorn.Element exposing (Element)
import Jorn.Internal.Event as Routing
import Json.Decode as Decode
import Json.Encode as Encode exposing (Value)


{-| An app to simulate, made with `simple` or `application` from the same
`init`, `update` and `view` you give `Jorn.simple` or `Jorn.application`.
-}
type App flags model msg
    = App
        { init : flags -> ( model, Effect msg )
        , update : msg -> model -> ( model, Effect msg )
        , view : model -> Element msg
        }


{-| An app with no effects, like `Jorn.simple`:

    counter : Simulate.App () Int Msg
    counter =
        Simulate.simple { init = 0, update = update, view = view }

-}
simple :
    { init : model
    , update : msg -> model -> model
    , view : model -> Element msg
    }
    -> App () model msg
simple app =
    App
        { init = \() -> ( app.init, Jorn.Effect.none )
        , update = \msg current -> ( app.update msg current, Jorn.Effect.none )
        , view = app.view
        }


{-| An app with effects, like `Jorn.application`. Its effects aren't run.

    app : Simulate.App () Model Msg
    app =
        Simulate.application { init = init, update = update, view = view }

-}
application :
    { init : flags -> ( model, Effect msg )
    , update : msg -> model -> ( model, Effect msg )
    , view : model -> Element msg
    }
    -> App flags model msg
application =
    App


{-| A running app: its model, its view, and everything sent to it so far.
-}
type Simulation model msg
    = Simulation (Running model msg)


type alias Running model msg =
    { update : msg -> model -> ( model, Effect msg )
    , view : model -> Element msg
    , model : model
    , html : Element msg
    , history : List (Event msg)
    , strict : Bool
    }


{-| Start an app with its flags:

    Simulate.start { user = "ada" } app

-}
start : flags -> App flags model msg -> Simulation model msg
start flags (App app) =
    let
        ( first, _ ) =
            app.init flags
    in
    Simulation
        { update = app.update
        , view = app.view
        , model = first
        , html = app.view first
        , history = []
        , strict = False
        }


{-| From here on, give each handler only the event fields it asks for with
`Event.include`, as a server does, instead of every field the event has. In
the page a handler gets the whole event, so a decoder that reads a field it
doesn't include works there and fails on a server. Test an app that runs on a
server this way, and the test fails instead:

    app
        |> Simulate.start ()
        |> Simulate.strict
        |> Simulate.event (Query.element (Query.id "canvas"))
            "click"
            [ ( "offsetX", Encode.int 10 ), ( "offsetY", Encode.int 20 ) ]

The helpers in `Jorn.Event` include what they decode, so `input`, `change`,
`check`, `submit` and the rest work as before. `history` shows the fields
each handler got.

-}
strict : Simulation model msg -> Simulation model msg
strict (Simulation simulation) =
    Simulation { simulation | strict = True }


{-| What happened in a simulation, in order:

  - `Dispatch`: a message sent with `message`.
  - `Event`: an event sent to the element `target` finds, with the event
    object its handler was given.
  - `Problem`: something that went wrong, like an event for an element
    that isn't in the view. The simulation carries on, as an app would.

-}
type Event msg
    = Dispatch msg
    | Event { target : Query, name : String, data : Value }
    | Problem { name : String, message : String }



-- SENDING


{-| Send the app a message, as if an effect had brought it back. A click on
a "Load" button can be followed by what the server would answer:

    simulation
        |> Simulate.click (Query.element (Query.id "load"))
        |> Simulate.message (GotPosts (Ok posts))

-}
message : msg -> Simulation model msg -> Simulation model msg
message msg (Simulation simulation) =
    Simulation (step msg (Dispatch msg) simulation)


{-| Send an event to the first element the query finds. The fields become
the event object its handler decodes:

    simulation
        |> Simulate.event (Query.element (Query.tag "input"))
            "keydown"
            [ ( "key", Encode.string "Enter" ) ]

When nothing matches, the element has no handler for the event, or the
handler can't decode it, the view and model stay as they were and `history`
gets a `Problem` saying so.

-}
event : Query -> String -> List ( String, Value ) -> Simulation model msg -> Simulation model msg
event target name fields (Simulation simulation) =
    let
        described =
            Query.toReadableString target
    in
    case Query.findPath target simulation.html of
        Nothing ->
            Simulation (log (Problem { name = "EventTargetNotFound", message = "No element matching " ++ described }) simulation)

        Just path ->
            let
                incoming =
                    { path = path, name = name, event = Encode.object fields }

                -- What a server would get: only the fields the handler asks for.
                included =
                    if simulation.strict then
                        Routing.included incoming simulation.html

                    else
                        Nothing

                data =
                    case included of
                        Just paths ->
                            Routing.pick paths incoming.event

                        Nothing ->
                            incoming.event
            in
            case Routing.route { incoming | event = data } simulation.html of
                Ok msg ->
                    Simulation (step msg (Event { target = target, name = name, data = data }) simulation)

                Err (Routing.DecodeFailed _ error) ->
                    Simulation
                        (log
                            (Problem
                                { name = "EventDecodeFailed"
                                , message =
                                    "The "
                                        ++ name
                                        ++ " handler on "
                                        ++ described
                                        ++ " couldn't decode the event"
                                        ++ onlyIncluded included
                                        ++ ": "
                                        ++ Decode.errorToString error
                                }
                            )
                            simulation
                        )

                Err _ ->
                    Simulation (log (Problem { name = "EventHandlerNotFound", message = "No " ++ name ++ " handler on " ++ described }) simulation)


{-| A click with no event fields, for `Event.onClick` and handlers that
don't read the event:

    Simulate.click (Query.element (Query.text "Save"))

-}
click : Query -> Simulation model msg -> Simulation model msg
click target =
    event target "click" []


{-| An `input` event with `target.value`, for `Event.onInput`:

    Simulate.input (Query.element (Query.attribute "name" "email")) "joe@example.com"

-}
input : Query -> String -> Simulation model msg -> Simulation model msg
input target value =
    event target "input" [ ( "target", Encode.object [ ( "value", Encode.string value ) ] ) ]


{-| Type into a field one character at a time: an `input` event for each,
with the text so far as `target.value`, as a person typing would send.

    simulation
        |> Simulate.typing email "joe"

sends the same events as

    simulation
        |> Simulate.input email "j"
        |> Simulate.input email "jo"
        |> Simulate.input email "joe"

-}
typing : Query -> String -> Simulation model msg -> Simulation model msg
typing target text simulation =
    String.foldl
        (\char ( typed, sofar ) ->
            let
                next =
                    typed ++ String.fromChar char
            in
            ( next, input target next sofar )
        )
        ( "", simulation )
        text
        |> Tuple.second


{-| A `change` event with `target.value`, for `Event.onChange`, as a `select`
or a field whose value was committed sends:

    Simulate.change (Query.element (Query.tag "select")) "dark"

-}
change : Query -> String -> Simulation model msg -> Simulation model msg
change target value =
    event target "change" [ ( "target", Encode.object [ ( "value", Encode.string value ) ] ) ]


{-| A `change` event with `target.checked`, for `Event.onCheck`, as a checkbox
sends when it's ticked or unticked:

    Simulate.check (Query.element (Query.attribute "type" "checkbox")) True

-}
check : Query -> Bool -> Simulation model msg -> Simulation model msg
check target checked =
    event target "change" [ ( "target", Encode.object [ ( "checked", Encode.bool checked ) ] ) ]


{-| A form's `submit` event with its fields, as `( name, value )` pairs.
`Event.onSubmit` ignores them, and `Event.onSubmitFields` gets them:

    Simulate.submit (Query.element (Query.tag "form")) [ ( "email", "joe@example.com" ) ]

-}
submit : Query -> List ( String, String ) -> Simulation model msg -> Simulation model msg
submit target fields =
    event target
        "submit"
        [ ( "formFields"
          , Encode.list (\( name, value ) -> Encode.list Encode.string [ name, value ]) fields
          )
        ]


{-| Log a problem in the simulation's `history` and carry on. For helpers
built on this module, like one that follows links, to say when something
didn't work:

    Simulate.problem { name = "followLink", message = "No link says " ++ label } simulation

-}
problem : { name : String, message : String } -> Simulation model msg -> Simulation model msg
problem details (Simulation simulation) =
    Simulation (log (Problem details) simulation)


onlyIncluded : Maybe (List String) -> String
onlyIncluded included =
    case included of
        Just [] ->
            ", which is empty because the handler includes no fields"

        Just paths ->
            ", which has only the fields the handler includes (" ++ String.join ", " paths ++ ")"

        Nothing ->
            ""


step : msg -> Event msg -> Running model msg -> Running model msg
step msg happened simulation =
    let
        ( next, _ ) =
            simulation.update msg simulation.model
    in
    { simulation | model = next, html = simulation.view next, history = happened :: simulation.history }


log : Event msg -> Running model msg -> Running model msg
log happened simulation =
    { simulation | history = happened :: simulation.history }



-- INSPECTING


{-| The app's model now:

    counter
        |> Simulate.start ()
        |> Simulate.click (Query.element (Query.text "+"))
        |> Simulate.model
        |> Expect.equal 1

-}
model : Simulation model msg -> model
model (Simulation simulation) =
    simulation.model


{-| The app's view now. Look inside it with `Jorn.Dev.Query`, or print it
with `Element.toReadableString`.
-}
view : Simulation model msg -> Element msg
view (Simulation simulation) =
    simulation.html


{-| Everything sent to the app and every problem, oldest first. A test that
fails can show it, to say how the app got where it is:

    Debug.toString (Simulate.history simulation)

-}
history : Simulation model msg -> List (Event msg)
history (Simulation simulation) =
    List.reverse simulation.history
