module PlainSpec exposing (main)

{-| An app that isn't a component, which `register` turns down.
-}

import ComponentPorts exposing (fromJorn, toJorn)
import Jorn
import Jorn.Element as Element


main : Jorn.Program () () ()
main =
    Jorn.simple
        { init = ()
        , update = \_ model -> model
        , view = \_ -> Element.text "plain"
        , ports = { toJorn = toJorn, fromJorn = fromJorn }
        }
