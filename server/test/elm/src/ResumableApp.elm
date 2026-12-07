module ResumableApp exposing (Msg, init, restore, update, view)

{-| The app of the resumable specs: a count, a draft, notes that can be
filtered, how many times `init`'s effect has run, which is once in a
session's whole life, however many restarts it lives through, and what
`restore` heard at each restart, and its effect.
-}

import Jorn.Attribute as Attr
import Jorn.Effect as Effect exposing (Effect)
import Jorn.Element as Element exposing (Element)
import Jorn.Element.Html as Html
import Jorn.Event as Event
import ResumableTypes exposing (Filter(..), Model, Note)
import Task


type Msg
    = Started
    | Restarted
    | Increment
    | Draft String
    | Add
    | Finish
    | Show Filter


init : Int -> ( Model, Effect Msg )
init start =
    ( { count = start, draft = "", notes = [], filter = All, inits = 0, restarts = [] }
    , Effect.fromCmd (Task.perform (\_ -> Started) (Task.succeed ()))
    )


restore : Int -> Model -> ( Model, Effect Msg )
restore start model =
    ( { model | restarts = model.restarts ++ [ String.fromInt start ] }
    , Effect.fromCmd (Task.perform (\_ -> Restarted) (Task.succeed ()))
    )


update : Msg -> Model -> ( Model, Effect Msg )
update msg model =
    case msg of
        Started ->
            ( { model | inits = model.inits + 1 }, Effect.none )

        Restarted ->
            ( { model | restarts = model.restarts ++ [ "effect" ] }, Effect.none )

        Increment ->
            ( { model | count = model.count + 1 }, Effect.none )

        Draft text ->
            ( { model | draft = text }, Effect.none )

        Add ->
            ( { model | notes = model.notes ++ [ { text = model.draft, done = False } ], draft = "" }, Effect.none )

        Finish ->
            ( { model | notes = List.indexedMap (\index note -> { note | done = note.done || index == 0 }) model.notes }, Effect.none )

        Show filter ->
            ( { model | filter = filter }, Effect.none )


view : String -> Model -> Element Msg
view version model =
    Html.div []
        [ Html.span [ Attr.id "version" ] [ Element.text version ]
        , Html.span [ Attr.id "count" ] [ Element.text (String.fromInt model.count) ]
        , Html.span [ Attr.id "inits" ] [ Element.text (String.fromInt model.inits) ]
        , Html.span [ Attr.id "restarts" ] [ Element.text (String.join "," model.restarts) ]
        , Html.button [ Attr.id "increment", Event.onClick Increment ] []
        , Html.input [ Attr.id "draft", Attr.value model.draft, Event.onInput Draft ]
        , Html.button [ Attr.id "add", Event.onClick Add ] []
        , Html.button [ Attr.id "finish", Event.onClick Finish ] []
        , Html.button [ Attr.id "active", Event.onClick (Show Active) ] []
        , Html.ul [ Attr.id "notes" ] (List.map viewNote (List.filter (shown model.filter) model.notes))
        ]


shown : Filter -> Note -> Bool
shown filter note =
    case filter of
        All ->
            True

        Active ->
            not note.done


viewNote : Note -> Element msg
viewNote note =
    Html.li [] [ Element.text note.text ]
