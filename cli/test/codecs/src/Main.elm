module Main exposing (Model, main)

import Shared exposing (..)


type alias Model =
    { user : User, tree : Tree, settings : Settings, status : Status }


main : Program () () ()
main =
    Platform.worker
        { init = \_ -> ( (), Cmd.none )
        , update = \_ model -> ( model, Cmd.none )
        , subscriptions = \_ -> Sub.none
        }
