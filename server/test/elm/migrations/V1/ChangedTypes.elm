module V1.ChangedTypes exposing (..)

{-| Version 1 of the types in ChangedTypes, which jorn codecs --new-version saved
so that models saved by version 1 can still be read. Don't edit it.
-}


type alias Model =
    { count : Int
    , draft : String
    , notes : List Note
    , filter : Filter
    , inits : Int
    , restarts : List String
    }


type alias Note =
    { text : String
    , done : Bool
    }


type Filter
    = All
    | Active
