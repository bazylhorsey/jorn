port module RoundTrip exposing (main)

{-| Encodes a model with every kind of type in it, decodes it, and sends
whether it got the same model back, with the JSON.
-}

import Codecs.Main
import Dict
import Json.Decode as Decode
import Json.Encode as Encode
import Main
import Set
import Shared exposing (..)
import Time
import Url


port out : String -> Cmd msg


model : Main.Model
model =
    { user =
        { name = "Ada"
        , age = 36
        , height = 1 / 0
        , initial = 'A'
        , admin = True
        , nickname = Nothing
        , deep = Just Nothing
        , tags = Set.fromList [ "b", "a" ]
        , scores = Dict.fromList [ ( "x", 1 ) ]
        , byId = Dict.fromList [ ( 2, "two" ) ]
        , joined = Time.millisToPosix 1700000000000
        , extra = Encode.null
        , home = Url.fromString "https://example.com:8080/a?b=c#d"
        , position = { x = 1.5, y = -2 }
        , pair = ( 1, "one" )
        , triple = ( 1, "one", False )
        , unit = ()
        , favorite = Rgb 1 2 3
        , result = Err "no"
        , order = GT
        }
    , tree = Node 1 [ Node 2 [], Node 3 [ Node 4 [] ] ]
    , settings = { pairs = ( 1, 2 ), shape = Labelled { label = "l", shape = Many [ Circle 1.5 ] }, empty = {}, maybeVar = Just ( Nothing, Just 3 ) }
    , status = Away "lunch"
    }


main : Program () () ()
main =
    let
        json =
            Encode.encode 0 (Codecs.Main.encodeModel model)

        back =
            Decode.decodeString Codecs.Main.modelDecoder json

        report =
            case back of
                Ok decoded ->
                    if decoded == { model | user = (\u -> { u | extra = decoded.user.extra }) model.user } then
                        "SAME " ++ json

                    else
                        "DIFFERENT " ++ json

                Err e ->
                    "ERROR " ++ Decode.errorToString e
    in
    Platform.worker { init = \_ -> ( (), out report ), update = \_ m -> ( m, Cmd.none ), subscriptions = \_ -> Sub.none }
