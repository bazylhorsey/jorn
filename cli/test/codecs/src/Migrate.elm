port module Migrate exposing (main)

{-| Reads a saved model with Codecs.Migrations, whichever version saved it,
and sends it back as this version saves it, or the problem.
-}

import Codecs.Migrations
import Json.Decode as Decode
import Json.Encode as Encode


port out : String -> Cmd msg


main : Program String () ()
main =
    Platform.worker
        { init =
            \saved ->
                ( ()
                , out
                    (case Decode.decodeString Codecs.Migrations.decoder saved of
                        Ok model ->
                            Encode.encode 0 (Codecs.Migrations.encode model)

                        Err problem ->
                            "ERROR " ++ Decode.errorToString problem
                    )
                )
        , update = \_ model -> ( model, Cmd.none )
        , subscriptions = \_ -> Sub.none
        }
