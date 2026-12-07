module ResumableSpec exposing (main)

{-| A server program whose sessions survive a restart, for
server/test/resumable.ts, with the codecs `jorn codecs` writes.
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
        , view = ResumableApp.view "1"
        , subscriptions = \_ -> Sub.none
        , ports = { toJorn = toJorn, fromJorn = fromJorn }
        , encode = Codecs.ResumableTypes.encodeModel
        , decoder = Codecs.ResumableTypes.modelDecoder
        , restore = ResumableApp.restore
        }
