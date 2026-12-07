module ResumableNext exposing (main)

{-| `ResumableSpec`'s next version, deployed in its place: the same model,
a new view.
-}

import Codecs.ResumableTypes
import Jorn
import ResumableApp exposing (Msg)
import ResumablePorts exposing (fromJorn, toJorn)
import ResumableTypes exposing (Model)


main : Jorn.Program Int Model Msg
main =
    Jorn.resumable
        { init = ResumableApp.init
        , update = ResumableApp.update
        , view = ResumableApp.view "2"
        , subscriptions = \_ -> Sub.none
        , ports = { toJorn = toJorn, fromJorn = fromJorn }
        , encode = Codecs.ResumableTypes.encodeModel
        , decoder = Codecs.ResumableTypes.modelDecoder
        , restore = ResumableApp.restore
        }
