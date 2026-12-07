port module ResumablePorts exposing (fromJorn, toJorn)

{-| The ports of the resumable specs, which are built together, and so can't
each declare their own.
-}

import Json.Encode exposing (Value)


port toJorn : Value -> Cmd msg


port fromJorn : (Value -> msg) -> Sub msg
