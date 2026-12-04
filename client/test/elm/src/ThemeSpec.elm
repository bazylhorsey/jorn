module ThemeSpec exposing (main)

{-| A component that provides the "theme" context to what's in its slot,
from its `theme` attribute, with a closed shadow root.
-}

import ComponentPorts exposing (fromJorn, toJorn)
import Jorn
import Jorn.Attribute as Attribute
import Jorn.Component as Component
import Jorn.Effect as Effect exposing (Effect)
import Jorn.Element.Html as Html
import Json.Decode as Decode
import Json.Encode as Encode


type Msg
    = ThemeChanged String


main : Jorn.Program () String Msg
main =
    Jorn.component
        { init = ( "light", Effect.provide "theme" (Encode.string "light") )
        , update = \(ThemeChanged theme) _ -> ( theme, Effect.provide "theme" (Encode.string theme) )
        , view = \theme -> Html.div [ Attribute.class theme ] [ Component.defaultSlot [] [] ]
        , subscriptions = \_ -> Sub.none
        , options =
            [ Component.onAttributeChange "theme" (Decode.map ThemeChanged Decode.string)
            , Component.openShadowRoot False
            , Component.adoptStyles False
            ]
        , ports = { toJorn = toJorn, fromJorn = fromJorn }
        }
