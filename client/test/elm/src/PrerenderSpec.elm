module PrerenderSpec exposing (main)

{-| A page with the counter from ComponentSpec prerendered in a form, for
`render` to turn into HTML.
-}

import ComponentPorts exposing (fromJorn, toJorn)
import ComponentSpec
import Jorn
import Jorn.Attribute as Attribute
import Jorn.Component as Component
import Jorn.Element as Element
import Jorn.Element.Html as Html


main : Jorn.Program () () ()
main =
    Jorn.simple
        { init = ()
        , update = \_ model -> model
        , view =
            \_ ->
                Html.form [ Attribute.id "form" ]
                    [ Html.fieldset [ Attribute.id "fieldset" ]
                        [ Component.prerender ComponentSpec.component
                            "counter-spec"
                            [ Attribute.id "counter", Attribute.name "clicks", Attribute.attribute "count" "5" ]
                            [ Html.h2 [ Component.slot "title" ] [ Element.text "Clicks" ] ]
                        ]
                    ]
        , ports = { toJorn = toJorn, fromJorn = fromJorn }
        }
