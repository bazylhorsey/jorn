port module RuntimeSpec exposing (main)

{-| A small app for client/test/runtime.ts, using every kind of effect, so
the test can drive `start` and the runtime end to end in jsdom.
-}

import Jorn
import Jorn.Attribute as Attr
import Jorn.Effect as Effect exposing (Effect)
import Jorn.Element as Element exposing (Element)
import Jorn.Element.Html as Html
import Jorn.Event as Event
import Json.Decode as Decode
import Json.Encode as Encode exposing (Value)
import Task


port toJorn : Value -> Cmd msg


port fromJorn : (Value -> msg) -> Sub msg


{-| The app's own ports, for JavaScript around it: `add` adds to the count,
and `total` reports the count after each `add`. Adding a negative number
throws, as does typing "throw" in the field. Typing "throw in view" makes the
view throw, and "throw in a task" makes the next Open's task throw, so tests
can check what an exception stops. Typing "read only" gives the field a
property it won't take, and "client throws" runs a client effect called
`explode` and then one called `note`, so tests can check what the page does
with what goes wrong there.

The fields at the end turn some changes down: `digits` takes only digits,
`refused` can't be ticked, the `size` radio buttons can't be set to large, and
`short`, which its form handles, takes three characters at most.

-}
port add : (Int -> msg) -> Sub msg


port total : Int -> Cmd msg


type alias Model =
    { count : Int
    , open : Bool
    , name : String
    , log : List String
    , keys : List String
    , asked : Bool
    , answers : List String
    , digits : String
    , size : String
    , short : String
    }


type Msg
    = Increment
    | Open
    | Typed String
    | Before
    | Painted
    | FromTask
    | Pressed String
    | Bubbled String
    | Add Int
    | Ask
    | Answered String (Result Effect.CallError String)
    | Digits String
    | Tick Bool
    | Size String
    | Short String


main : Jorn.Program Int Model Msg
main =
    Jorn.application
        { init = \count -> ( { count = count, open = False, name = "", log = [], keys = [], asked = False, answers = [], digits = "1", size = "small", short = "" }, Effect.none )
        , update = update
        , view = view
        , subscriptions = \_ -> add Add
        , ports = { toJorn = toJorn, fromJorn = fromJorn }
        }


update : Msg -> Model -> ( Model, Effect Msg )
update msg model =
    case msg of
        Increment ->
            ( { model | count = model.count + 1 }, Effect.none )

        Open ->
            ( { model | open = True }
            , Effect.batch
                [ Effect.focus "field"
                , Effect.beforePaint Before
                , Effect.afterPaint Painted
                , Effect.event "opened" (Encode.int model.count)
                , Effect.client "record" (Encode.string "opened")
                , Effect.fromCmd (Task.perform (\_ -> FromTask) (Task.succeed ()))
                ]
            )

        Typed name ->
            if name == "throw" then
                ( { model | count = modBy 0 model.count }, Effect.none )

            else if name == "client throws" then
                ( { model | name = name }
                , Effect.batch [ Effect.client "explode" Encode.null, Effect.client "note" (Encode.string "after") ]
                )

            else
                ( { model | name = name }, Effect.none )

        Before ->
            ( { model | log = model.log ++ [ "before" ] }, Effect.none )

        Painted ->
            ( { model | log = model.log ++ [ "painted" ] }, Effect.none )

        FromTask ->
            if model.name == "throw in a task" then
                ( { model | count = modBy 0 model.count }, Effect.none )

            else
                ( { model | log = model.log ++ [ "task" ] }, Effect.none )

        Pressed key ->
            ( { model | keys = model.keys ++ [ key ] }, Effect.none )

        Bubbled key ->
            ( { model | keys = model.keys ++ [ "bubbled " ++ key ] }, Effect.none )

        Add n ->
            if n < 0 then
                ( { model | count = modBy 0 n }, Effect.none )

            else
                ( { model | count = model.count + n }, Effect.fromCmd (total (model.count + n)) )

        -- Every way a call can end. `measure` reads the element this update
        -- adds, and the count changes too, so a page that lost track of the
        -- count can't apply these patches.
        Ask ->
            ( { model | asked = True, count = model.count + 1 }
            , Effect.batch
                [ Effect.call "measure" (Encode.string "fresh") (Decode.field "text" Decode.string) (Answered "measure")
                , Effect.call "measure" (Encode.string "fresh") (Decode.map String.fromInt Decode.int) (Answered "wrong")
                , Effect.call "later" (Encode.int 2) Decode.string (Answered "later")
                , Effect.call "fails" Encode.null Decode.string (Answered "fails")
                , Effect.call "throws" Encode.null Decode.string (Answered "throws")
                , Effect.call "nothing" Encode.null (Decode.null "null") (Answered "nothing")
                , Effect.call "nobody" Encode.null Decode.string (Answered "nobody")
                , Effect.call "notJson" Encode.null Decode.string (Answered "notJson")
                ]
            )

        Answered name result ->
            ( { model | answers = model.answers ++ [ name ++ ": " ++ describe result ] }, Effect.none )

        Digits text ->
            if String.all Char.isDigit text then
                ( { model | digits = text }, Effect.none )

            else
                ( model, Effect.none )

        Tick _ ->
            ( model, Effect.none )

        Size size ->
            if size == "large" then
                ( model, Effect.none )

            else
                ( { model | size = size }, Effect.none )

        Short text ->
            if String.length text <= 3 then
                ( { model | short = text }, Effect.none )

            else
                ( model, Effect.none )


describe : Result Effect.CallError String -> String
describe result =
    case result of
        Ok value ->
            value

        Err Effect.NotRegistered ->
            "not registered"

        Err (Effect.Failed message) ->
            "failed: " ++ message

        Err (Effect.BadValue _) ->
            "bad value"


view : Model -> Element Msg
view model =
    Html.div []
        [ Html.button [ Attr.id "increment", Event.onClick Increment ] [ Element.text (String.fromInt model.count) ]
        , Html.button [ Attr.id "open", Event.onClick Open ] []
        , if model.open then
            Html.input
                (Attr.id "field"
                    :: Event.onInput Typed
                    :: (if model.name == "read only" then
                            [ Attr.property "list" (Encode.string "nope") ]

                        else
                            []
                       )
                )

          else
            Element.none
        , Html.span [ Attr.id "name" ]
            [ if model.name == "throw in view" then
                Element.text (String.fromInt (modBy 0 model.count))

              else
                Element.text model.name
            ]
        , Html.span [ Attr.id "log" ] [ Element.text (String.join "," model.log) ]
        , Html.div [ Event.onKeydown Bubbled ]
            [ Html.input
                [ Attr.id "keys"
                , Event.advanced "keydown"
                    (Event.map
                        (\key ->
                            { message = Pressed key
                            , preventDefault = key == "Enter"
                            , stopPropagation = key == "Escape"
                            }
                        )
                        Event.key
                    )
                ]
            ]
        , Html.span [ Attr.id "pressed" ] [ Element.text (String.join "," model.keys) ]
        , Html.button [ Attr.id "ask", Event.onClick Ask ] []
        , Html.ul [ Attr.id "answers" ] (List.map (\answer -> Html.li [] [ Element.text answer ]) (List.sort model.answers))
        , if model.asked then
            Html.span [ Attr.id "fresh" ] [ Element.text "new" ]

          else
            Element.none
        , Html.input [ Attr.id "digits", Attr.value model.digits, Event.onInput Digits ]
        , Html.input [ Attr.id "refused", Attr.type_ "checkbox", Attr.checked False, Event.onCheck Tick ]
        , Html.input [ Attr.id "small", Attr.type_ "radio", Attr.name "size", Attr.checked (model.size == "small"), Event.onClick (Size "small") ]
        , Html.input [ Attr.id "large", Attr.type_ "radio", Attr.name "size", Attr.checked (model.size == "large"), Event.onClick (Size "large") ]
        , Html.form [ Event.on "input" (Event.map Short Event.targetValue) ]
            [ Html.input [ Attr.id "short", Attr.value model.short ] ]
        , Html.input
            [ Attr.id "enter"
            , Event.on "keydown"
                (Event.filterMap
                    (\key ->
                        if key == "Enter" then
                            Just (Pressed "only Enter")

                        else
                            Nothing
                    )
                    Event.key
                )
            , Event.on "keyup" (Event.map Pressed (Event.field "target" (Decode.field "id" Decode.string)))
            ]
        ]
