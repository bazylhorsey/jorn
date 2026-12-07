module ChangedTypes exposing (Model)

{-| A model that changed since `ResumableTypes.Model` in a way its decoder
can't read: `count` is a `String` now.
-}


type alias Model =
    { count : String
    , inits : Int
    }
