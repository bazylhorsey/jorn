module ResumableChanged exposing (main)

{-| A version of `ResumableSpec` whose model changed in a way its decoder
can't read, so a saved session starts over.
-}

import ChangedTypes exposing (Model)
import Codecs.ChangedTypes
import Jorn
import Jorn.Attribute as Attr
import Jorn.Effect as Effect
import Jorn.Element as Element
import Jorn.Element.Html as Html
import ResumablePorts exposing (fromJorn, toJorn)


main : Jorn.Program Int Model ()
main =
    Jorn.resumable
        { init = \start -> ( { count = String.fromInt start, inits = 1 }, Effect.none )
        , update = \_ model -> ( model, Effect.none )
        , view =
            \model ->
                Html.div []
                    [ Html.span [ Attr.id "version" ] [ Element.text "changed" ]
                    , Html.span [ Attr.id "count" ] [ Element.text model.count ]
                    , Html.span [ Attr.id "inits" ] [ Element.text (String.fromInt model.inits) ]
                    ]
        , subscriptions = \_ -> Sub.none
        , ports = { toJorn = toJorn, fromJorn = fromJorn }
        , encode = Codecs.ChangedTypes.encodeModel
        , decoder = Codecs.ChangedTypes.modelDecoder
        , restore = \_ model -> ( model, Effect.none )
        }
