port module IsolationSpec exposing (main)

{-| A server component for server/test/workers.ts, which runs sessions in
worker threads. Its buttons make it busy for a while, busy forever, throw
while Elm runs a command, and call `Browser.Dom` and a server effect. Its
ports echo, so the test can check that they cross threads.
-}

import Browser.Dom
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


port ping : (Int -> msg) -> Sub msg


port pong : Int -> Cmd msg


type alias Model =
    { count : Int
    , text : String
    }


type Msg
    = Add
    | Spin Int
    | Forever
    | Throw
    | Thrown ()
    | Focus
    | Focused (Result Browser.Dom.Error ())
    | Ask
    | Answered (Result Effect.CallError Int)
    | Pinged Int


main : Jorn.Program Int Model Msg
main =
    Jorn.application
        { init = \count -> ( { count = count, text = "" }, Effect.none )
        , update = update
        , view = view
        , subscriptions = \_ -> ping Pinged
        , ports = { toJorn = toJorn, fromJorn = fromJorn }
        }


update : Msg -> Model -> ( Model, Effect Msg )
update msg model =
    case msg of
        Add ->
            ( { model | count = model.count + 1 }, Effect.none )

        Spin n ->
            ( { model | count = model.count + spin n 0, text = "spun" }, Effect.none )

        Forever ->
            ( { model | count = model.count + spin -1 0 }, Effect.none )

        Throw ->
            ( model, Effect.fromCmd (Task.perform Thrown (Task.succeed ())) )

        Thrown () ->
            ( { model | count = modBy 0 model.count }, Effect.none )

        Focus ->
            ( model, Effect.fromCmd (Task.attempt Focused (Browser.Dom.focus "nowhere")) )

        Focused _ ->
            ( { model | text = "focused" }, Effect.none )

        Ask ->
            ( model, Effect.call "double" (Encode.int model.count) Decode.int Answered )

        Answered result ->
            ( { model | text = Result.withDefault "failed" (Result.map String.fromInt result) }, Effect.none )

        Pinged n ->
            ( model, Effect.fromCmd (pong (n + model.count)) )


{-| Busy for about `n` steps, and 0 at the end. A negative `n` never ends.
-}
spin : Int -> Int -> Int
spin n total =
    if n == 0 then
        total - total

    else
        spin (n - 1) (total + modBy 7 n)


view : Model -> Element Msg
view model =
    Html.div []
        [ Html.button [ Attr.id "add", Event.onClick Add ] [ Element.text (String.fromInt model.count) ]
        , Html.button [ Attr.id "spin", Event.onClick (Spin 30000000) ] []
        , Html.button [ Attr.id "forever", Event.onClick Forever ] []
        , Html.button [ Attr.id "throw", Event.onClick Throw ] []
        , Html.button [ Attr.id "focus", Event.onClick Focus ] []
        , Html.button [ Attr.id "ask", Event.onClick Ask ] []
        , Html.span [ Attr.id "text" ] [ Element.text model.text ]
        ]
