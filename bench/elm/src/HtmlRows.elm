module HtmlRows exposing (main)

{-| The rows benchmark in elm/html, to compare with. Flags say whether each
row is lazy.
-}

import Browser
import Html exposing (Html)
import Html.Attributes as Attribute
import Html.Events as Event
import Html.Keyed as Keyed
import Html.Lazy as Lazy
import Rows exposing (Model, Msg(..), Row)


main : Program Bool ( Bool, Model ) Msg
main =
    Browser.element
        { init = \lazy -> ( ( lazy, Rows.init ), Cmd.none )
        , update = \msg ( lazy, model ) -> ( ( lazy, Rows.update msg model ), Cmd.none )
        , view = view
        , subscriptions = \_ -> Sub.none
        }


view : ( Bool, Model ) -> Html Msg
view ( lazy, model ) =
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
            [ Keyed.node "tbody"
                []
                (List.map
                    (\row ->
                        ( String.fromInt row.id
                        , if lazy then
                            Lazy.lazy2 viewRow (row.id == model.selected) row

                          else
                            viewRow (row.id == model.selected) row
                        )
                    )
                    model.rows
                )
            ]
        ]


button : String -> String -> Msg -> Html Msg
button id label msg =
    Html.button [ Attribute.type_ "button", Attribute.class "btn btn-primary btn-block", Attribute.id id, Event.onClick msg ]
        [ Html.text label ]


viewRow : Bool -> Row -> Html Msg
viewRow selected row =
    Html.tr
        [ Attribute.class
            (if selected then
                "danger"

             else
                ""
            )
        ]
        [ Html.td [ Attribute.class "col-md-1" ] [ Html.text (String.fromInt row.id) ]
        , Html.td [ Attribute.class "col-md-4" ] [ Html.a [ Event.onClick (Select row.id) ] [ Html.text row.label ] ]
        , Html.td [ Attribute.class "col-md-1" ]
            [ Html.a [ Event.onClick (Remove row.id) ]
                [ Html.span [ Attribute.class "glyphicon glyphicon-remove", Attribute.attribute "aria-hidden" "true" ] [] ]
            ]
        , Html.td [ Attribute.class "col-md-6" ] []
        ]
