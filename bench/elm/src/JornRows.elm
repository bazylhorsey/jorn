port module JornRows exposing (main)

{-| The rows benchmark in Jorn. Flags say whether each row is a memo.
-}

import Jorn
import Jorn.Attribute as Attribute
import Jorn.Effect
import Jorn.Element as Element exposing (Element)
import Jorn.Element.Html as Html
import Jorn.Element.Keyed as Keyed
import Jorn.Event as Event
import Json.Encode as Encode exposing (Value)
import Rows exposing (Model, Msg(..), Row)


port toJorn : Value -> Cmd msg


port fromJorn : (Value -> msg) -> Sub msg


main : Jorn.Program Bool ( Bool, Model ) Msg
main =
    Jorn.application
        { init = \memo -> ( ( memo, Rows.init ), Jorn.Effect.none )
        , update = \msg ( memo, model ) -> ( ( memo, Rows.update msg model ), Jorn.Effect.none )
        , view = view
        , subscriptions = \_ -> Sub.none
        , ports = { toJorn = toJorn, fromJorn = fromJorn }
        }


view : ( Bool, Model ) -> Element Msg
view ( memo, model ) =
    Html.div [ Attribute.class "container" ]
        [ Html.div [ Attribute.class "jumbotron" ]
            [ button "run" "Create 1,000 rows" (Create 1000)
            , button "runlots" "Create 10,000 rows" (Create 10000)
            , button "add" "Append 1,000 rows" (Append 1000)
            , button "update" "Update every 10th row" UpdateEvery10th
            , button "clear" "Clear" Clear
            , button "swaprows" "Swap rows" SwapRows
            , button "reverse" "Reverse rows" Reverse
            ]
        , Html.table [ Attribute.class "table table-hover table-striped test-data" ]
            [ Keyed.tbody []
                (List.map
                    (\row ->
                        ( String.fromInt row.id
                        , if memo then
                            Element.memo
                                [ Encode.int row.id, Encode.string row.label, Encode.bool (row.id == model.selected) ]
                                (\() -> viewRow (row.id == model.selected) row)

                          else
                            viewRow (row.id == model.selected) row
                        )
                    )
                    model.rows
                )
            ]
        ]


button : String -> String -> Msg -> Element Msg
button id label msg =
    Html.button [ Attribute.type_ "button", Attribute.class "btn btn-primary btn-block", Attribute.id id, Event.onClick msg ]
        [ Element.text label ]


viewRow : Bool -> Row -> Element Msg
viewRow selected row =
    Html.tr
        [ Attribute.class
            (if selected then
                "danger"

             else
                ""
            )
        ]
        [ Html.td [ Attribute.class "col-md-1" ] [ Element.text (String.fromInt row.id) ]
        , Html.td [ Attribute.class "col-md-4" ] [ Html.a [ Event.onClick (Select row.id) ] [ Element.text row.label ] ]
        , Html.td [ Attribute.class "col-md-1" ]
            [ Html.a [ Event.onClick (Remove row.id) ]
                [ Html.span [ Attribute.class "glyphicon glyphicon-remove", Attribute.attribute "aria-hidden" "true" ] [] ]
            ]
        , Html.td [ Attribute.class "col-md-6" ] []
        ]
