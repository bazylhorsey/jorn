module ResumableTypes exposing (Filter(..), Model, Note)

{-| The model of the resumable specs. `jorn codecs` writes its codecs to
generated/Codecs/ResumableTypes.elm.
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
