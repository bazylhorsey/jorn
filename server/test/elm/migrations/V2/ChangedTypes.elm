module V2.ChangedTypes exposing (..)

{-| Version 2 of the types in ChangedTypes, which jorn codecs --new-version saved
so that models saved by version 2 can still be read. Don't edit it.
-}


type alias Model =
    { count : String
    , inits : Int
    }
