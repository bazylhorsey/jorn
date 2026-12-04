module Jorn.Internal.Runtime exposing (Config, Message(..), Ports, Routing, Screen, Start(..), State, program)

{-| The loop every app needs: mount the view, route each event to its
handler, call `update`, diff, and send the patches to `jorn.js`.
`Jorn` and `Jorn.Navigation` make their programs with it.

A program that routes waits for the page to say where it is before it
starts, since its `init` takes the URL. Addresses travel as strings, and the
program that routes turns them into `Url`s.

Everything the page applies (mounts, patches and navigation) is numbered, and
the page sends the number of the last one it applied with every event. The
program keeps the views it sent recently, so an event is routed against the
view the page showed when it fired, even if newer patches were on their way.
On a server, the program also keeps the last messages it sent, so a page that
reconnects can be sent what it missed.

Messages for the page wait in an outbox until the program has finished
handling what it was sent, and then go out together, in the order they were
made. Elm hands a port the commands of one batch in reverse, so commands
straight from each function could reach the page out of order: a mount after
the navigation its `init` asked for, which the page would ignore as old.

Each `Effect.call` gets a number, and the program keeps what turns the page's
answer into a message until the answer comes. It also keeps the call itself
and which message carried it, so when the page gets the whole view again
after skipping messages, the calls in those go again.

-}

import Dict exposing (Dict)
import Jorn.Effect exposing (Effect)
import Jorn.Element exposing (Element)
import Jorn.Internal.Effect as Effect exposing (Item(..))
import Jorn.Internal.Event as Events
import Jorn.Internal.Html
import Jorn.Internal.Patch
import Jorn.Internal.Vdom as Vdom
import Jorn.Patch
import Json.Decode as Decode
import Json.Encode as Encode exposing (Value)


type alias Ports msg =
    { toJorn : Value -> Cmd (Message msg)
    , fromJorn : (Value -> Message msg) -> Sub (Message msg)
    }


type State model msg
    = Waiting Int (String -> Maybe ( model, Effect msg ))
    | Running (Live model msg)
    | Stopped


type alias Live model msg =
    { model : model
    , screen : Element msg
    , title : Maybe String
    , url : String
    , frameRequested : Bool
    , beforePaint : List msg
    , afterPaint : List msg
    , painting : List msg
    , instructions : List Value
    , seq : Int
    , views : List ( Int, Element msg )
    , keep : Int
    , sent : List ( Int, Value )
    , calls : Dict Int (Pending msg)
    , callCount : Int
    , outbox : List Value
    }


{-| A call the page hasn't answered yet, and the `seq` of the message that
carried it: 0 while it waits for the next frame.
-}
type alias Pending msg =
    { answer : Value -> msg
    , instruction : Value
    , sentIn : Int
    }


{-| How many recent views to keep for routing events. A page that's further
behind than this when an event fires has its event dropped. Views the page
has moved past are let go as soon as an event says so.
-}
maxViews : Int
maxViews =
    32


type Message msg
    = FromClient Value
    | Got msg


type alias Config flags model msg =
    { init : flags -> Start model msg
    , update : msg -> model -> ( model, Effect msg )
    , view : model -> Screen msg
    , subscriptions : model -> Sub msg
    , ports : Ports msg
    , routing : Maybe (Routing msg)
    }


{-| A program starts straight away, or once it knows the page's address. The
function gives `Nothing` for an address the program can't read.
-}
type Start model msg
    = Now ( model, Effect msg )
    | AtUrl (String -> Maybe ( model, Effect msg ))


{-| What a view gives the runtime. A program with a `title` sets the page's.
-}
type alias Screen msg =
    { title : Maybe String
    , body : Element msg
    }


{-| How a program that routes hears about addresses: the page's address
changed, or someone clicked a link (given the current address and the
link's). `onUrlChange` gives `Nothing` for an address it can't read.
-}
type alias Routing msg =
    { onUrlChange : String -> Maybe msg
    , onLink : String -> String -> msg
    }


program : Config flags model msg -> Platform.Program flags (State model msg) (Message msg)
program config =
    Platform.worker
        { init =
            \flags ->
                case config.init flags of
                    Now started ->
                        flush config (begin config "" 0 started)

                    AtUrl starting ->
                        ( Waiting 0 starting, Cmd.none )
        , update = \message state -> flush config (step config message state)
        , subscriptions =
            \state ->
                case state of
                    Waiting _ _ ->
                        config.ports.fromJorn FromClient

                    Running live ->
                        Sub.batch [ config.ports.fromJorn FromClient, Sub.map Got (config.subscriptions live.model) ]

                    Stopped ->
                        Sub.none
        }


begin : Config flags model msg -> String -> Int -> ( model, Effect msg ) -> ( State model msg, Cmd (Message msg) )
begin config url keep ( model, effect ) =
    let
        view =
            config.view model

        initial =
            { model = model

            -- Memos keep what they build, so events and the next diff don't
            -- build them again.
            , screen = Maybe.withDefault view.body (Vdom.build view.body)
            , title = view.title
            , url = url
            , frameRequested = False
            , beforePaint = []
            , afterPaint = []
            , painting = []
            , instructions = []
            , seq = 0
            , views = []
            , keep = keep
            , sent = []
            , calls = Dict.empty
            , callCount = 0
            , outbox = []
            }
    in
    running (perform config effect (mount config False initial))


{-| Send what's in the outbox, oldest first. Elm hands a port the commands in
a batch last first, so the batch holds them newest first, as the outbox does.
-}
flush : Config flags model msg -> ( State model msg, Cmd (Message msg) ) -> ( State model msg, Cmd (Message msg) )
flush config ( state, cmd ) =
    case state of
        Running live ->
            if List.isEmpty live.outbox then
                ( state, cmd )

            else
                ( Running { live | outbox = [] }
                , Cmd.batch [ cmd, Cmd.batch (List.map config.ports.toJorn live.outbox) ]
                )

        _ ->
            ( state, cmd )


{-| Put a message for the page in the outbox.
-}
post : Value -> Live model msg -> Live model msg
post message live =
    { live | outbox = message :: live.outbox }


{-| The whole view, saying whether the page should follow links and the
browser's history for the program, and what the page's title is.
-}
mount : Config flags model msg -> Bool -> Live model msg -> Live model msg
mount config painted live =
    let
        ( numberedLive, message ) =
            mountMessage config painted live
    in
    post message numberedLive


mountMessage : Config flags model msg -> Bool -> Live model msg -> ( Live model msg, Value )
mountMessage config painted live =
    numbered
        (( "mount", Jorn.Patch.encodeHtml live.screen )
            :: List.filterMap identity
                [ ifTrue painted ( "painted", Encode.bool True )
                , Maybe.map (\_ -> ( "routing", Encode.bool True )) config.routing
                , Maybe.map (\title -> ( "title", Encode.string title )) live.title
                ]
        )
        True
        live


{-| Send the page something to apply.
-}
toPage : List ( String, Value ) -> Bool -> Live model msg -> Live model msg
toPage fields newView live =
    let
        ( numberedLive, message ) =
            numbered fields newView live
    in
    post message numberedLive


{-| A message for the page, numbered after the last, and kept for a page
that reconnects. A new view is kept too, for routing events.
-}
numbered : List ( String, Value ) -> Bool -> Live model msg -> ( Live model msg, Value )
numbered fields newView live =
    let
        seq =
            live.seq + 1

        message =
            Encode.object (( "seq", Encode.int seq ) :: fields)
    in
    ( { live
        | seq = seq
        , views =
            if newView then
                List.take maxViews (( seq, live.screen ) :: live.views)

            else
                live.views
        , sent =
            if live.keep > 0 then
                List.take live.keep (( seq, message ) :: live.sent)

            else
                []
      }
    , message
    )


ifTrue : Bool -> a -> Maybe a
ifTrue yes value =
    if yes then
        Just value

    else
        Nothing


step : Config flags model msg -> Message msg -> State model msg -> ( State model msg, Cmd (Message msg) )
step config message state =
    case state of
        Stopped ->
            ( state, Cmd.none )

        Waiting keep starting ->
            case message of
                FromClient value ->
                    case Decode.decodeValue incoming value of
                        Ok (Url url) ->
                            case starting url of
                                Just started ->
                                    begin config url keep started

                                Nothing ->
                                    ( state, send config "error" (Encode.string (unreadable url)) )

                        Ok (Keep count) ->
                            ( Waiting (max 0 count) starting, Cmd.none )

                        Ok Shutdown ->
                            ( Stopped, Cmd.none )

                        -- Nothing else means anything before the program
                        -- has started.
                        _ ->
                            ( state, Cmd.none )

                Got _ ->
                    ( state, Cmd.none )

        Running live ->
            case message of
                Got msg ->
                    running (updateWith config msg live)

                FromClient value ->
                    case Decode.decodeValue incoming value of
                        Ok Shutdown ->
                            ( Stopped, Cmd.none )

                        Ok kind ->
                            running (receive config kind live)

                        Err problem ->
                            ( Running (say "error" (Encode.string (Decode.errorToString problem)) live), Cmd.none )


running : ( Live model msg, Cmd (Message msg) ) -> ( State model msg, Cmd (Message msg) )
running =
    Tuple.mapFirst Running


unreadable : String -> String
unreadable url =
    "Can't start at " ++ url ++ ": a program with URL routing needs an http or https address"


receive : Config flags model msg -> Incoming -> Live model msg -> ( Live model msg, Cmd (Message msg) )
receive config kind live =
    case kind of
        Event event seen ->
            case viewSeen seen live of
                Just ( screen, pruned ) ->
                    case Events.route event screen of
                        Ok msg ->
                            updateWith config msg pruned

                        Err problem ->
                            ( say "error" (Encode.string (Events.errorToString problem)) pruned, Cmd.none )

                Nothing ->
                    ( say "error" (Encode.string (gone event)) live, Cmd.none )

        Decide event seen reply ->
            case Maybe.map Tuple.first (viewSeen seen live) |> Maybe.map (Events.decide event) of
                Just (Ok handler) ->
                    -- Reading `reply` is the answer, so what decoding it
                    -- returns doesn't matter.
                    case Decode.decodeValue (answer handler) reply of
                        Ok () ->
                            ( live, Cmd.none )

                        Err _ ->
                            ( live, Cmd.none )

                _ ->
                    ( live, Cmd.none )

        Frame ->
            render config live

        Painted ->
            List.foldl (\msg acc -> andThen (updateWith config msg) acc) ( { live | painting = [] }, Cmd.none ) live.painting

        Remount seen ->
            let
                mounted =
                    mount config (not (List.isEmpty live.painting)) live
            in
            case seen of
                -- The page skipped the message it couldn't apply and every
                -- one after it.
                Just failed ->
                    case callAgain (\sentIn -> sentIn >= failed) mounted of
                        ( resent, Just again ) ->
                            ( post again resent, Cmd.none )

                        ( resent, Nothing ) ->
                            ( resent, Cmd.none )

                Nothing ->
                    ( mounted, Cmd.none )

        Answer number reply ->
            case Dict.get number live.calls of
                Just pending ->
                    updateWith config (pending.answer reply) { live | calls = Dict.remove number live.calls }

                -- Already answered, or from a session that's gone.
                Nothing ->
                    ( live, Cmd.none )

        Html ->
            ( post
                (Encode.object
                    (( "html", Encode.string (Jorn.Internal.Html.toString live.screen) )
                        :: List.filterMap identity [ Maybe.map (\title -> ( "title", Encode.string title )) live.title ]
                    )
                )
                live
            , Cmd.none
            )

        Keep count ->
            ( { live | keep = max 0 count, sent = List.take (max 0 count) live.sent }, Cmd.none )

        Resume seen ->
            resume config seen live

        Url url ->
            case config.routing of
                Just routing ->
                    case routing.onUrlChange url of
                        Just msg ->
                            updateWith config msg { live | url = url }

                        Nothing ->
                            ( say "error" (Encode.string ("Can't read the address " ++ url)) live, Cmd.none )

                -- Every page says where it is. Only a program that routes
                -- cares.
                Nothing ->
                    ( live, Cmd.none )

        Link href ->
            case config.routing of
                Just routing ->
                    updateWith config (routing.onLink live.url href) live

                Nothing ->
                    ( live, Cmd.none )

        Shutdown ->
            ( live, Cmd.none )


{-| The view the page showed when it last applied message `seen`: the newest
kept view at or before it. Events arrive in order, so views older than that
can go. With no number, as from a host that doesn't send one, it's the
newest view.
-}
viewSeen : Maybe Int -> Live model msg -> Maybe ( Element msg, Live model msg )
viewSeen seen live =
    case seen of
        Nothing ->
            Just ( live.screen, live )

        Just number ->
            case dropWhile (\( seq, _ ) -> seq > number) live.views of
                ( seq, view ) :: _ ->
                    Just ( view, { live | views = List.filter (\( kept, _ ) -> kept >= seq) live.views } )

                [] ->
                    Nothing


dropWhile : (a -> Bool) -> List a -> List a
dropWhile drop items =
    case items of
        first :: rest ->
            if drop first then
                dropWhile drop rest

            else
                items

        [] ->
            []


gone : Events.Incoming -> String
gone event =
    "Dropped a \"" ++ event.name ++ "\" event from a view the page showed too long ago to route it"


{-| A page reconnected, having applied everything up to `seen`. If every
message after it is still kept, send them again, in order. Otherwise send the
whole view. Either way they go in one message, which the server passes on
before anything newer, so the page gets them in order.
-}
resume : Config flags model msg -> Int -> Live model msg -> ( Live model msg, Cmd (Message msg) )
resume config seen live =
    let
        missed =
            List.filter (\( seq, _ ) -> seq > seen) live.sent
                |> List.reverse

        complete =
            case missed of
                ( first, _ ) :: _ ->
                    first == seen + 1

                [] ->
                    False

        replayable =
            seen == live.seq || (seen >= 0 && seen < live.seq && complete)
    in
    if replayable then
        ( resumed False (List.map Tuple.second missed) live, Cmd.none )

    else
        let
            ( mounted, message ) =
                mountMessage config (not (List.isEmpty live.painting)) live

            ( resent, again ) =
                callAgain (\sentIn -> sentIn > seen) mounted
        in
        ( resumed True (message :: List.filterMap identity [ again ]) resent, Cmd.none )


{-| Send again, in a message of their own, the calls that went out in
messages the page skipped, which it never ran. They go in the order they
were made.
-}
callAgain : (Int -> Bool) -> Live model msg -> ( Live model msg, Maybe Value )
callAgain skipped live =
    let
        unrun =
            Dict.filter (\_ pending -> pending.sentIn > 0 && skipped pending.sentIn) live.calls
    in
    if Dict.isEmpty unrun then
        ( live, Nothing )

    else
        let
            ( numberedLive, message ) =
                numbered
                    [ ( "patches", Encode.list identity [] )
                    , ( "instructions", Encode.list .instruction (Dict.values unrun) )
                    , ( "painted", Encode.bool False )
                    ]
                    True
                    live
        in
        ( { numberedLive
            | calls =
                Dict.map
                    (\number pending ->
                        if Dict.member number unrun then
                            { pending | sentIn = numberedLive.seq }

                        else
                            pending
                    )
                    numberedLive.calls
          }
        , Just message
        )


resumed : Bool -> List Value -> Live model msg -> Live model msg
resumed remounted messages =
    say "resumed" (Encode.object [ ( "messages", Encode.list identity messages ), ( "remounted", Encode.bool remounted ) ])


{-| What the page sends: an event, a question about an event that's still
firing, the animation frame we asked for, word that the last patches are on
the page, a request for the whole view because the page lost track of it
(with the message it couldn't apply), the page's address, a link someone
clicked, the answer to a call, or a request to stop. A server can also ask
for the view as HTML, for the first load of a page.

The question comes with a reply object to answer on (see `answer`). Nothing
else happens: the event itself follows as an ordinary `Event`.

-}
type Incoming
    = Event Events.Incoming (Maybe Int)
    | Decide Events.Incoming (Maybe Int) Value
    | Frame
    | Painted
    | Remount (Maybe Int)
    | Html
    | Keep Int
    | Resume Int
    | Url String
    | Link String
    | Answer Int Value
    | Shutdown


incoming : Decode.Decoder Incoming
incoming =
    Decode.oneOf
        [ Decode.map2 Event (Decode.field "event" Events.decoder) seenField
        , Decode.map3 Decide (Decode.field "decide" Events.decoder) seenField (Decode.field "reply" Decode.value)
        , Decode.field "frame" (Decode.succeed Frame)
        , Decode.field "painted" (Decode.succeed Painted)
        , Decode.field "remount" (Decode.succeed ()) |> Decode.andThen (\_ -> Decode.map Remount seenField)
        , Decode.field "html" (Decode.succeed Html)
        , Decode.field "keep" (Decode.map Keep Decode.int)
        , Decode.field "resume" (Decode.map Resume Decode.int)
        , Decode.field "url" (Decode.map Url Decode.string)
        , Decode.field "link" (Decode.map Link Decode.string)
        , Decode.map2 Answer (Decode.field "call" Decode.int) Decode.value
        , Decode.field "shutdown" (Decode.succeed Shutdown)
        ]


seenField : Decode.Decoder (Maybe Int)
seenField =
    Decode.maybe (Decode.field "seen" Decode.int)


{-| Answer a handler made with `Event.advanced`, which decides
`preventDefault` and `stopPropagation` per event. The page has to know before
its listener returns, and a command can't promise that: after each batch of
commands, a port waits for the event loop to come round before it hands over
the next. Decoding happens right away, though, so the answer is in what this
reads from the page's reply object: reading `preventDefault` says to prevent
the default, and reading `stopPropagation` says to stop propagation.
-}
answer : { a | preventDefault : Bool, stopPropagation : Bool } -> Decode.Decoder ()
answer handler =
    Decode.map2 (\_ _ -> ())
        (readIf handler.preventDefault "preventDefault")
        (readIf handler.stopPropagation "stopPropagation")


readIf : Bool -> String -> Decode.Decoder ()
readIf yes field =
    if yes then
        Decode.field field (Decode.succeed ())

    else
        Decode.succeed ()


updateWith : Config flags model msg -> msg -> Live model msg -> ( Live model msg, Cmd (Message msg) )
updateWith config msg live =
    let
        ( model, effect ) =
            config.update msg live.model

        ( performed, cmd ) =
            perform config effect { live | model = model }
    in
    ( requestFrame performed, cmd )


{-| Commands start now, and so does navigation, which the page reports back
as a change of address. Everything else waits for the next frame: patcher
instructions go out with its patches, and paint messages run around it.
-}
perform : Config flags model msg -> Effect msg -> Live model msg -> ( Live model msg, Cmd (Message msg) )
perform config (Effect.Effect items) live =
    let
        ( performed, cmds, needsFrame ) =
            List.foldl
                (\item ( acc, cs, frame ) ->
                    case item of
                        Command cmd ->
                            ( acc, Cmd.map Got cmd :: cs, frame )

                        Navigate instruction ->
                            ( toPage [ ( "navigate", instruction ) ] False acc, cs, frame )

                        Client instruction ->
                            ( { acc | instructions = instruction :: acc.instructions }, cs, True )

                        Call name payload toMsg ->
                            let
                                number =
                                    acc.callCount + 1

                                instruction =
                                    Encode.object
                                        [ ( "effect", Encode.string "call" )
                                        , ( "id", Encode.int number )
                                        , ( "name", Encode.string name )
                                        , ( "payload", payload )
                                        ]
                            in
                            ( { acc
                                | instructions = instruction :: acc.instructions
                                , callCount = number
                                , calls = Dict.insert number { answer = toMsg, instruction = instruction, sentIn = 0 } acc.calls
                              }
                            , cs
                            , True
                            )

                        BeforePaint msg ->
                            ( { acc | beforePaint = msg :: acc.beforePaint }, cs, True )

                        AfterPaint msg ->
                            ( { acc | afterPaint = msg :: acc.afterPaint }, cs, True )
                )
                ( live, [], False )
                items
    in
    ( if needsFrame then
        requestFrame performed

      else
        performed
    , Cmd.batch (List.reverse cmds)
    )


requestFrame : Live model msg -> Live model msg
requestFrame live =
    if live.frameRequested then
        live

    else
        say "frame" (Encode.bool True) { live | frameRequested = True }


{-| Run the messages waiting for this frame, then diff once and send the
patches and instructions together, with the title if it changed. Messages
that ask for another `beforePaint` get the next frame, so a loop of them
can't starve the page.
-}
render : Config flags model msg -> Live model msg -> ( Live model msg, Cmd (Message msg) )
render config live =
    let
        ( ready, beforeCmds ) =
            List.foldr (\msg acc -> andThen (updateWith config msg) acc)
                ( { live | beforePaint = [], frameRequested = True }, Cmd.none )
                live.beforePaint

        view =
            config.view ready.model

        ( patches, next ) =
            Jorn.Internal.Patch.diffKeeping ready.screen view.body

        instructions =
            List.reverse ready.instructions

        title =
            if view.title /= ready.title then
                Maybe.map (\changed -> ( "title", Encode.string changed )) view.title

            else
                Nothing

        painted =
            { ready
                | screen = next
                , title = view.title
                , instructions = []
                , afterPaint = []
                , painting = ready.painting ++ List.reverse ready.afterPaint
                , frameRequested = False
            }

        sent =
            if List.isEmpty patches && List.isEmpty instructions && List.isEmpty ready.afterPaint && title == Nothing then
                -- The page's view stays as it is, so events from it reach
                -- this one, whose handlers may have changed.
                { painted | views = replaceNewest painted.seq next painted.views }

            else
                toPage
                    ([ ( "patches", Jorn.Patch.encode patches )
                     , ( "instructions", Encode.list identity instructions )
                     , ( "painted", Encode.bool (not (List.isEmpty ready.afterPaint)) )
                     ]
                        ++ List.filterMap identity [ title ]
                    )
                    True
                    painted
                    |> carried
    in
    ( if List.isEmpty ready.beforePaint then
        sent

      else
        requestFrame sent
    , beforeCmds
    )


{-| Calls waiting for this frame went out in the message just sent.
-}
carried : Live model msg -> Live model msg
carried live =
    { live
        | calls =
            Dict.map
                (\_ pending ->
                    if pending.sentIn == 0 then
                        { pending | sentIn = live.seq }

                    else
                        pending
                )
                live.calls
    }


replaceNewest : Int -> Element msg -> List ( Int, Element msg ) -> List ( Int, Element msg )
replaceNewest seq view views =
    case views of
        ( newest, _ ) :: older ->
            if newest == seq then
                ( seq, view ) :: older

            else
                ( seq, view ) :: views

        [] ->
            [ ( seq, view ) ]


andThen : (Live model msg -> ( Live model msg, Cmd (Message msg) )) -> ( Live model msg, Cmd (Message msg) ) -> ( Live model msg, Cmd (Message msg) )
andThen f ( live, cmd ) =
    let
        ( next, more ) =
            f live
    in
    ( next, Cmd.batch [ cmd, more ] )


send : Config flags model msg -> String -> Value -> Cmd (Message msg)
send config kind payload =
    config.ports.toJorn (Encode.object [ ( kind, payload ) ])


say : String -> Value -> Live model msg -> Live model msg
say kind payload =
    post (Encode.object [ ( kind, payload ) ])
