module ResumablePlain exposing (main)

{-| `ResumableSpec` made with `Jorn.application`, so it can't pick up a
saved model.
-}

import Jorn
import ResumableApp exposing (Msg)
import ResumablePorts exposing (fromJorn, toJorn)
import ResumableTypes exposing (Model)


main : Jorn.Program Int Model Msg
main =
    Jorn.application
        { init = ResumableApp.init
        , update = ResumableApp.update
        , view = ResumableApp.view "plain"
        , subscriptions = \_ -> Sub.none
        , ports = { toJorn = toJorn, fromJorn = fromJorn }
        }
