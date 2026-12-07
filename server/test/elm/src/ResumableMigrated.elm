module ResumableMigrated exposing (main)

{-| `ResumableChanged` with the versions of its model that `jorn codecs
--migrations` keeps in migrations/, so a model saved by the version before
it changed is picked up through the migration from it.
-}

import ChangedTypes exposing (Model)
import Codecs.Migrations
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
                    [ Html.span [ Attr.id "version" ] [ Element.text "migrated" ]
                    , Html.span [ Attr.id "count" ] [ Element.text model.count ]
                    , Html.span [ Attr.id "inits" ] [ Element.text (String.fromInt model.inits) ]
                    ]
        , subscriptions = \_ -> Sub.none
        , ports = { toJorn = toJorn, fromJorn = fromJorn }
        , encode = Codecs.Migrations.encode
        , decoder = Codecs.Migrations.decoder
        , restore = \_ model -> ( model, Effect.none )
        }
